import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// CPU, memory and GPU use on the bar, each with a small graph of the last
// minute. The numbers come from the plugin's service (Service.qml), which
// samples once for every bar. Clicking opens the panel (Panel.qml).
BarWidget {
  id: root
  moduleName: "vinicios.system-monitor"

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("vinicios.system-monitor") : null
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false

  property real cpu: service ? service.cpu : -1
  property real memory: service ? service.memory : -1
  property real gpu: service ? service.gpu : -1
  property bool gpuShown: service ? service.gpuSource !== "none" : true
  property var cpuHistory: service ? service.cpuHistory : []
  property var memoryHistory: service ? service.memoryHistory : []
  property var gpuHistory: service ? service.gpuHistory : []

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    target.bar = root.bar
    target.settings = root.settings
    target.anchorItem = meters
    target.hostWidget = root
  }

  function open() { if (panelLoader.item) panelLoader.item.open() }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function toggle() { if (panelLoader.item) panelLoader.item.toggle() }
  function closeForPopoutSwitch() { if (panelLoader.item) panelLoader.item.closeForPopoutSwitch() }

  function tooltip(key, value) {
    if (root.opened) return ""
    return Model.known(value) ? strings.t(key).arg(Commons.I18n.formatNumber(Math.round(value), 0)) : ""
  }

  implicitWidth: meters.implicitWidth
  implicitHeight: meters.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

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

  Grid {
    id: meters
    anchors.centerIn: parent
    columns: root.bar && root.bar.vertical ? 1 : 3
    spacing: 0

    Meter {
      bar: root.bar
      label: strings.t("label.cpu")
      value: root.cpu
      history: root.cpuHistory
      tooltipText: root.tooltip("tooltip.cpu", root.cpu)
      onPressed: root.toggle()
    }

    Meter {
      bar: root.bar
      label: strings.t("label.memory")
      value: root.memory
      history: root.memoryHistory
      tooltipText: root.tooltip("tooltip.memory", root.memory)
      onPressed: root.toggle()
    }

    Meter {
      bar: root.bar
      visible: root.gpuShown
      label: strings.t("label.gpu")
      value: root.gpu
      history: root.gpuHistory
      tooltipText: root.tooltip("tooltip.gpu", root.gpu)
      onPressed: root.toggle()
    }
  }
}
