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
  assert.deepEqual(M.parseMeminfo(info), { totalKib: 32000000, usedKib: 8000000, percent: 25 })
  assert.equal(M.parseMeminfo("MemTotal: 100 kB\n"), null)
  assert.equal(M.parseMeminfo("MemTotal: 0 kB\nMemAvailable: 0 kB\n"), null)
})

test("nvidia-smi lines give the first GPU's load, VRAM and temperature", () => {
  assert.deepEqual(M.parseNvidiaLine("0, 29, 5360, 8192, 38"), { index: 0, percent: 29, memUsedMib: 5360, memTotalMib: 8192, temp: 38 })
  assert.deepEqual(M.parseNvidiaLine("0, 7, [N/A], [N/A], [N/A]"), { index: 0, percent: 7, memUsedMib: -1, memTotalMib: -1, temp: -1 })
  assert.equal(M.parseNvidiaLine("1, 50, 1, 2, 3").index, 1)
  assert.equal(M.parseNvidiaLine("NVIDIA-SMI has failed"), null)
  assert.equal(M.parseNvidiaLine(""), null)
  assert.equal(M.parseNvidiaLine("0, 140, 1, 2, 3").percent, 100)
})

test("amdgpu sysfs files give load and VRAM in MiB", () => {
  assert.deepEqual(M.parseAmd("42\n", String(2 * 1048576), String(8 * 1048576)), { percent: 42, memUsedMib: 2, memTotalMib: 8, temp: -1 })
  assert.deepEqual(M.parseAmd("42", "", ""), { percent: 42, memUsedMib: -1, memTotalMib: -1, temp: -1 })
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
