// system-monitor model: the pure rules for turning /proc, sysfs and
// nvidia-smi text into percentages. No I/O, so it runs under node for the unit
// tests (tests/model.test.js) as well as inside QML (Service.qml reads).

var HIGH = 90
var WARN = 75

// How the readings look on the bar, in the order right click steps through
// them. The first is the default.
var STYLES = ["graph", "compact", "icons", "bars", "minibars", "divided", "dashed", "rings", "levels"]

function normalizeStyle(style) {
  return STYLES.indexOf(style) >= 0 ? style : STYLES[0]
}

function nextStyle(style) {
  return STYLES[(STYLES.indexOf(normalizeStyle(style)) + 1) % STYLES.length]
}

function clampPercent(value) {
  return Math.max(0, Math.min(100, value))
}

function toNumber(text) {
  var value = Number(String(text === undefined || text === null ? "" : text).trim())
  return String(text || "").trim() !== "" && isFinite(value) ? value : NaN
}

// A /proc/stat cpu line: user nice system idle iowait irq softirq steal.
// Guest time is already counted in user and nice, so it is left out.
function statTimes(fields) {
  if (fields.length < 9) return null
  var t = fields.slice(1, 9).map(Number)
  if (t.some(function(v) { return !isFinite(v) })) return null
  var idle = t[3] + t[4]
  var total = t.reduce(function(a, b) { return a + b }, 0)
  return { busy: total - idle, total: total }
}

// The aggregate "cpu" line: every thread together.
function parseCpuStat(content) {
  var rows = String(content || "").split("\n")
  for (var i = 0; i < rows.length; i++) {
    var fields = rows[i].trim().split(/\s+/)
    if (fields[0] === "cpu") return statTimes(fields)
  }
  return null
}

// One sample per thread, from the "cpuN" lines.
function parseCpuCores(content) {
  var cores = []
  var rows = String(content || "").split("\n")
  for (var i = 0; i < rows.length; i++) {
    var fields = rows[i].trim().split(/\s+/)
    if (!/^cpu\d+$/.test(fields[0])) continue
    var times = statTimes(fields)
    if (times) cores.push(times)
  }
  return cores
}

function corePercents(prev, cur) {
  if (!prev || !cur || prev.length !== cur.length) return []
  return cur.map(function(core, i) { return Math.max(0, cpuPercent(prev[i], core)) })
}

// Share of the time between two samples the CPUs spent busy; -1 when the
// samples can't be compared (first sample, or a counter that went back).
function cpuPercent(prev, cur) {
  if (!prev || !cur) return -1
  var total = cur.total - prev.total
  var busy = cur.busy - prev.busy
  if (total <= 0 || busy < 0) return -1
  return clampPercent(100 * busy / total)
}

function parseMeminfo(content) {
  var fields = {}
  var rows = String(content || "").split("\n")
  for (var i = 0; i < rows.length; i++) {
    var match = rows[i].match(/^(\w+):\s+(\d+) kB/)
    if (match) fields[match[1]] = Number(match[2])
  }
  if (!(fields.MemTotal > 0) || fields.MemAvailable === undefined) return null
  var used = Math.max(0, fields.MemTotal - fields.MemAvailable)
  var swapTotal = fields.SwapTotal || 0
  var swapUsed = Math.max(0, swapTotal - (fields.SwapFree === undefined ? swapTotal : fields.SwapFree))
  return { totalKib: fields.MemTotal, usedKib: used, percent: clampPercent(100 * used / fields.MemTotal), swapTotalKib: swapTotal, swapUsedKib: swapUsed }
}

// One line of: nvidia-smi --query-gpu=index,utilization.gpu,memory.used,
// memory.total,temperature.gpu,name --format=csv,noheader,nounits
// A field the driver can't report ("[N/A]") reads as -1.
function parseNvidiaLine(line) {
  var fields = String(line || "").split(",")
  if (fields.length < 5) return null
  var index = toNumber(fields[0])
  var percent = toNumber(fields[1])
  if (!isFinite(index) || !isFinite(percent)) return null
  function orMissing(text) { var v = toNumber(text); return isFinite(v) ? v : -1 }
  return { index: index, percent: clampPercent(percent), memUsedMib: orMissing(fields[2]), memTotalMib: orMissing(fields[3]), temp: orMissing(fields[4]), name: fields.slice(5).join(",").trim() }
}

