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
  assert.deepEqual(byName.chrome, { name: "chrome", count: 2, cpu: 25, memKib: 6000, gpu: 0 })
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

test("cpu sensor: the CPU's own hwmon wins, Tdie over Tctl, package over cores; none when no CPU sensor", () => {
  const amd = [
    "nvme\tComposite\t/sys/class/hwmon/hwmon1/temp1_input",
    "k10temp\tTctl\t/sys/class/hwmon/hwmon2/temp1_input",
    "k10temp\tTccd1\t/sys/class/hwmon/hwmon2/temp3_input",
  ].join("\n")
  assert.equal(M.pickCpuSensor(amd), "/sys/class/hwmon/hwmon2/temp1_input")
  assert.equal(M.pickCpuSensor(amd + "\nk10temp\tTdie\t/sys/class/hwmon/hwmon2/temp2_input"), "/sys/class/hwmon/hwmon2/temp2_input")
  const intel = "coretemp\tCore 0\t/h/temp2_input\ncoretemp\tPackage id 0\t/h/temp1_input\n"
  assert.equal(M.pickCpuSensor(intel), "/h/temp1_input")
  assert.equal(M.pickCpuSensor("coretemp\tCore 0\t/h/temp2_input"), "/h/temp2_input")
  assert.equal(M.pickCpuSensor("cpu_thermal\t\t/h/temp1_input"), "/h/temp1_input")
  assert.equal(M.pickCpuSensor("nvme\tComposite\t/h/temp1_input\nacpitz\t\t/h/temp2_input"), "")
  assert.equal(M.pickCpuSensor(""), "")
})

test("sensor temperatures read millidegrees as degrees; unreadable ones are -1", () => {
  assert.equal(M.parseMillidegrees("76625\n"), 76.625)
  assert.equal(M.parseMillidegrees(""), -1)
  assert.equal(M.parseMillidegrees("garbage"), -1)
})

test("disks are the device-backed filesystems from df, one per device at its shortest mount, boot partitions left out", () => {
  const df = [
    "Filesystem Type 1B-blocks Used Available Mounted on",
    "dev devtmpfs 100 0 100 /dev",
    "/dev/mapper/root btrfs 1000 400 500 /var/log",
    "/dev/mapper/root btrfs 1000 400 500 /",
    "/dev/mapper/root btrfs 1000 400 500 /home",
    "/dev/nvme0n1p1 vfat 200 50 150 /boot",
    "/dev/nvme0n1p2 vfat 200 50 150 /boot/efi",
    "/dev/nvme0n1p3 vfat 200 50 150 /efi",
    "/dev/sdb1 ext4 300 300 0 /run/media/me/My Disk",
    "/dev/loop0 squashfs 10 10 0 /snap/core/1",
    "OpenBot.AppImage fuse.OpenBot.AppImage 5 5 0 /tmp/.mount_x",
  ].join("\n")
  assert.deepEqual(M.parseDisks(df), [
    { mount: "/", usedBytes: 400, totalBytes: 1000, percent: 100 * 400 / 900 },
    { mount: "/run/media/me/My Disk", usedBytes: 300, totalBytes: 300, percent: 100 },
  ])
  assert.deepEqual(M.parseDisks(""), [])
})

