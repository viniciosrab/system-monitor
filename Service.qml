import QtQuick
import Quickshell.Io
import "Model.js" as Model

// Samples CPU, memory and GPU use every two seconds, once for every bar on
// every monitor; the bar widgets and the panel only read these properties.
//
// CPU comes from /proc/stat, memory from /proc/meminfo. The GPU is the first
// NVIDIA card through one long-running nvidia-smi loop, or else the first
// amdgpu card through sysfs; with neither, gpuSource is "none" and the GPU
// reading is hidden. The process list is kept fresh in the background every
// ten seconds, so a panel shows it the moment it opens, and every two seconds
// while a panel is open (watchers > 0). The CPU temperature is the CPU
// driver's hwmon sensor (k10temp, coretemp...), found once at start; disk
// space comes from df every thirty seconds and whenever a panel opens;
// network speed from /proc/net/dev, physical interfaces only. Apps are named
// from their command lines (Model.appName). The parsing rules live in
// Model.js (tested in node).
Item {
  id: root

  // Injected by omarchy-shell.
  property var shell: null

  readonly property int sampleMs: 2000
  // Two minutes of samples.
  readonly property int historySize: 60

  // Percentages, -1 until the first reading arrives.
  property real cpu: -1
  property var cores: []
  property real memory: -1
  property real memoryUsedKib: -1
  property real memoryTotalKib: -1
  property real swapUsedKib: 0
  property real swapTotalKib: 0
  property real gpu: -1
  property real gpuMemUsedMib: -1
  property real gpuMemTotalMib: -1
  property real gpuTemp: -1
  property string gpuName: ""
  // Degrees Celsius, -1 while unknown or when there is no CPU sensor.
  property real cpuTemp: -1
  property string cpuTempPath: ""
  // [{ mount, usedBytes, totalBytes, percent }], one per disk.
  property var disks: []
  readonly property int diskMs: 30000
  // Bytes per second received and sent, -1 until two samples are in.
  property real netRx: -1
  property real netTx: -1
  property var netRxHistory: []
  property var netTxHistory: []
  property var netPrev: null
  // "detecting", "nvidia", "amd" or "none"
  property string gpuSource: "detecting"

  property var cpuHistory: []
  property var memoryHistory: []
  property var gpuHistory: []

  // Panels open right now; the process list samples faster while any is.
  property int watchers: 0
  readonly property int idleProcessMs: 10000
  property var processes: []
  property bool processesReady: false
  property var loadavg: null
  property var uptime: null

  property var cpuPrev: null
  property var coresPrev: null
  property var procPrev: null
  property string amdDir: ""
  property string amdUsedText: ""
  property string amdTotalText: ""

  function sampleProcesses() {
    if (!procStats.running) procStats.running = true
  }

  // A panel opening takes a sample at once: against the last background one,
  // it already gives CPU shares, so the list is current as the panel appears.
  function watch() {
    watchers++
    sampleProcesses()
    loadavgFile.reload()
    uptimeFile.reload()
    processTimer.restart()
    sampleDisks()
  }

  function sampleDisks() {
    if (!diskProc.running) diskProc.running = true
  }

  function unwatch() {
    watchers = Math.max(0, watchers - 1)
  }

  function setGpu(reading) {
    if (!reading) return
    gpu = reading.percent
    gpuMemUsedMib = reading.memUsedMib
    gpuMemTotalMib = reading.memTotalMib
    gpuTemp = reading.temp
    if (reading.name) gpuName = Model.shortGpuName(reading.name)
  }

  function clearGpu() {
    gpu = -1
    gpuMemUsedMib = -1
    gpuMemTotalMib = -1
    gpuTemp = -1
  }

  Timer {
    interval: root.sampleMs
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      statFile.reload()
      meminfoFile.reload()
      if (root.gpuSource === "amd") {
        amdUsedFile.reload()
        amdTotalFile.reload()
        amdBusyFile.reload()
      }
      // The GPU line arrives on nvidia-smi's own clock; record the latest
      // reading with the others so the three graphs stay in step.
      if (root.gpuSource !== "none" && root.gpuSource !== "detecting")
        root.gpuHistory = Model.pushHistory(root.gpuHistory, root.gpu, root.historySize)
      loadavgFile.reload()
      uptimeFile.reload()
      if (root.cpuTempPath) cpuTempFile.reload()
      netFile.reload()
    }
  }

  Timer {
    interval: root.diskMs
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.sampleDisks()
  }

  // Every hwmon temperature as "name<TAB>label<TAB>path"; Model.pickCpuSensor
  // keeps the CPU's.
  Process {
    id: cpuSensorDetect
    command: ["sh", "-c", "for t in /sys/class/hwmon/hwmon*/temp*_input; do [ -r \"$t\" ] || continue; printf '%s\\t%s\\t%s\\n' \"$(cat \"${t%/*}/name\" 2>/dev/null)\" \"$(cat \"${t%_input}_label\" 2>/dev/null)\" \"$t\"; done"]
    stdout: StdioCollector {
      onStreamFinished: root.cpuTempPath = Model.pickCpuSensor(text)
    }
  }

  FileView {
    id: cpuTempFile
    path: root.cpuTempPath
    printErrors: false
    onLoaded: root.cpuTemp = Model.parseMillidegrees(text())
  }

  // df stats every mount, so a hung network or FUSE mount would hold it:
  // timeout lets go after five seconds, and a mount df can't read (a dead
  // AppImage) only costs its own line.
  Process {
    id: diskProc
    command: ["sh", "-c", "timeout 5 df -B1 --output=source,fstype,size,used,avail,target 2>/dev/null; true"]
    stdout: StdioCollector {
      onStreamFinished: root.disks = Model.parseDisks(text)
    }
  }

  Timer {
    id: processTimer
    interval: root.watchers > 0 ? root.sampleMs : root.idleProcessMs
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.sampleProcesses()
  }

  FileView {
    id: statFile
    path: "/proc/stat"
    printErrors: false
    onLoaded: {
      var content = text()
      var sample = Model.parseCpuStat(content)
      if (!sample) return
      var percent = Model.cpuPercent(root.cpuPrev, sample)
      if (percent >= 0) {
        root.cpu = percent
        root.cpuHistory = Model.pushHistory(root.cpuHistory, percent, root.historySize)
      }
      root.cpuPrev = sample
      var cores = Model.parseCpuCores(content)
      var perCore = Model.corePercents(root.coresPrev, cores)
      if (perCore.length > 0) root.cores = perCore
      root.coresPrev = cores
    }
  }

  FileView {
    id: meminfoFile
    path: "/proc/meminfo"
    printErrors: false
    onLoaded: {
      var info = Model.parseMeminfo(text())
      if (!info) return
      root.memory = info.percent
      root.memoryUsedKib = info.usedKib
      root.memoryTotalKib = info.totalKib
      root.swapUsedKib = info.swapUsedKib
      root.swapTotalKib = info.swapTotalKib
      root.memoryHistory = Model.pushHistory(root.memoryHistory, info.percent, root.historySize)
    }
  }

  FileView {
    id: netFile
    path: "/proc/net/dev"
    printErrors: false
    onLoaded: {
      var sample = Model.parseNetDev(text())
      if (!sample) return
      sample.atMs = Date.now()
      var rates = Model.netRates(root.netPrev, sample)
      root.netPrev = sample
      if (!rates) return
      root.netRx = rates.rx
      root.netTx = rates.tx
      root.netRxHistory = Model.pushHistory(root.netRxHistory, rates.rx, root.historySize)
      root.netTxHistory = Model.pushHistory(root.netTxHistory, rates.tx, root.historySize)
    }
  }

  FileView {
    id: loadavgFile
    path: "/proc/loadavg"
    printErrors: false
    onLoaded: root.loadavg = Model.parseLoadavg(text())
  }

  FileView {
    id: uptimeFile
    path: "/proc/uptime"
    printErrors: false
    onLoaded: root.uptime = Model.uptimeParts(text())
  }

  // Every process's CPU time and resident memory, with the machine's total
  // CPU time read in the same pass so the two line up, then each process's
  // share of GPU 0 from nvidia-smi pmon (only once NVIDIA is found), then the start of
  // every command line (NULs as \x1f) to name the apps, with the Flatpak
  // app of each sandboxed process.
  Process {
    id: procStats
    command: ["sh", "-c", "getconf PAGESIZE; cd /proc && cat stat [0-9]*/stat 2>/dev/null; " + (root.gpuSource === "nvidia" ? "echo @gpu; nvidia-smi pmon -c 1 -s u 2>/dev/null; " : "") + "echo @flatpak; grep -m1 -H '^Name=' /var/lib/flatpak/exports/share/applications/*.desktop \"$HOME\"/.local/share/flatpak/exports/share/applications/*.desktop 2>/dev/null; grep -H app-flatpak- [0-9]*/cgroup 2>/dev/null; echo @argv; head -c 1024 -- [0-9]*/cmdline 2>/dev/null | tr '\\0' '\\037'"]
    stdout: StdioCollector {
      onStreamFinished: {
        var sample = Model.parseProcStats(text)
        root.processes = Model.processGroups(root.procPrev, sample)
        root.processesReady = root.procPrev !== null
        root.procPrev = sample
      }
    }
  }

  // nvidia-smi samples on its own clock (-l 2) and prints one line per GPU
  // per sample; only GPU 0 is shown. Run through sh so a machine without
  // nvidia-smi exits cleanly instead of failing to start.
  Process {
    id: nvidiaProc
    command: ["sh", "-c", "command -v nvidia-smi >/dev/null 2>&1 || exit 127; exec nvidia-smi --query-gpu=index,utilization.gpu,memory.used,memory.total,temperature.gpu,name --format=csv,noheader,nounits -l 2"]
    stdout: SplitParser {
      onRead: function(line) {
        var reading = Model.parseNvidiaLine(line)
        if (!reading || reading.index !== 0) return
        root.gpuSource = "nvidia"
        root.setGpu(reading)
      }
    }
    onExited: function(exitCode) {
      if (root.gpuSource === "nvidia") {
        // It worked and stopped (driver reload, killed): try again shortly.
        root.clearGpu()
        nvidiaRetry.restart()
      } else {
        amdDetect.running = true
      }
    }
  }

  Timer {
    id: nvidiaRetry
    interval: 10000
    onTriggered: nvidiaProc.running = true
  }

  Process {
    id: amdDetect
    command: ["sh", "-c", "for f in /sys/class/drm/card*/device/gpu_busy_percent; do [ -r \"$f\" ] && { dirname \"$f\"; exit 0; }; done; exit 1"]
    stdout: StdioCollector {
      onStreamFinished: {
        var dir = String(text || "").trim()
        if (dir.indexOf("/sys/class/drm/") === 0) {
          root.amdDir = dir
          root.gpuSource = "amd"
        } else {
          root.gpuSource = "none"
        }
      }
    }
  }

  FileView {
    id: amdBusyFile
    path: root.amdDir ? root.amdDir + "/gpu_busy_percent" : ""
    printErrors: false
    onLoaded: root.setGpu(Model.parseAmd(text(), root.amdUsedText, root.amdTotalText))
  }

  FileView {
    id: amdUsedFile
    path: root.amdDir ? root.amdDir + "/mem_info_vram_used" : ""
    printErrors: false
    onLoaded: root.amdUsedText = text()
  }

  FileView {
    id: amdTotalFile
    path: root.amdDir ? root.amdDir + "/mem_info_vram_total" : ""
    printErrors: false
    onLoaded: root.amdTotalText = text()
  }

  Component.onCompleted: {
    nvidiaProc.running = true
    cpuSensorDetect.running = true
  }
}