// amdgpu's gpu_busy_percent plus mem_info_vram_used/total (bytes).
function parseAmd(busyText, usedText, totalText) {
  var percent = toNumber(busyText)
  if (!isFinite(percent)) return null
  function mib(text) { var v = toNumber(text); return isFinite(v) ? Math.round(v / 1048576) : -1 }
  return { percent: clampPercent(percent), memUsedMib: mib(usedText), memTotalMib: mib(totalText), temp: -1, name: "" }
}

function shortGpuName(name) {
  return String(name || "").replace(/^NVIDIA\s+/, "").replace(/^GeForce\s+/, "").trim()
}

// Appends one sample, keeping the newest `size`; a missing reading draws as 0.
function pushHistory(list, value, size) {
  var next = (list || []).slice(Math.max(0, (list || []).length - size + 1))
  next.push(known(value) ? value : 0)
  return next
}

var INTERPRETER = /^(node|nodejs|bun|deno|python[\d.]*|pypy[\d.]*|ruby[\d.]*|perl[\d.]*|lua[\d.]*|bash|sh|dash|zsh|fish)$/

function baseName(path) {
  return String(path || "").split(/[\\/]/).pop()
}

// The npm package a script belongs to ("" outside one, or for the launchers
// in node_modules/.bin, which are named well already).
function packageName(path) {
  var parts = String(path || "").split("/")
  var at = parts.lastIndexOf("node_modules")
  if (at < 0 || at + 1 >= parts.length - 1 || parts[at + 1] === ".bin") return ""
  var name = parts[at + 1].charAt(0) === "@" ? parts[at + 2] : parts[at + 1]
  return name && name !== parts[parts.length - 1] ? name : ""
}

// The name an app is listed under, from its kernel name (comm: at most 15
// characters, and a program may rename it, as node does to "node-MainThread")
// and its command line. The program file names it, whole; a script run by an
// interpreter (python, node, bash...) is named by its npm package, or else by
// the script, extension off.
// A command line rewritten into one string (Chromium, "sshd: me@pts/0") is
// read up to its first space. With no command line, the kernel name stays.
function appName(comm, args) {
  args = (args || []).slice()
  while (args.length > 1 && args[args.length - 1] === "") args.pop()
  if (args.length === 0 || !args[0]) return comm
  var first = args.length === 1 ? args[0].trim().split(/\s+/)[0] : args[0]
  var base = baseName(first).replace(/^-/, "").replace(/:$/, "")
  if (INTERPRETER.test(base) && args.length > 1 && args[1] && args[1].charAt(0) !== "-") {
    var script = packageName(args[1]) || baseName(args[1]).replace(/\.(m?js|cjs|ts|py|rb|pl|sh|lua)$/, "")
    if (script) return script
  }
  return base || comm
}

// The command lines after the "@argv" line: `head -c 1024 [0-9]*/cmdline`
// with NULs turned into \x1f, each file under a "==> <pid>/cmdline <==" line.
function parseArgv(content) {
  var out = {}
  var parts = String(content || "").split(/(?:^|\n)==> (\d+)\/cmdline <==\n/)
  for (var i = 1; i + 1 < parts.length; i += 2) {
    var args = parts[i + 1].split("\x1f")
    if (args.length > 1 && args[args.length - 1] === "") args.pop()
    out[parts[i]] = args
  }
  return out
}

