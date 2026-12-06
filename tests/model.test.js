// Unit tests for the pure readings model. Run with: node --test tests/
const test = require("node:test")
const assert = require("node:assert/strict")
const M = require("../Model.js")

const STAT_A = "cpu  100 0 50 800 50 0 0 0 0 0\ncpu0 50 0 25 400 25 0 0 0 0 0\nintr 1 2 3\n"
const STAT_B = "cpu  160 0 70 860 60 0 10 0 0 0\ncpu0 80 0 35 430 30 0 5 0 0 0\n"

test("cpu stat reads busy and total time from the aggregate line, counting iowait as idle", () => {
  assert.deepEqual(M.parseCpuStat(STAT_A), { busy: 150, total: 1000 })
  assert.equal(M.parseCpuStat("garbage"), null)
  assert.equal(M.parseCpuStat(""), null)
})

test("cpu percent is the busy share of the time between two samples", () => {
  const a = M.parseCpuStat(STAT_A)
  const b = M.parseCpuStat(STAT_B)
  // busy 150 -> 240 (+90), total 1000 -> 1160 (+160)
  assert.equal(M.cpuPercent(a, b), 56.25)
  assert.equal(M.cpuPercent(b, b), -1)
  assert.equal(M.cpuPercent(null, b), -1)
  assert.equal(M.cpuPercent(b, a), -1)
})

test("memory use is total minus available", () => {
  const info = "MemTotal:       32000000 kB\nMemFree:         1000000 kB\nMemAvailable:   24000000 kB\n"
  assert.deepEqual(M.parseMeminfo(info), { totalKib: 32000000, usedKib: 8000000, percent: 25, swapTotalKib: 0, swapUsedKib: 0 })
  const swap = info + "SwapTotal:       8000000 kB\nSwapFree:        6000000 kB\n"
  assert.equal(M.parseMeminfo(swap).swapTotalKib, 8000000)
  assert.equal(M.parseMeminfo(swap).swapUsedKib, 2000000)
  assert.equal(M.parseMeminfo("MemTotal: 100 kB\n"), null)
  assert.equal(M.parseMeminfo("MemTotal: 0 kB\nMemAvailable: 0 kB\n"), null)
})

test("nvidia-smi lines give the first GPU's load, VRAM and temperature", () => {
  assert.deepEqual(M.parseNvidiaLine("0, 29, 5360, 8192, 38, NVIDIA GeForce RTX 3060 Ti"), { index: 0, percent: 29, memUsedMib: 5360, memTotalMib: 8192, temp: 38, name: "NVIDIA GeForce RTX 3060 Ti" })
  assert.deepEqual(M.parseNvidiaLine("0, 7, [N/A], [N/A], [N/A]"), { index: 0, percent: 7, memUsedMib: -1, memTotalMib: -1, temp: -1, name: "" })
  assert.equal(M.parseNvidiaLine("1, 50, 1, 2, 3").index, 1)
  assert.equal(M.parseNvidiaLine("NVIDIA-SMI has failed"), null)
  assert.equal(M.parseNvidiaLine(""), null)
  assert.equal(M.parseNvidiaLine("0, 140, 1, 2, 3").percent, 100)
})

test("amdgpu sysfs files give load and VRAM in MiB", () => {
  assert.deepEqual(M.parseAmd("42\n", String(2 * 1048576), String(8 * 1048576)), { percent: 42, memUsedMib: 2, memTotalMib: 8, temp: -1, name: "" })
  assert.deepEqual(M.parseAmd("42", "", ""), { percent: 42, memUsedMib: -1, memTotalMib: -1, temp: -1, name: "" })
  assert.equal(M.parseAmd("", "1", "2"), null)
})

test("readings at 90% or more are high; unknown readings are not", () => {
  assert.equal(M.isHigh(90), true)
  assert.equal(M.isHigh(89.6), true)
  assert.equal(M.isHigh(89.4), false)
  assert.equal(M.isHigh(-1), false)
  assert.equal(M.isHigh(NaN), false)
})

