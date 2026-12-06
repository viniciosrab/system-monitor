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
// while a panel is open (watchers > 0). The parsing rules live in Model.js
// (tested in node).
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
  // CPU time read in the same pass so the two line up.
  Process {
    id: procStats
    command: ["sh", "-c", "getconf PAGESIZE; cd /proc && cat stat [0-9]*/stat 2>/dev/null"]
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

  Component.onCompleted: nvidiaProc.running = true
}