test("app names come from the command line: full names for cut ones, the program for renamed threads, the script for interpreters", () => {
  const A = (comm, args) => M.appName(comm, args)
  assert.equal(A("chrome", ["/opt/google/chrome/chrome", "--type=renderer"]), "chrome")
  // Chromium rewrites its command line into one string
  assert.equal(A("chrome-headless", ["/x/chrome-headless-shell --type=zygote --headless=new"]), "chrome-headless-shell")
  assert.equal(A("OpenBot.AppImag", ["/home/me/Applications/OpenBot.AppImage"]), "OpenBot.AppImage")
  assert.equal(A("node-MainThread", ["/x/bin/node", "-e", "code"]), "node")
  assert.equal(A("MainThread", ["/x/codegraph-linux-x64/node", "--liftoff-only"]), "node")
  assert.equal(A("python", ["/x/bin/python", "/tmp/somanalise/varrer.py", "/tmp/a"]), "varrer")
  assert.equal(A("whisper-ctransl", ["/usr/bin/python3", "/usr/bin/whisper-ctranslate2", "--model"]), "whisper-ctranslate2")
  assert.equal(A("omarchy-crash-w", ["/bin/bash", "/usr/bin/omarchy-crash-watch"]), "omarchy-crash-watch")
  assert.equal(A("node-MainThread", ["node", "/x/node_modules/.bin/context7-mcp"]), "context7-mcp")
  // a script inside an npm package is named by its package
  assert.equal(A("node-MainThread", ["node", "/x/_npx/1/node_modules/hyperframes/dist/warmCheck.js", "300000"]), "hyperframes")
  assert.equal(A("node-MainThread", ["node", "/x/node_modules/.mise/a/node_modules/@colbymchenry/codegraph/npm-shim.js", "serve"]), "codegraph")
  // npm retitles itself into one string followed by empty arguments
  assert.equal(A("npm exec contex", ["npm exec context7-mcp", ""]), "npm")
  assert.equal(A("zsh", ["/usr/bin/zsh", "-c", "ls"]), "zsh")
  assert.equal(A("zsh", ["-zsh"]), "zsh")
  assert.equal(A("sshd", ["sshd: me@pts/0"]), "sshd")
  assert.equal(A("systemd-userwor", ["systemd-userwork: waiting..."]), "systemd-userwork")
  assert.equal(A("Game.exe", ["Z:\\games\\Game.exe"]), "Game.exe")
  assert.equal(A("kworker", []), "kworker")
  assert.equal(A("zombie", [""]), "zombie")
})

test("process stats take app names from the command lines listed after the stat lines", () => {
  const argv = "\n@argv\n==> 200/cmdline <==\n/opt/google/chrome/chrome\x1f--type=renderer\x1f\n==> 300/cmdline <==\n/usr/lib/firefox/firefox\x1f-contentproc\x1f"
  const s = M.parseProcStats(PROC_A + argv)
  assert.equal(s.procs["200"].name, "chrome")
  assert.equal(s.procs["300"].name, "firefox")
  assert.equal(s.procs["201"].name, "chrome")
  assert.equal(s.procs["1"].name, "systemd")
})

test("network totals add up the physical interfaces, leaving loopback, containers and VPNs out", () => {
  const dev = [
    "Inter-|   Receive                                                |  Transmit",
    " face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed",
    "    lo: 900 1 0 0 0 0 0 0 900 1 0 0 0 0 0 0",
    "enp5s0: 1000 1 0 0 0 0 0 0 200 1 0 0 0 0 0 0",
    "wlan0: 500 1 0 0 0 0 0 0 50 1 0 0 0 0 0 0",
    "tailscale0: 7 1 0 0 0 0 0 0 7 1 0 0 0 0 0 0",
    "docker0: 7 1 0 0 0 0 0 0 7 1 0 0 0 0 0 0",
    "br-19fdeac0e8c7: 7 1 0 0 0 0 0 0 7 1 0 0 0 0 0 0",
    "veth76fdb67: 7 1 0 0 0 0 0 0 7 1 0 0 0 0 0 0",
    "wg0: 7 1 0 0 0 0 0 0 7 1 0 0 0 0 0 0",
    "tun0: 7 1 0 0 0 0 0 0 7 1 0 0 0 0 0 0",
  ].join("\n")
  assert.deepEqual(M.parseNetDev(dev), { rxBytes: 1500, txBytes: 250 })
  assert.equal(M.parseNetDev(""), null)
})

test("network rates are bytes per second between two samples; a counter that went back reads 0", () => {
  const a = { rxBytes: 1000, txBytes: 100, atMs: 0 }
  const b = { rxBytes: 5000, txBytes: 300, atMs: 2000 }
  assert.deepEqual(M.netRates(a, b), { rx: 2000, tx: 100 })
  assert.deepEqual(M.netRates(b, { rxBytes: 10, txBytes: 10, atMs: 4000 }), { rx: 0, tx: 0 })
  assert.equal(M.netRates(null, b), null)
  assert.equal(M.netRates(b, b), null)
})