test("known reading tells a real percentage from a missing one", () => {
  assert.equal(M.known(0), true)
  assert.equal(M.known(-1), false)
  assert.equal(M.known(undefined), false)
  assert.equal(M.known(NaN), false)
})

test("per-core percentages come from the cpuN lines, one per thread", () => {
  const a = M.parseCpuCores(STAT_A)
  const b = M.parseCpuCores(STAT_B)
  assert.deepEqual(a, [{ busy: 75, total: 500 }])
  // busy 75 -> 120 (+45), total 500 -> 580 (+80)
  assert.deepEqual(M.corePercents(a, b), [56.25])
  assert.deepEqual(M.corePercents(null, b), [])
  assert.deepEqual(M.corePercents(a, [b[0], b[0]]), [])
})

test("history keeps the newest samples up to its size", () => {
  assert.deepEqual(M.pushHistory([], 5, 3), [5])
  assert.deepEqual(M.pushHistory([1, 2, 3], 4, 3), [2, 3, 4])
  assert.deepEqual(M.pushHistory([1], -1, 3), [1, 0])
  assert.deepEqual(M.pushHistory(undefined, 7, 2), [7])
})

const PROC_A = [
  "4096",
  "cpu  100 0 50 800 50 0 0 0 0 0",
  "cpu0 50 0 25 400 25 0 0 0 0 0",
  "1 (systemd) S 0 1 1 0 -1 4194560 100 200 0 0 10 5 0 0 20 0 1 0 5 1000 300 18446744073709551615",
  "2 (kthreadd) S 0 0 0 0 -1 2129984 0 0 0 0 0 0 0 0 20 0 1 0 5 0 0 18446744073709551615",
  "200 (chrome) S 1 1 1 0 -1 4194560 100 200 0 0 100 20 0 0 20 0 1 0 5 1000 1000 18446744073709551615",
  "201 (chrome) S 1 1 1 0 -1 4194560 100 200 0 0 50 10 0 0 20 0 1 0 5 1000 500 18446744073709551615",
  "300 (Web Content (x)) S 1 1 1 0 -1 4194560 100 200 0 0 0 0 0 0 20 0 1 0 5 1000 256 18446744073709551615"
].join("\n")
const PROC_B = [
  "4096",
  "cpu  160 0 70 860 60 0 10 0 0 0",
  "1 (systemd) S 0 1 1 0 -1 4194560 100 200 0 0 10 5 0 0 20 0 1 0 5 1000 300 18446744073709551615",
  "200 (chrome) S 1 1 1 0 -1 4194560 100 200 0 0 120 20 0 0 20 0 1 0 5 1000 1000 18446744073709551615",
  "201 (chrome) S 1 1 1 0 -1 4194560 100 200 0 0 70 10 0 0 20 0 1 0 5 1000 500 18446744073709551615",
  "300 (Web Content (x)) S 1 1 1 0 -1 4194560 100 200 0 0 8 0 0 0 20 0 1 0 5 1000 256 18446744073709551615",
  "400 (cc1) R 1 1 1 0 -1 4194560 100 200 0 0 900 0 0 0 20 0 1 0 5 1000 128 18446744073709551615"
].join("\n")

test("process stats read name, CPU ticks and resident pages, names with spaces and parentheses included", () => {
  const s = M.parseProcStats(PROC_A)
  assert.equal(s.total, 1000)
  assert.equal(s.pageSize, 4096)
  assert.deepEqual(s.procs["200"], { name: "chrome", ticks: 120, rssPages: 1000 })
  assert.deepEqual(s.procs["300"], { name: "Web Content (x)", ticks: 0, rssPages: 256 })
  assert.equal(M.parseProcStats("").total, -1)
})

test("processes group by name, summing CPU share of the whole machine and memory; kernel threads and new processes add no CPU", () => {
  const groups = M.processGroups(M.parseProcStats(PROC_A), M.parseProcStats(PROC_B))
  const byName = {}
  groups.forEach(g => { byName[g.name] = g })
  // total 1000 -> 1160 (+160); chrome +20 +20 ticks = 40 -> 25%
  assert.deepEqual(byName.chrome, { name: "chrome", count: 2, cpu: 25, memKib: 6000 })
  assert.equal(byName["Web Content (x)"].cpu, 5)
  assert.equal(byName.systemd.cpu, 0)
  assert.equal(byName.cc1.cpu, 0)
  assert.equal(byName.kthreadd, undefined)
  assert.ok(M.processGroups(null, M.parseProcStats(PROC_B)).every(g => g.cpu === 0))
  assert.deepEqual(M.processGroups(null, null), [])
})

