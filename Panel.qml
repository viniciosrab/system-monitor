import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The panel the bar widget opens. Read top to bottom:
//   1. Uptime and load.
//   2. CPU, memory and GPU: the reading now, two minutes of graph, details.
//      CPU adds one bar per thread.
//   3. The busiest apps, by CPU or memory (click the column to switch).
// A thin front end to Service.qml, which samples; the process list is read
// only while this panel is open. Open it from a keybinding with:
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
  readonly property var topProcesses: service ? Model.sortGroups(service.processes, sortKey, processRows) : []
  readonly property real topValue: {
    var top = topProcesses.length > 0 ? topProcesses[0] : null
    if (!top) return 0
    return sortKey === "memory" ? top.memKib : top.cpu
  }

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
  function size(kib) {
    return kib >= 1048576 ? tr.t("unit.gib").arg(num(kib / 1048576, 1)) : tr.t("unit.mib").arg(num(Math.round(kib / 1024), 0))
  }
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

  readonly property string cpuMeta: {
    var s = root.service
    if (!s) return ""
    var parts = []
    if (s.cores.length > 0) parts.push(tr.tn("cpu.threads", s.cores.length).arg(s.cores.length))
    if (s.loadavg) parts.push(tr.t("load").arg(num(s.loadavg[0], 2)))
    return parts.join("  ·  ")
  }

  readonly property string memoryMeta: {
    var s = root.service
    if (!s || !Model.known(s.memoryTotalKib)) return ""
    var parts = [tr.t("memory.used").arg(gib(s.memoryUsedKib)).arg(gib(s.memoryTotalKib))]
    if (s.swapTotalKib > 0) parts.push(tr.t("memory.swap").arg(gib(s.swapUsedKib)).arg(gib(s.swapTotalKib)))
    return parts.join("  ·  ")
  }

  readonly property string gpuMeta: {
    var s = root.service
    if (!s) return ""
    var parts = []
    if (s.gpuName) parts.push(s.gpuName)
    if (Model.known(s.gpuMemUsedMib) && s.gpuMemTotalMib > 0)
      parts.push(tr.t("gpu.vram").arg(num(s.gpuMemUsedMib / 1024, 1)).arg(num(s.gpuMemTotalMib / 1024, 1)))
    if (Model.known(s.gpuTemp)) parts.push(tr.t("gpu.temperature").arg(num(s.gpuTemp, 0)))
    return parts.join("  ·  ")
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

  // A reading: its name and value on one line, the graph, and details below.
  component MetricCard: Column {
    id: card
    property string label: ""
    property real value: -1
    property var history: []
    property string meta: ""
    readonly property color tint: root.levelColor(value, Commons.Color.accent)
    default property alias extra: extraSlot.data

    width: parent ? parent.width : 0
    spacing: Style.space(6)

    Item {
      width: parent.width
      implicitHeight: valueText.implicitHeight
      Caption {
        anchors.left: parent.left
        anchors.baseline: valueText.baseline
        text: card.label
      }
      Meta {
        anchors.left: parent.left
        anchors.leftMargin: Style.space(44)
        anchors.right: valueText.left
        anchors.rightMargin: Style.space(8)
        anchors.baseline: valueText.baseline
        horizontalAlignment: Text.AlignRight
        text: card.meta
      }
      Text {
        id: valueText
        anchors.right: parent.right
        textFormat: Text.PlainText
        text: root.percent(card.value)
        color: root.levelColor(card.value, root.fg)
        font.family: root.fontName
        font.pixelSize: Style.font.subtitle
        font.bold: true
        renderType: Text.NativeRendering
      }
    }

    Rectangle {
      width: parent.width
      height: Style.space(46)
      radius: Style.space(6)
      color: root.faint
      clip: true

      // 50% guide
      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        y: Math.round(parent.height / 2)
        height: 1
        color: Util.alpha(root.fg, 0.06)
      }

      Sparkline {
        anchors.fill: parent
        anchors.topMargin: Style.space(4)
        values: card.history
        capacity: root.service ? root.service.historySize : 60
        color: card.tint
        lineWidth: 1.5
      }
    }

    Item {
      id: extraSlot
      width: parent.width
      implicitHeight: childrenRect.height
      visible: children.length > 0
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(360))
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

        // 1. Title, uptime and load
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

        // 2. Readings
        MetricCard {
          label: tr.t("label.cpu")
          value: root.service ? root.service.cpu : -1
          history: root.service ? root.service.cpuHistory : []
          meta: root.cpuMeta

          // One bar per thread
          Row {
            id: coreRow
            readonly property var cores: root.service ? root.service.cores : []
            readonly property real gap: Style.space(2)
            width: parent.width
            height: Style.space(16)
            spacing: gap
            Repeater {
              model: coreRow.cores.length
              Rectangle {
                required property int index
                readonly property real value: coreRow.cores[index] || 0
                width: (coreRow.width - coreRow.gap * (coreRow.cores.length - 1)) / Math.max(1, coreRow.cores.length)
                height: coreRow.height
                radius: Style.space(2)
                color: root.faint
                Rectangle {
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.bottom: parent.bottom
                  height: Math.max(1, parent.height * parent.value / 100)
                  radius: parent.radius
                  color: root.levelColor(parent.value, Commons.Color.accent)
                  Behavior on height { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
                }
              }
            }
          }
        }

        MetricCard {
          label: tr.t("label.memory")
          value: root.service ? root.service.memory : -1
          history: root.service ? root.service.memoryHistory : []
          meta: root.memoryMeta
        }

        MetricCard {
          visible: root.service ? root.service.gpuSource !== "none" : false
          label: tr.t("label.gpu")
          value: root.service ? root.service.gpu : -1
          history: root.service ? root.service.gpuHistory : []
          meta: root.gpuMeta
        }

        PanelSeparator { width: parent.width }

        // 3. Busiest apps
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
                model: [{ key: "cpu", label: tr.t("column.cpu") }, { key: "memory", label: tr.t("column.memory") }]
                Caption {
                  required property var modelData
                  width: Style.space(68)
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
              readonly property real share: root.topValue > 0
                ? (root.sortKey === "memory" ? modelData.memKib : modelData.cpu) / root.topValue : 0
              width: parent.width
              height: Math.round(Style.font.body * 1.9)

              Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                height: parent.height - Style.space(4)
                width: Math.max(0, parent.width * row.share)
                radius: Style.space(4)
                color: Util.alpha(Commons.Color.accent, 0.12)
                Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
              }

              Text {
                anchors.left: parent.left
                anchors.leftMargin: Style.space(8)
                anchors.right: cpuText.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: row.modelData.count > 1 ? row.modelData.name + "  ×" + row.modelData.count : row.modelData.name
                elide: Text.ElideRight
                color: root.fg
                font.family: root.fontName
                font.pixelSize: Style.font.body
                renderType: Text.NativeRendering
              }
              Text {
                id: cpuText
                anchors.right: memText.left
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(68)
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: root.service && root.service.processesReady ? root.num(row.modelData.cpu, 1) + "%" : "–"
                color: root.sortKey === "cpu" ? root.fg : root.dim
                font.family: root.fontName
                font.pixelSize: Style.font.body
                renderType: Text.NativeRendering
              }
              Text {
                id: memText
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(68)
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: root.size(row.modelData.memKib)
                color: root.sortKey === "memory" ? root.fg : root.dim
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
