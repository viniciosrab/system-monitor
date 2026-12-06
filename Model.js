// system-monitor model: the pure rules for turning /proc, sysfs and
// nvidia-smi text into percentages. No I/O, so it runs under node for the unit
// tests (tests/model.test.js) as well as inside QML (Service.qml reads).

var HIGH = 90

function clampPercent(value) {
  return Math.max(0, Math.min(100, value))
}

function toNumber(text) {
  var value = Number(String(text === undefined || text === null ? "" : text).trim())
  return String(text || "").trim() !== "" && isFinite(value) ? value : NaN
}

// /proc/stat aggregate line: user nice system idle iowait irq softirq steal.
// Guest time is already counted in user and nice, so it is left out.
function parseCpuStat(content) {
  var rows = String(content || "").split("\n")
  for (var i = 0; i < rows.length; i++) {
    var fields = rows[i].trim().split(/\s+/)
    if (fields[0] !== "cpu" || fields.length < 9) continue
    var t = fields.slice(1, 9).map(Number)
    if (t.some(function(v) { return !isFinite(v) })) return null
    var idle = t[3] + t[4]
    var total = t.reduce(function(a, b) { return a + b }, 0)
    return { busy: total - idle, total: total }
  }
  return null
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
  return { totalKib: fields.MemTotal, usedKib: used, percent: clampPercent(100 * used / fields.MemTotal) }
}

// One line of: nvidia-smi --query-gpu=index,utilization.gpu,memory.used,
// memory.total,temperature.gpu --format=csv,noheader,nounits
// A field the driver can't report ("[N/A]") reads as -1.
function parseNvidiaLine(line) {
  var fields = String(line || "").split(",")
  if (fields.length < 5) return null
  var index = toNumber(fields[0])
  var percent = toNumber(fields[1])
  if (!isFinite(index) || !isFinite(percent)) return null
  function orMissing(text) { var v = toNumber(text); return isFinite(v) ? v : -1 }
  return { index: index, percent: clampPercent(percent), memUsedMib: orMissing(fields[2]), memTotalMib: orMissing(fields[3]), temp: orMissing(fields[4]) }
}

// amdgpu's gpu_busy_percent plus mem_info_vram_used/total (bytes).
function parseAmd(busyText, usedText, totalText) {
  var percent = toNumber(busyText)
  if (!isFinite(percent)) return null
  function mib(text) { var v = toNumber(text); return isFinite(v) ? Math.round(v / 1048576) : -1 }
  return { percent: clampPercent(percent), memUsedMib: mib(usedText), memTotalMib: mib(totalText), temp: -1 }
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
    HIGH: HIGH, parseCpuStat: parseCpuStat, cpuPercent: cpuPercent, parseMeminfo: parseMeminfo,
    parseNvidiaLine: parseNvidiaLine, parseAmd: parseAmd, known: known, isHigh: isHigh
  }
}
