import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The panel the bar widget opens. Read top to bottom:
//   1. Uptime and load.
//   1. Under the title, one line on what is happening or just happened
//      (Model.verdict).
//   2. CPU, memory, GPU and network as four tiles in a 2×2 grid: the reading
//      large, two minutes of graph with its peak marked. A tile past its
//      limit turns over and names why (Model.tileState).
//   3. Disk space, one line and bar per disk.
//   4. The busiest apps, by CPU, memory or GPU (click the column to switch).
// A thin front end to Service.qml, which samples; the process list is kept
// in the background so it is there the moment the panel opens. Open it from a keybinding with:
//   omarchy-shell shell toggle vinicios.system-monitor
Panel {
  id: root
  moduleName: "vinicios.system-monitor"
  ipcTarget: "vinicios.system-monitor"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root
  property alias surface: panel

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("vinicios.system-monitor") : null
  readonly property color fg: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Util.alpha(fg, 0.55)
  readonly property color faint: Util.alpha(fg, 0.07)
  readonly property string fontName: bar ? bar.fontFamily : Style.font.family

  property string sortKey: "cpu"
  readonly property int processRows: 8
  readonly property var topProcesses: service ? Model.rankGroups(service.processes, sortKey, processRows) : []
  // Per-app GPU share comes from nvidia-smi pmon, so the column needs NVIDIA.
  readonly property bool appGpu: !!service && service.gpuSource === "nvidia"
  // App columns are as wide as their widest cell or header plus one gap, so
  // the space between columns is the same whatever each one holds.
  readonly property int columnGap: Style.space(16)
  function cpuCell(g) { return service && service.processesReady ? num(g.cpu, 1) + "%" : "–" }
  function memCell(g) { return size(g.memKib) }
  function gpuCell(g) { return service && service.processesReady ? num(g.gpu, 0) + "%" : "–" }
  function widestCell(cell) {
    var widest = ""
    for (var i = 0; i < topProcesses.length; i++) {
      var t = cell(topProcesses[i])
      if (t.length > widest.length) widest = t
    }
    return widest
  }
  function columnWidth(key) {
    var cell = key === "memory" ? memCellMetrics : key === "gpu" ? gpuCellMetrics : cpuCellMetrics
    var head = key === "memory" ? memHeadMetrics : key === "gpu" ? gpuHeadMetrics : cpuHeadMetrics
    return Math.ceil(Math.max(cell.advanceWidth, head.advanceWidth)) + columnGap
  }
  component CellMetrics: TextMetrics {
    font.family: root.fontName
    font.pixelSize: Style.font.body
  }
  component HeadMetrics: TextMetrics {
    font.family: root.fontName
    font.pixelSize: Style.font.caption
    font.bold: true
    font.letterSpacing: 1
    font.capitalization: Font.AllUppercase
  }
  CellMetrics { id: cpuCellMetrics; text: root.widestCell(root.cpuCell) }
  CellMetrics { id: memCellMetrics; text: root.widestCell(root.memCell) }
  CellMetrics { id: gpuCellMetrics; text: root.widestCell(root.gpuCell) }
  HeadMetrics { id: cpuHeadMetrics; text: tr.t("column.cpu") }
  HeadMetrics { id: memHeadMetrics; text: tr.t("column.memory") }
  HeadMetrics { id: gpuHeadMetrics; text: tr.t("column.gpu") }

  // Watching state handed to the service, so the process list is only read
  // while open; tracked so a panel destroyed while open still lets go.
  property var watchedService: null
  function syncWatch() {
    var want = root.opened && root.service ? root.service : null
    if (want === watchedService) return
    if (watchedService) watchedService.unwatch()
    watchedService = want
    if (want) want.watch()
  }
  onOpenedChanged: syncWatch()
  onServiceChanged: syncWatch()
  Component.onDestruction: if (watchedService) watchedService.unwatch()

  Translations { id: tr; directory: Qt.resolvedUrl("i18n") }

  function open() { root.controller.show() }
  function close() { root.controller.hide() }
  function toggle() { root.opened ? root.close() : root.open() }
  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function num(value, decimals) { return Commons.I18n.formatNumber(value, decimals) }
  function percent(value) { return Model.known(value) ? num(Math.round(value), 0) + "%" : "–" }
  function gib(kib) { return num(kib / 1048576, 1) }
  function diskSpace(used, total) {
    var tib = total >= 1099511627776
    var unit = tib ? 1099511627776 : 1073741824
    return tr.t(tib ? "disk.usedTib" : "disk.used").arg(num(used / unit, 1)).arg(num(total / unit, 1))
  }
  function size(kib) {
    return kib >= 1048576 ? tr.t("unit.gib").arg(num(kib / 1048576, 1)) : tr.t("unit.mib").arg(num(Math.round(kib / 1024), 0))
  }
  // A rate split for the network tile: the figure large, its unit small.
  function rateFigure(bytes) {
    if (!Model.known(bytes)) return { value: "–", unit: "" }
    var p = Model.rateParts(bytes)
    return { value: num(p.value, p.unit === "B" || p.value >= 10 ? 0 : 1), unit: tr.t("rate.unit").arg(p.unit) }
  }
  function rate(bytes) {
    if (!Model.known(bytes)) return "–"
    var p = Model.rateParts(bytes)
    return tr.t("rate").arg(num(p.value, p.unit === "B" || p.value >= 10 ? 0 : 1)).arg(p.unit)
  }
  function temperature(celsius) { return Model.known(celsius) ? tr.t("temperature").arg(num(celsius, 0)) : "" }
  function tempColor(celsius) {
    var level = Model.tempLevel(celsius)
    return level === "urgent" ? Commons.Color.urgent : level === "warning" ? Commons.Color.warning : root.dim
  }
  readonly property var netScaled: service ? Model.scaleTogether(service.netRxHistory, service.netTxHistory) : [[], []]

  function levelColor(value, normal) {
    var level = Model.level(value)
    return level === "urgent" ? Commons.Color.urgent : level === "warning" ? Commons.Color.warning : normal
  }

  readonly property string headerMeta: {
    var s = root.service
    var parts = []
    if (s && s.uptime) {
      var u = s.uptime
      parts.push(u.days > 0 ? tr.t("uptime.days").arg(u.days).arg(u.hours)
        : u.hours > 0 ? tr.t("uptime.hours").arg(u.hours).arg(u.minutes)
        : tr.t("uptime.minutes").arg(u.minutes))
    }
    return parts.join("  ·  ")
  }

  readonly property int sampleMs: service ? service.sampleMs : 2000

  readonly property string memoryText: {
    var s = root.service
    if (!s || !Model.known(s.memoryTotalKib)) return ""
    return tr.t("memory.used").arg(gib(s.memoryUsedKib)).arg(gib(s.memoryTotalKib))
  }

  function metricName(metric) { return tr.t(metric === "ram" ? "label.memory" : "label." + metric) }
  function word(key) { return key ? tr.t("word." + key) : "" }
  function ago(seconds) { return seconds === 0 ? tr.t("ago.now") : tr.t("ago.seconds").arg(seconds) }
  // "peak 92% · 34 s ago" for a history, its figure written by format.
  function peakLine(history, format) {
    var p = Model.peakOf(history, root.sampleMs)
    return p ? tr.t("peak.line").arg(format(p.value)).arg(ago(p.agoSeconds)) : ""
  }

  // The line under the title: what is happening, or just happened.
  readonly property var verdict: {
    var s = root.service
    if (!s) return { type: "calm" }
    return Model.verdict({
      cpu: s.cpu, ram: s.memory, gpu: s.gpuSource === "none" ? -1 : s.gpu,
      cpuTemp: s.cpuTemp, gpuTemp: s.gpuTemp, rx: s.netRx,
      cpuHistory: s.cpuHistory, gpuHistory: s.gpuSource === "none" ? [] : s.gpuHistory, sampleMs: root.sampleMs
    })
  }
  readonly property bool verdictAlert: verdict.type !== "calm" && verdict.type !== "peak"
  readonly property string verdictText: {
    var v = root.verdict
    if (v.type === "busy")
      return v.items.map(function(i) { return tr.t("verdict.item").arg(metricName(i.metric)).arg(word(i.word)).arg(num(i.value, 0)) }).join("  ·  ")
    if (v.type === "hot") return tr.t("verdict.hot").arg(metricName(v.metric)).arg(num(v.temp, 0))
    if (v.type === "download") return tr.t("verdict.download").arg(rate(v.rate))
    if (v.type === "peak") return tr.t("verdict.peak").arg(metricName(v.metric)).arg(num(v.value, 0)).arg(v.agoSeconds)
    return tr.t("verdict.calm")
  }

  component Caption: Text {
    textFormat: Text.PlainText
    color: root.dim
    font.family: root.fontName
    font.pixelSize: Style.font.caption
    font.bold: true
    font.letterSpacing: 1
    font.capitalization: Font.AllUppercase
    renderType: Text.NativeRendering
  }

  component Meta: Text {
    textFormat: Text.PlainText
    color: root.dim
    font.family: root.fontName
    font.pixelSize: Style.font.caption
    elide: Text.ElideRight
    renderType: Text.NativeRendering
  }

  // One reading in the 2×2 grid: its name and a corner figure (temperature,
  // upload) on top, the value large, two minutes of graph with its peak
  // marked, and a footer line. A tile past its limit (Model.tileState) turns
  // over to the foreground color and names why; calm tiles carry no word.
  component Tile: Rectangle {
    id: tile
    property string label: ""
    property string display: ""
    property string unit: ""
    property string corner: ""
    property color cornerColor: root.dim
    property var tileState: ({ hot: false, word: "" })
    property var history: []
    property var secondHistory: []
    // { index, value (0-100 on the graph's scale) }, or null for no dot.
    property var peak: null
    property string footer: ""
    readonly property bool hot: tileState.hot
    readonly property color ink: hot ? Commons.Color.background : root.fg
    readonly property color inkDim: hot ? Util.alpha(Commons.Color.background, 0.6) : root.dim
    readonly property real pad: Style.space(10)

    // Half the grid it sits in, less the gap.
    width: parent ? (parent.width - parent.columnSpacing) / 2 : 0
    height: Style.space(124)
    color: hot ? root.fg : root.faint
    Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }

    Item {
      id: tileTop
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: tile.pad
      implicitHeight: tileLabel.implicitHeight
      height: implicitHeight
      Caption { id: tileLabel; text: tile.label; color: tile.inkDim }
      Meta {
        anchors.right: parent.right
        anchors.baseline: tileLabel.baseline
        text: tile.corner
        color: tile.hot ? tile.inkDim : tile.cornerColor
      }
    }

    Item {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: tileTop.bottom
      anchors.leftMargin: tile.pad
      anchors.rightMargin: tile.pad
      anchors.topMargin: Style.space(8)
      height: bigValue.implicitHeight
      Text {
        id: bigValue
        textFormat: Text.PlainText
        text: tile.display
        color: tile.ink
        font.family: root.fontName
        font.pixelSize: Math.round(Style.font.body * 2)
        font.bold: true
        renderType: Text.NativeRendering
      }
      Text {
        id: unitText
        visible: tile.unit !== ""
        anchors.left: bigValue.right
        anchors.leftMargin: Style.space(4)
        anchors.baseline: bigValue.baseline
        textFormat: Text.PlainText
        text: tile.unit
        color: tile.ink
        font.family: root.fontName
        font.pixelSize: Style.font.body
        font.bold: true
        renderType: Text.NativeRendering
      }
      Text {
        visible: tile.hot
        anchors.left: unitText.visible ? unitText.right : bigValue.right
        anchors.leftMargin: Style.space(8)
        anchors.right: parent.right
        anchors.baseline: bigValue.baseline
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: root.word(tile.tileState.word)
        color: tile.ink
        font.family: root.fontName
        font.pixelSize: Style.font.caption
        font.bold: true
        renderType: Text.NativeRendering
      }
    }

    Item {
      id: graph
      readonly property int capacity: root.service ? root.service.historySize : 60
      readonly property real lineWidth: 1.5
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: footerText.top
      anchors.leftMargin: tile.pad
      anchors.rightMargin: tile.pad
      anchors.bottomMargin: Style.space(4)
      height: Style.space(38)

      Sparkline {
        anchors.fill: parent
        values: tile.history
        capacity: graph.capacity
        color: tile.hot ? tile.ink : Commons.Color.accent
        lineWidth: graph.lineWidth
      }

      Sparkline {
        visible: tile.secondHistory.length > 0
        anchors.fill: parent
        values: tile.secondHistory
        capacity: graph.capacity
        color: Util.alpha(tile.ink, 0.6)
        lineWidth: 1
        fillTop: 0
      }

      // The peak, placed as Sparkline places its points.
      Rectangle {
        readonly property int count: Math.min(tile.history.length, graph.capacity)
        readonly property int slot: tile.peak ? tile.peak.index - (tile.history.length - count) : -1
        visible: tile.peak !== null && count >= 2 && slot >= 0
        width: Style.space(5)
        height: width
        radius: width / 2
        color: tile.ink
        x: graph.width - (count - 1 - slot) * graph.width / (graph.capacity - 1) - width / 2
        y: graph.height - graph.lineWidth / 2 - (graph.height - graph.lineWidth) * Math.max(0, Math.min(100, tile.peak ? tile.peak.value : 0)) / 100 - height / 2
      }
    }

    Meta {
      id: footerText
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.margins: tile.pad
      text: tile.footer
      color: tile.inkDim
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(14)

        // 1. Title and uptime, then the verdict
        Item {
          width: parent.width
          implicitHeight: title.implicitHeight
          Text {
            id: title
            anchors.left: parent.left
            textFormat: Text.PlainText
            text: tr.t("panel.title")
            color: root.fg
            font.family: root.fontName
            font.pixelSize: Style.font.subtitle
            font.bold: true
            renderType: Text.NativeRendering
          }
          Meta {
            anchors.right: parent.right
            anchors.left: title.right
            anchors.leftMargin: Style.space(12)
            anchors.baseline: title.baseline
            horizontalAlignment: Text.AlignRight
            text: root.headerMeta
          }
        }

        Item {
          width: parent.width
          implicitHeight: verdictLine.implicitHeight
          Rectangle {
            id: verdictDot
            anchors.left: parent.left
            anchors.verticalCenter: verdictLine.verticalCenter
            width: Style.space(6)
            height: width
            color: root.verdictAlert ? root.fg : root.dim
          }
          Text {
            id: verdictLine
            anchors.left: verdictDot.right
            anchors.leftMargin: Style.space(8)
            anchors.right: parent.right
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.verdictText
            color: root.verdictAlert ? root.fg : root.dim
            font.family: root.fontName
            font.pixelSize: Style.font.body
            font.bold: root.verdictAlert
            renderType: Text.NativeRendering
          }
        }

        // 2. Readings: CPU, RAM, GPU and network in a 2×2 grid; without a
        // GPU the network tile takes its place.
        Grid {
          width: parent.width
          columns: 2
          columnSpacing: Style.space(8)
          rowSpacing: Style.space(8)

          Tile {
            readonly property var s: root.service
            readonly property var peakAt: s ? Model.peakOf(s.cpuHistory, root.sampleMs) : null
            label: tr.t("label.cpu")
            display: root.percent(s ? s.cpu : -1)
            corner: root.temperature(s ? s.cpuTemp : -1)
            cornerColor: root.tempColor(s ? s.cpuTemp : -1)
            tileState: Model.tileState("cpu", s ? s.cpu : -1, s ? s.cpuTemp : -1)
            history: s ? s.cpuHistory : []
            peak: peakAt
            footer: s ? root.peakLine(s.cpuHistory, root.percent) : ""
          }

          Tile {
            readonly property var s: root.service
            label: tr.t("label.memory")
            display: root.percent(s ? s.memory : -1)
            tileState: Model.tileState("ram", s ? s.memory : -1, -1)
            history: s ? s.memoryHistory : []
            footer: root.memoryText
          }

          Tile {
            readonly property var s: root.service
            readonly property var peakAt: s ? Model.peakOf(s.gpuHistory, root.sampleMs) : null
            visible: s ? s.gpuSource !== "none" : false
            label: tr.t("label.gpu")
            display: root.percent(s ? s.gpu : -1)
            corner: root.temperature(s ? s.gpuTemp : -1)
            cornerColor: root.tempColor(s ? s.gpuTemp : -1)
            tileState: Model.tileState("gpu", s ? s.gpu : -1, s ? s.gpuTemp : -1)
            history: s ? s.gpuHistory : []
            peak: peakAt
            footer: s ? root.peakLine(s.gpuHistory, root.percent) : ""
          }

          // Download large and filled, upload as the plain line; one scale.
          Tile {
            readonly property var s: root.service
            readonly property var down: root.rateFigure(s ? s.netRx : -1)
            readonly property var peakAt: s ? Model.peakOf(s.netRxHistory, root.sampleMs) : null
            label: tr.t("label.network")
            display: down.value
            unit: down.unit
            corner: tr.t("net.upload").arg(root.rate(s ? s.netTx : -1))
            tileState: Model.tileState("net", s ? s.netRx : -1, -1)
            history: root.netScaled[0]
            secondHistory: root.netScaled[1]
            peak: peakAt ? { index: peakAt.index, value: root.netScaled[0][peakAt.index] || 0 } : null
            footer: s ? root.peakLine(s.netRxHistory, root.rate) : ""
          }
        }

        // 3. Disk space: one line per disk.
        Column {
          readonly property var disks: root.service ? root.service.disks : []
          visible: disks.length > 0
          width: parent.width
          spacing: Style.space(8)

          Repeater {
            model: parent.disks
            Item {
              id: disk
              required property var modelData
              required property int index
              width: parent.width
              implicitHeight: diskValue.implicitHeight

              // "Disk" for a single disk; with several, each one's mount point.
              Text {
                id: diskLabel
                anchors.left: parent.left
                anchors.baseline: diskValue.baseline
                width: Style.space(52)
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: root.service && root.service.disks.length > 1 ? disk.modelData.mount : tr.t("label.disk")
                color: root.dim
                font.family: root.fontName
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1
                font.capitalization: root.service && root.service.disks.length > 1 ? Font.MixedCase : Font.AllUppercase
                renderType: Text.NativeRendering
              }
              Rectangle {
                anchors.left: diskLabel.right
                anchors.leftMargin: Style.space(10)
                anchors.right: diskSpace.left
                anchors.rightMargin: Style.space(10)
                anchors.verticalCenter: diskValue.verticalCenter
                height: Style.space(4)
                color: root.faint
                Rectangle {
                  anchors.left: parent.left
                  anchors.top: parent.top
                  anchors.bottom: parent.bottom
                  width: Math.max(1, parent.width * disk.modelData.percent / 100)
                  color: root.levelColor(disk.modelData.percent, Commons.Color.accent)
                  Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
                }
              }
              Meta {
                id: diskSpace
                anchors.right: diskValue.left
                anchors.rightMargin: Style.space(10)
                anchors.baseline: diskValue.baseline
                text: root.diskSpace(disk.modelData.usedBytes, disk.modelData.totalBytes)
              }
              Text {
                id: diskValue
                anchors.right: parent.right
                width: Style.space(36)
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: root.percent(disk.modelData.percent)
                color: root.levelColor(disk.modelData.percent, root.fg)
                font.family: root.fontName
                font.pixelSize: Style.font.body
                font.bold: true
                renderType: Text.NativeRendering
              }
            }
          }
        }

        PanelSeparator { width: parent.width }

        // 4. Busiest apps
        Column {
          width: parent.width
          spacing: Style.space(4)

          Item {
            width: parent.width
            implicitHeight: appsCaption.implicitHeight + Style.space(4)
            Caption {
              id: appsCaption
              anchors.left: parent.left
              text: tr.t("panel.apps")
            }
            Row {
              anchors.right: parent.right
              spacing: 0
              Repeater {
                model: [{ key: "cpu", label: tr.t("column.cpu") }, { key: "memory", label: tr.t("column.memory") }].concat(root.appGpu ? [{ key: "gpu", label: tr.t("column.gpu") }] : [])
                Caption {
                  required property var modelData
                  width: root.columnWidth(modelData.key)
                  horizontalAlignment: Text.AlignRight
                  text: modelData.label
                  color: root.sortKey === modelData.key ? root.fg : root.dim
                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.sortKey = parent.modelData.key
                  }
                }
              }
            }
          }

          Meta {
            visible: root.topProcesses.length === 0
            text: tr.t("panel.measuring")
          }

          Repeater {
            model: root.topProcesses
            Item {
              id: row
              required property var modelData
              width: parent.width
              height: Math.round(Style.font.body * 1.9)

              Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                height: parent.height - Style.space(4)
                width: parent.width * row.modelData.share
                color: Util.alpha(Commons.Color.accent, 0.12)
                Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
              }

              // A long name gives way; the count after it always shows.
              Row {
                anchors.left: parent.left
                anchors.leftMargin: Style.space(8)
                anchors.right: cpuText.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(8)
                Text {
                  width: Math.min(implicitWidth, parent.width - (countText.visible ? countText.implicitWidth + parent.spacing : 0))
                  textFormat: Text.PlainText
                  text: row.modelData.name
                  elide: Text.ElideRight
                  color: root.fg
                  font.family: root.fontName
                  font.pixelSize: Style.font.body
                  renderType: Text.NativeRendering
                }
                Text {
                  id: countText
                  visible: row.modelData.count > 1
                  textFormat: Text.PlainText
                  text: "×" + row.modelData.count
                  color: root.fg
                  font.family: root.fontName
                  font.pixelSize: Style.font.body
                  renderType: Text.NativeRendering
                }
              }
              Text {
                id: cpuText
                anchors.right: memText.left
                anchors.verticalCenter: parent.verticalCenter
                width: root.columnWidth("cpu")
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: root.cpuCell(row.modelData)
                color: root.sortKey === "cpu" ? root.fg : root.dim
                font.family: root.fontName
                font.pixelSize: Style.font.body
                renderType: Text.NativeRendering
              }
              Text {
                id: memText
                anchors.right: root.appGpu ? gpuText.left : parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: root.columnWidth("memory")
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: root.memCell(row.modelData)
                color: root.sortKey === "memory" ? root.fg : root.dim
                font.family: root.fontName
                font.pixelSize: Style.font.body
                renderType: Text.NativeRendering
              }
              Text {
                id: gpuText
                visible: root.appGpu
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: visible ? root.columnWidth("gpu") : 0
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: root.gpuCell(row.modelData)
                color: root.sortKey === "gpu" ? root.fg : root.dim
                font.family: root.fontName
                font.pixelSize: Style.font.body
                renderType: Text.NativeRendering
              }
            }
          }
        }
      }
    }
  }
}