test("groups sort by CPU or memory, biggest first, and keep the limit", () => {
  const groups = [
    { name: "a", count: 1, cpu: 1, memKib: 900 },
    { name: "b", count: 1, cpu: 9, memKib: 100 },
    { name: "c", count: 1, cpu: 5, memKib: 500 }
  ]
  assert.deepEqual(M.sortGroups(groups, "cpu", 2).map(g => g.name), ["b", "c"])
  assert.deepEqual(M.sortGroups(groups, "memory", 3).map(g => g.name), ["a", "c", "b"])
  assert.equal(groups[0].name, "a")
})

test("GPU names drop the vendor prefixes", () => {
  assert.equal(M.shortGpuName("NVIDIA GeForce RTX 3060 Ti"), "RTX 3060 Ti")
  assert.equal(M.shortGpuName("NVIDIA RTX A2000"), "RTX A2000")
  assert.equal(M.shortGpuName(""), "")
})

test("uptime splits into days, hours and minutes", () => {
  assert.deepEqual(M.uptimeParts("200000.5 1000.0"), { days: 2, hours: 7, minutes: 33 })
  assert.deepEqual(M.uptimeParts("59 0"), { days: 0, hours: 0, minutes: 0 })
  assert.equal(M.uptimeParts("junk"), null)
})

test("load average reads the 1, 5 and 15 minute figures", () => {
  assert.deepEqual(M.parseLoadavg("1.24 0.98 0.80 2/1500 12345\n"), [1.24, 0.98, 0.8])
  assert.equal(M.parseLoadavg(""), null)
})

test("level picks warning at 75% and urgent at 90%", () => {
  assert.equal(M.level(10), "normal")
  assert.equal(M.level(75), "warning")
  assert.equal(M.level(90), "urgent")
  assert.equal(M.level(-1), "normal")
})

test("bar styles: a known style is kept, anything else falls back to the graph", () => {
  assert.deepEqual(M.STYLES, ["graph", "compact", "icons", "bars", "minibars", "divided", "dashed", "rings", "levels"])
  assert.equal(M.normalizeStyle("rings"), "rings")
  assert.equal(M.normalizeStyle("RINGS"), "graph")
  assert.equal(M.normalizeStyle("rm -rf"), "graph")
  assert.equal(M.normalizeStyle(undefined), "graph")
})

test("right click steps to the next bar style, wrapping around", () => {
  assert.equal(M.nextStyle("graph"), "compact")
  assert.equal(M.nextStyle("bars"), "minibars")
  assert.equal(M.nextStyle("minibars"), "divided")
  assert.equal(M.nextStyle("divided"), "dashed")
  assert.equal(M.nextStyle("dashed"), "rings")
  assert.equal(M.nextStyle("rings"), "levels")
  assert.equal(M.nextStyle("levels"), "graph")
  assert.equal(M.nextStyle("junk"), "compact")
})

test("each listed app gets its share of the top one in the sorted column, never past the row", () => {
  const groups = [
    { name: "a", count: 1, cpu: 12, memKib: 1000 },
    { name: "b", count: 1, cpu: 3, memKib: 4000 }
  ]
  assert.deepEqual(M.rankGroups(groups, "memory", 8).map(g => [g.name, g.share]), [["b", 1], ["a", 0.25]])
  assert.deepEqual(M.rankGroups(groups, "cpu", 8).map(g => [g.name, g.share]), [["a", 1], ["b", 0.25]])
  assert.deepEqual(M.rankGroups([{ name: "z", count: 1, cpu: 0, memKib: 0 }], "cpu", 8).map(g => g.share), [0])
  assert.equal(groups[0].share, undefined)
})
