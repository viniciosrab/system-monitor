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

// `getconf PAGESIZE` followed by /proc/stat and every /proc/<pid>/stat, as
// one text. A process's name sits in parentheses and may hold spaces and
// parentheses itself, so the fields are counted from the last ")".
function parseProcStats(content) {
  var out = { total: -1, pageSize: 4096, procs: {} }
  var rows = String(content || "").split("\n")
  for (var i = 0; i < rows.length; i++) {
    var row = rows[i]
    if (/^\d+$/.test(row.trim())) { out.pageSize = Number(row.trim()); continue }
    if (row.indexOf("cpu ") === 0) {
      var times = statTimes(row.trim().split(/\s+/))
      if (times) out.total = times.total
      continue
    }
    var match = row.match(/^(\d+) \((.*)\) (.*)$/)
    if (!match) continue
    var f = match[3].split(" ")
    var ticks = Number(f[11]) + Number(f[12])
    var rss = Number(f[21])
    if (!isFinite(ticks) || !isFinite(rss)) continue
    out.procs[match[1]] = { name: match[2], ticks: ticks, rssPages: rss }
  }
  return out
}

// Processes grouped by name: how many, their share of the whole machine's CPU
// since the previous sample, and their resident memory. Kernel threads (no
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
      g = groups[p.name] = { name: p.name, count: 0, cpu: 0, memKib: 0 }
      list.push(g)
    }
    g.count++
    g.cpu += cpu
    g.memKib += p.rssPages * cur.pageSize / 1024
  }
  list.forEach(function(group) { group.cpu = clampPercent(group.cpu) })
  return list
}

function sortGroups(groups, key, limit) {
  var field = key === "memory" ? "memKib" : "cpu"
  return (groups || []).slice().sort(function(a, b) {
    return (b[field] - a[field]) || (b.memKib - a.memKib) || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0)
  }).slice(0, limit)
}

// The rows the panel lists: sorted, limited, and each with its share (0-1)
// of the top row in the sorted column, so its background bar fits the row.
function rankGroups(groups, key, limit) {
  var field = key === "memory" ? "memKib" : "cpu"
  var sorted = sortGroups(groups, key, limit)
  var top = sorted.length > 0 ? sorted[0][field] : 0
  return sorted.map(function(g) {
    return { name: g.name, count: g.count, cpu: g.cpu, memKib: g.memKib, share: top > 0 ? Math.max(0, Math.min(1, g[field] / top)) : 0 }
  })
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
    uptimeParts: uptimeParts, parseLoadavg: parseLoadavg, level: level, known: known, isHigh: isHigh
  }
}