// `getconf PAGESIZE` followed by /proc/stat and every /proc/<pid>/stat, as
// one text, then, after an "@gpu" line, `nvidia-smi pmon -c 1 -s u` (each
// process's share of GPU 0, "-" when idle; absent without NVIDIA, which
// leaves gpu null), then, after an "@flatpak" line, the Flatpak lines (each desktop file's "Name=" line and
// every process's cgroup in an app-flatpak-<app id>-<n>.scope, since inside
// the sandbox the command line says only "electron"), then, after an "@argv"
// line, the command lines (parseArgv) that name each app. A process's kernel name sits in parentheses and may hold
// spaces and parentheses itself, so the fields are counted from the last ")".
function parseProcStats(content) {
  var out = { total: -1, pageSize: 4096, procs: {}, gpu: null }
  var text = String(content || "")
  var split = text.indexOf("\n@argv\n")
  var argv = split >= 0 ? parseArgv(text.slice(split + 7)) : {}
  var rows = (split >= 0 ? text.slice(0, split) : text).split("\n")
  var flatpakOf = {}
  var flatpakNames = {}
  var inGpu = false
  for (var i = 0; i < rows.length; i++) {
    var row = rows[i]
    if (row.charAt(0) === "@") {
      inGpu = row.trim() === "@gpu"
      if (inGpu) out.gpu = {}
      continue
    }
    if (inGpu) {
      var pmon = row.match(/^\s*(\d+)\s+(\d+)\s+\S+\s+(\S+)/)
      if (pmon && pmon[1] === "0") out.gpu[pmon[2]] = isFinite(Number(pmon[3])) ? Number(pmon[3]) : 0
      continue
    }
    if (/^\d+$/.test(row.trim())) { out.pageSize = Number(row.trim()); continue }
    if (row.indexOf("cpu ") === 0) {
      var times = statTimes(row.trim().split(/\s+/))
      if (times) out.total = times.total
      continue
    }
    var scope = row.match(/^(\d+)\/cgroup:.*\/app-flatpak-(.+)-\d+\.scope$/)
    if (scope) { flatpakOf[scope[1]] = scope[2]; continue }
    var desktop = row.match(/\/([^\/]+)\.desktop:Name=(.+)$/)
    if (desktop) { flatpakNames[desktop[1]] = desktop[2].trim(); continue }
    var match = row.match(/^(\d+) \((.*)\) (.*)$/)
    if (!match) continue
    var f = match[3].split(" ")
    var ticks = Number(f[11]) + Number(f[12])
    var rss = Number(f[21])
    if (!isFinite(ticks) || !isFinite(rss)) continue
    out.procs[match[1]] = { name: appName(match[2], argv[match[1]]), ticks: ticks, rssPages: rss }
  }
  for (var pid in flatpakOf) {
    var id = flatpakOf[pid]
    if (out.procs[pid]) out.procs[pid].name = flatpakNames[id] || id.split(".").pop()
  }
  return out
}

// Processes grouped by name: how many, their share of the whole machine's CPU
// since the previous sample, their resident memory, and their share of GPU 0
// (0 when nvidia-smi gave none). Kernel threads (no
// resident memory) are left out; a process new since the previous sample
// adds no CPU yet, since its earlier time can't be told apart.
function processGroups(prev, cur) {
  if (!cur) return []
  var elapsed = prev && prev.total >= 0 && cur.total > prev.total ? cur.total - prev.total : 0
  var groups = {}
  var list = []
  for (var pid in cur.procs) {
    var p = cur.procs[pid]
    if (!(p.rssPages > 0)) continue
    var before = prev && prev.procs[pid] && prev.procs[pid].name === p.name ? prev.procs[pid].ticks : p.ticks
    var cpu = elapsed > 0 ? 100 * Math.max(0, p.ticks - before) / elapsed : 0
    var g = groups[p.name]
    if (!g) {
      g = groups[p.name] = { name: p.name, count: 0, cpu: 0, memKib: 0, gpu: 0 }
      list.push(g)
    }
    g.count++
    g.cpu += cpu
    g.memKib += p.rssPages * cur.pageSize / 1024
    if (cur.gpu && cur.gpu[pid] > 0) g.gpu += cur.gpu[pid]
  }
  list.forEach(function(group) {
    group.cpu = clampPercent(group.cpu)
    group.gpu = clampPercent(group.gpu)
  })
  return list
}

