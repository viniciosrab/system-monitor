import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// CPU, memory and GPU use on the bar. The numbers come from the plugin's
// service (Service.qml), which samples once for every bar. Left click opens
// the panel (Panel.qml); right click switches to the next bar style
// (Model.STYLES), saved in shell.json as this widget's "style".
BarWidget {
  id: root
  moduleName: "vinicios.system-monitor"

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("vinicios.system-monitor") : null
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false

  // Picked with right click but not yet back from shell.json.
  property string pickedStyle: ""
  property string barStyle: pickedStyle !== "" ? pickedStyle : Model.normalizeStyle(setting("style", Model.STYLES[0]))

  property real cpu: service ? service.cpu : -1
  property real memory: service ? service.memory : -1
  property real gpu: service ? service.gpu : -1
  property bool gpuShown: service ? service.gpuSource !== "none" : true
  property var cpuHistory: service ? service.cpuHistory : []
  property var memoryHistory: service ? service.memoryHistory : []
  property var gpuHistory: service ? service.gpuHistory : []

  readonly property var labels: ({ cpu: strings.t("label.cpu"), memory: strings.t("label.memory"), gpu: strings.t("label.gpu") })

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    target.bar = root.bar
    target.settings = root.settings
    target.anchorItem = readings
    target.hostWidget = root
  }

  function open() { if (panelLoader.item) panelLoader.item.open() }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function toggle() { if (panelLoader.item) panelLoader.item.toggle() }
  function closeForPopoutSwitch() { if (panelLoader.item) panelLoader.item.closeForPopoutSwitch() }

  function cycleStyle() {
    var next = Model.nextStyle(root.barStyle)
    root.pickedStyle = next
    // next is one of Model.STYLES, never free text.
    if (root.bar) root.bar.run("omarchy bar set vinicios.system-monitor style " + next)
  }

  function tooltip(key, value) {
    if (root.opened) return ""
    return Model.known(value) ? strings.t(key).arg(Commons.I18n.formatNumber(Math.round(value), 0)) : ""
  }

  implicitWidth: readings.implicitWidth
  implicitHeight: readings.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: {
    injectPanel()
    pickedStyle = ""
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  Readings {
    id: readings
    anchors.centerIn: parent
    bar: root.bar
    barStyle: root.barStyle
    cpu: root.cpu
    memory: root.memory
    gpu: root.gpu
    gpuShown: root.gpuShown
    cpuHistory: root.cpuHistory
    memoryHistory: root.memoryHistory
    gpuHistory: root.gpuHistory
    labels: root.labels
    tooltips: ({
      cpu: root.tooltip("tooltip.cpu", root.cpu),
      memory: root.tooltip("tooltip.memory", root.memory),
      gpu: root.tooltip("tooltip.gpu", root.gpu)
    })
    onPressed: function(button) {
      if (button === Qt.RightButton) root.cycleStyle()
      else root.toggle()
    }
  }
}