test("rates show in the largest binary unit that keeps the figure under 1024", () => {
  assert.deepEqual(M.rateParts(0), { value: 0, unit: "B" })
  assert.deepEqual(M.rateParts(512), { value: 512, unit: "B" })
  assert.deepEqual(M.rateParts(2048), { value: 2, unit: "KiB" })
  assert.deepEqual(M.rateParts(3 * 1048576), { value: 3, unit: "MiB" })
  assert.deepEqual(M.rateParts(5 * 1073741824), { value: 5, unit: "GiB" })
})

test("two rate histories scale together against the biggest value in either, as percentages", () => {
  assert.deepEqual(M.scaleTogether([0, 50, 100], [25, 0, 0]), [[0, 50, 100], [25, 0, 0]])
  assert.deepEqual(M.scaleTogether([0, 2], [4, 1]), [[0, 50], [100, 25]])
  assert.deepEqual(M.scaleTogether([0, 0], [0]), [[0, 0], [0]])
  assert.deepEqual(M.scaleTogether([], []), [[], []])
})

test("temperature level: warning from 80 °C, urgent from 90 °C", () => {
  assert.equal(M.tempLevel(79.4), "normal")
  assert.equal(M.tempLevel(79.6), "warning")
  assert.equal(M.tempLevel(89), "warning")
  assert.equal(M.tempLevel(90), "urgent")
  assert.equal(M.tempLevel(-1), "normal")
})

test("Flatpak apps are named by their app, from the desktop file's Name, or else the last part of the app id", () => {
  const flatpak = [
    "/home/me/.local/share/flatpak/exports/share/applications/app.borys.FigmaLinuxNext.desktop:Name=Figma Linux Next",
    "200/cgroup:0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-graphical.slice/app-flatpak-app.borys.FigmaLinuxNext-2589378042.scope",
    "201/cgroup:0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-flatpak-com.rtosta.zapzap-12.scope",
  ].join("\n")
  const argv = "\n@argv\n==> 200/cmdline <==\n/app/main/electron --type=renderer\x1f\n==> 300/cmdline <==\n/usr/lib/firefox/firefox\x1f"
  const s = M.parseProcStats(PROC_A + "\n@flatpak\n" + flatpak + argv)
  assert.equal(s.procs["200"].name, "Figma Linux Next")
  assert.equal(s.procs["201"].name, "zapzap")
  assert.equal(s.procs["300"].name, "firefox")
  assert.equal(s.procs["1"].name, "systemd")
  assert.equal(s.total, 1000)
})

test("status words name each reading's state on the rounded figure, network by its speed", () => {
  assert.deepEqual([10, 29.4, 30, 74.4, 74.6, 89, 90].map(v => M.statusWord("cpu", v)), ["calm", "calm", "working", "working", "busy", "busy", "limit"])
  assert.deepEqual([40, 60, 75, 90].map(v => M.statusWord("ram", v)), ["free", "used", "full", "limit"])
  assert.deepEqual([5, 10, 80, 95].map(v => M.statusWord("gpu", v)), ["idle", "working", "busy", "limit"])
  assert.deepEqual([50 * 1024, 200 * 1024, 2 * 1048576].map(v => M.statusWord("net", v)), ["quiet", "receiving", "downloading"])
})

test("a tile turns hot past 75%, at 80 °C or downloading from 1 MiB/s, and names why", () => {
  assert.deepEqual(M.tileState("cpu", 20, 50), { hot: false, word: "" })
  assert.deepEqual(M.tileState("cpu", 80, 50), { hot: true, word: "busy" })
  assert.deepEqual(M.tileState("cpu", 20, 85), { hot: true, word: "hot" })
  assert.deepEqual(M.tileState("ram", 92, -1), { hot: true, word: "limit" })
  assert.deepEqual(M.tileState("gpu", -1, -1), { hot: false, word: "" })
  assert.deepEqual(M.tileState("net", 500 * 1024, -1), { hot: false, word: "" })
  assert.deepEqual(M.tileState("net", 1048576, -1), { hot: true, word: "downloading" })
})

test("the peak of a history is its latest highest sample, with how long ago it was", () => {
  assert.deepEqual(M.peakOf([10, 90, 30, 90, 20], 2000), { value: 90, index: 3, agoSeconds: 2 })
  assert.deepEqual(M.peakOf([5], 2000), { value: 5, index: 0, agoSeconds: 0 })
  assert.equal(M.peakOf([], 2000), null)
})