function sortField(key) {
  return key === "memory" ? "memKib" : key === "gpu" ? "gpu" : "cpu"
}

function sortGroups(groups, key, limit) {
  var field = sortField(key)
  return (groups || []).slice().sort(function(a, b) {
    return (b[field] - a[field]) || (b.memKib - a.memKib) || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0)
  }).slice(0, limit)
}

// The rows the panel lists: sorted, limited, and each with its share (0-1)
// of the top row in the sorted column, so its background bar fits the row.
function rankGroups(groups, key, limit) {
  var field = sortField(key)
  var sorted = sortGroups(groups, key, limit)
  var top = sorted.length > 0 ? sorted[0][field] : 0
  return sorted.map(function(g) {
    return { name: g.name, count: g.count, cpu: g.cpu, memKib: g.memKib, gpu: g.gpu || 0, share: top > 0 ? Math.max(0, Math.min(1, g[field] / top)) : 0 }
  })
}

// The CPU's temperature sensor among every hwmon one, given as lines of
// "hwmon name<TAB>label<TAB>temp input path". The CPU's own driver wins:
// AMD k10temp/zenpower (Tdie, else Tctl), Intel coretemp (the package, else
// a core), ARM cpu_thermal. Board and disk sensors are never picked; with no
// CPU sensor the result is "" and the temperature is left out.
function pickCpuSensor(content) {
  var ranks = { "k10temp": { "Tdie": 0, "Tctl": 1 }, "zenpower": { "Tdie": 0, "Tctl": 1 }, "coretemp": { "Package id 0": 0 }, "cpu_thermal": {} }
  var best = ""
  var bestRank = Infinity
  var rows = String(content || "").split("\n")
  for (var i = 0; i < rows.length; i++) {
    var f = rows[i].split("\t")
    if (f.length < 3 || !ranks.hasOwnProperty(f[0]) || !f[2].trim()) continue
    var rank = ranks[f[0]].hasOwnProperty(f[1]) ? ranks[f[0]][f[1]] : 5
    if (rank < bestRank) { best = f[2].trim(); bestRank = rank }
  }
  return best
}

// A sysfs temperature (millidegrees Celsius) in degrees; -1 when unreadable.
function parseMillidegrees(text) {
  var value = toNumber(text)
  return isFinite(value) ? value / 1000 : -1
}

// The boot and EFI partitions: small, managed by the system, left out.
function isBootMount(mount) {
  return mount === "/boot" || mount.indexOf("/boot/") === 0 || mount === "/efi" || mount.indexOf("/efi/") === 0
}

// `df -B1 --output=source,fstype,size,used,avail,target`: the filesystems on
// a device (/dev/..., loop devices and boot partitions left out), one per device, at its shortest
// mount point, so btrfs subvolumes of one disk show once. The share is used
// over used plus available, as df's Use% counts it.
function parseDisks(content) {
  var byDevice = {}
  var list = []
  var rows = String(content || "").split("\n")
  for (var i = 0; i < rows.length; i++) {
    var f = rows[i].trim().split(/\s+/)
    if (f.length < 6 || f[0].indexOf("/dev/") !== 0 || f[0].indexOf("/dev/loop") === 0) continue
    if (isBootMount(f.slice(5).join(" "))) continue
    var total = Number(f[2]), used = Number(f[3]), avail = Number(f[4])
    if (!(total > 0) || !isFinite(used) || !isFinite(avail)) continue
    var disk = { mount: f.slice(5).join(" "), usedBytes: used, totalBytes: total, percent: used + avail > 0 ? clampPercent(100 * used / (used + avail)) : 0 }
    var seen = byDevice[f[0]]
    if (seen === undefined) { byDevice[f[0]] = list.length; list.push(disk) }
    else if (disk.mount.length < list[seen].mount.length) list[seen] = disk
  }
  return list.sort(function(a, b) { return a.mount < b.mount ? -1 : a.mount > b.mount ? 1 : 0 })
}