test("the verdict says what is busy now, else what is hot, downloading or peaked in the last 30 s, else all calm", () => {
  const calm = { cpu: 20, ram: 60, gpu: 5, cpuTemp: 50, gpuTemp: 35, rx: 1000, cpuHistory: [20, 20], gpuHistory: [5, 5], sampleMs: 2000 }
  assert.deepEqual(M.verdict(calm), { type: "calm" })
  assert.deepEqual(M.verdict(Object.assign({}, calm, { cpu: 89, gpu: 95 })), { type: "busy", items: [{ metric: "cpu", word: "busy", value: 89 }, { metric: "gpu", word: "limit", value: 95 }] })
  assert.deepEqual(M.verdict(Object.assign({}, calm, { ram: 80 })), { type: "busy", items: [{ metric: "ram", word: "full", value: 80 }] })
  assert.deepEqual(M.verdict(Object.assign({}, calm, { gpuTemp: 84 })), { type: "hot", metric: "gpu", temp: 84 })
  assert.deepEqual(M.verdict(Object.assign({}, calm, { rx: 3 * 1048576 })), { type: "download", rate: 3 * 1048576 })
  // a peak 20 s ago counts; one 40 s ago has passed
  const recent = new Array(20).fill(10); recent[9] = 92
  assert.deepEqual(M.verdict(Object.assign({}, calm, { cpuHistory: recent })), { type: "peak", metric: "cpu", value: 92, agoSeconds: 20 })
  const old = new Array(30).fill(10); old[9] = 92
  assert.deepEqual(M.verdict(Object.assign({}, calm, { cpuHistory: old })), { type: "calm" })
  assert.deepEqual(M.verdict(Object.assign({}, calm, { cpu: -1, ram: -1, gpu: -1 })), { type: "calm" })
})

const PMON = [
  "# gpu         pid   type     sm    mem    enc    dec    jpg    ofa    command ",
  "# Idx           #    C/G      %      %      %      %      %      %    name ",
  "    0        200     G      6      3      -      -      -      -    chrome         ",
  "    0        201   C+G     70      3      -      -      -      -    chrome         ",
  "    0        300     G      -      -      -      -      -      -    Web Content    ",
  "    1        400     C     50      9      -      -      -      -    cc1            ",
  "    0          -     -      -      -      -      -      -      -    -              "
].join("\n")

test("process stats read each process's GPU share from nvidia-smi pmon, on GPU 0 only, idle as 0", () => {
  const s = M.parseProcStats(PROC_B.replace("\n200 ", "\n@gpu\n" + PMON + "\n@flatpak\n200 "))
  assert.deepEqual(s.gpu, { "200": 6, "201": 70, "300": 0 })
  assert.deepEqual(s.procs["200"], { name: "chrome", ticks: 140, rssPages: 1000 })
  assert.equal(M.parseProcStats(PROC_B).gpu, null)
})

test("groups sum their processes' GPU share, capped at 100%, and 0 without a GPU reading", () => {
  const cur = M.parseProcStats(PROC_B)
  cur.gpu = { "200": 60, "201": 70, "300": 4 }
  const byName = {}
  M.processGroups(M.parseProcStats(PROC_A), cur).forEach(g => { byName[g.name] = g })
  assert.equal(byName.chrome.gpu, 100)
  assert.equal(byName["Web Content (x)"].gpu, 4)
  assert.equal(byName.systemd.gpu, 0)
  assert.ok(M.processGroups(null, M.parseProcStats(PROC_B)).every(g => g.gpu === 0))
})

test("groups sort and rank by GPU too", () => {
  const groups = [
    { name: "a", count: 1, cpu: 9, memKib: 900, gpu: 2 },
    { name: "b", count: 1, cpu: 1, memKib: 100, gpu: 8 }
  ]
  assert.deepEqual(M.sortGroups(groups, "gpu", 2).map(g => g.name), ["b", "a"])
  assert.deepEqual(M.rankGroups(groups, "gpu", 8).map(g => [g.name, g.gpu, g.share]), [["b", 8, 1], ["a", 2, 0.25]])
})