// Interfaces that carry no traffic of their own: loopback, and container,
// VM and VPN links whose bytes also pass through a physical interface.
var VIRTUAL_NET = /^(lo|docker|veth|br-|virbr|vnet|tun|tap|wg|tailscale|zt|vmnet|vboxnet|cni|flannel|cali|podman|lxc|lxd)/

// /proc/net/dev: bytes received and sent, added up over the physical
// interfaces; null when the text lists no interface.
function parseNetDev(content) {
  var rows = String(content || "").split("\n")
  var found = false
  var rx = 0, tx = 0
  for (var i = 0; i < rows.length; i++) {
    var colon = rows[i].indexOf(":")
    if (colon < 0 || rows[i].indexOf("|") >= 0) continue
    var name = rows[i].slice(0, colon).trim()
    var f = rows[i].slice(colon + 1).trim().split(/\s+/)
    if (!name || f.length < 9) continue
    found = true
    if (VIRTUAL_NET.test(name)) continue
    var r = Number(f[0]), t = Number(f[8])
    if (isFinite(r)) rx += r
    if (isFinite(t)) tx += t
  }
  return found ? { rxBytes: rx, txBytes: tx } : null
}

// Bytes per second between two parseNetDev samples stamped with atMs; null
// when they can't be compared. A counter that went back (an interface gone)
// reads as 0.
function netRates(prev, cur) {
  if (!prev || !cur) return null
  var elapsed = cur.atMs - prev.atMs
  if (!(elapsed > 0)) return null
  return { rx: Math.max(0, cur.rxBytes - prev.rxBytes) * 1000 / elapsed, tx: Math.max(0, cur.txBytes - prev.txBytes) * 1000 / elapsed }
}

// A byte rate in the largest binary unit that keeps it under 1024.
function rateParts(bytes) {
  var units = ["B", "KiB", "MiB", "GiB"]
  var value = Math.max(0, Number(bytes) || 0)
  var i = 0
  while (value >= 1024 && i < units.length - 1) { value /= 1024; i++ }
  return { value: value, unit: units[i] }
}

// Two histories as percentages of the biggest value in either, so download
// and upload share one graph and its scale.
function scaleTogether(a, b) {
  var top = 0
  ;(a || []).concat(b || []).forEach(function(v) { if (v > top) top = v })
  function scale(list) { return (list || []).map(function(v) { return top > 0 ? clampPercent(100 * v / top) : 0 }) }
  return [scale(a), scale(b)]
}

// How a temperature is colored: warning from 80 °C, urgent from 90 °C.
function tempLevel(celsius) {
  if (!known(celsius)) return "normal"
  var rounded = Math.round(celsius)
  return rounded >= 90 ? "urgent" : rounded >= 80 ? "warning" : "normal"
}

// Download speed that counts as busy: 1 MiB/s.
var NET_BUSY = 1048576

// A word for a reading's state, judged on the rounded figure the panel
// shows; the network by its download speed (bytes per second).
function statusWord(kind, value) {
  if (kind === "net") return value < 102400 ? "quiet" : value < NET_BUSY ? "receiving" : "downloading"
  var v = Math.round(value)
  if (kind === "ram") return v < 60 ? "free" : v < WARN ? "used" : v < HIGH ? "full" : "limit"
  if (kind === "gpu") return v < 10 ? "idle" : v < WARN ? "working" : v < HIGH ? "busy" : "limit"
  return v < 30 ? "calm" : v < WARN ? "working" : v < HIGH ? "busy" : "limit"
}

// Whether a tile stands out, and the word saying why: a reading from 75%,
// a temperature from 80 °C, a download from 1 MiB/s. Calm tiles get no word.
function tileState(kind, value, temp) {
  if (kind === "net") return known(value) && value >= NET_BUSY ? { hot: true, word: "downloading" } : { hot: false, word: "" }
  if (level(value) !== "normal") return { hot: true, word: statusWord(kind, value) }
  if (tempLevel(temp) !== "normal") return { hot: true, word: "hot" }
  return { hot: false, word: "" }
}

// The latest highest sample of a history, and how long before the newest
// sample it was taken; null for an empty history.
function peakOf(history, sampleMs) {
  var list = history || []
  if (list.length === 0) return null
  var at = 0
  for (var i = 1; i < list.length; i++) if (list[i] >= list[at]) at = i
  return { value: list[at], index: at, agoSeconds: Math.round((list.length - 1 - at) * sampleMs / 1000) }
}

// One line for the top of the panel, in order: what is busy now (CPU, GPU,
// RAM from 75%), else a CPU or GPU at 80 °C or more, else a download from
// 1 MiB/s, else a CPU or GPU peak from 75% in the last 30 seconds, else calm.
function verdict(s) {
  var items = []
  ;[["cpu", s.cpu], ["gpu", s.gpu], ["ram", s.ram]].forEach(function(m) {
    if (level(m[1]) !== "normal") items.push({ metric: m[0], word: statusWord(m[0], m[1]), value: Math.round(m[1]) })
  })
  if (items.length > 0) return { type: "busy", items: items }
  if (tempLevel(s.cpuTemp) !== "normal") return { type: "hot", metric: "cpu", temp: Math.round(s.cpuTemp) }
  if (tempLevel(s.gpuTemp) !== "normal") return { type: "hot", metric: "gpu", temp: Math.round(s.gpuTemp) }
  if (known(s.rx) && s.rx >= NET_BUSY) return { type: "download", rate: s.rx }
  var samples = Math.max(1, Math.round(30000 / s.sampleMs))
  var histories = [["cpu", s.cpuHistory], ["gpu", s.gpuHistory]]
  for (var i = 0; i < histories.length; i++) {
    var p = peakOf((histories[i][1] || []).slice(-samples), s.sampleMs)
    if (p && Math.round(p.value) >= WARN) return { type: "peak", metric: histories[i][0], value: Math.round(p.value), agoSeconds: p.agoSeconds }
  }
  return { type: "calm" }
}

function uptimeParts(content) {
  var seconds = toNumber(String(content || "").trim().split(/\s+/)[0])
  if (!isFinite(seconds) || seconds < 0) return null
  var minutes = Math.floor(seconds / 60)
  return { days: Math.floor(minutes / 1440), hours: Math.floor(minutes % 1440 / 60), minutes: minutes % 60 }
}

function parseLoadavg(content) {
  var fields = String(content || "").trim().split(/\s+/).slice(0, 3).map(toNumber)
  if (fields.length < 3 || fields.some(function(v) { return !isFinite(v) })) return null
  return fields
}

// How a reading is colored: warning from 75%, urgent from 90%.
function level(value) {
  if (!known(value)) return "normal"
  var rounded = Math.round(value)
  return rounded >= HIGH ? "urgent" : rounded >= WARN ? "warning" : "normal"
}

function known(value) {
  return typeof value === "number" && isFinite(value) && value >= 0
}

// Judged on the rounded figure the bar shows, so "90%" is always high.
function isHigh(value) {
  return known(value) && Math.round(value) >= HIGH
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    HIGH: HIGH, WARN: WARN, STYLES: STYLES, normalizeStyle: normalizeStyle, nextStyle: nextStyle, parseCpuStat: parseCpuStat, parseCpuCores: parseCpuCores, cpuPercent: cpuPercent, corePercents: corePercents,
    parseMeminfo: parseMeminfo, parseNvidiaLine: parseNvidiaLine, parseAmd: parseAmd, shortGpuName: shortGpuName,
    pushHistory: pushHistory, parseProcStats: parseProcStats, processGroups: processGroups, sortGroups: sortGroups, rankGroups: rankGroups,
    NET_BUSY: NET_BUSY, statusWord: statusWord, tileState: tileState, peakOf: peakOf, verdict: verdict,
    appName: appName, parseNetDev: parseNetDev, netRates: netRates, rateParts: rateParts, scaleTogether: scaleTogether, tempLevel: tempLevel,
    pickCpuSensor: pickCpuSensor, parseMillidegrees: parseMillidegrees, parseDisks: parseDisks,
    uptimeParts: uptimeParts, parseLoadavg: parseLoadavg, level: level, known: known, isHigh: isHigh
  }
}
