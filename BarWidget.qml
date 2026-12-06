import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// CPU, memory and GPU use on the bar. The numbers come from the plugin's
// service (Service.qml), which samples once for every bar. Hovering a reading
// shows its details; clicking opens btop.
BarWidget {
  id: root
  moduleName: "vinicios.system-monitor"

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("vinicios.system-monitor") : null

  property real cpu: service ? service.cpu : -1
  property real memory: service ? service.memory : -1
  property real gpu: service ? service.gpu : -1
  property bool gpuShown: service ? service.gpuSource !== "none" : true

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function gib(value, divisor) {
    return Commons.I18n.formatNumber(value / divisor, 1)
  }

  function percent(value) {
    return Commons.I18n.formatNumber(Math.round(value), 0)
  }

  function openMonitor() {
    if (root.bar) root.bar.run("omarchy-launch-or-focus-tui btop")
  }

  readonly property string cpuTooltip: Model.known(root.cpu) ? strings.t("tooltip.cpu").arg(percent(root.cpu)) : strings.t("tooltip.cpuWaiting")

  readonly property string memoryTooltip: {
    var s = root.service
    if (!Model.known(root.memory)) return strings.t("tooltip.memoryWaiting")
    if (!s || !Model.known(s.memoryTotalKib)) return strings.t("tooltip.memory").arg(percent(root.memory))
    return strings.t("tooltip.memoryDetail").arg(percent(root.memory)).arg(gib(s.memoryUsedKib, 1048576)).arg(gib(s.memoryTotalKib, 1048576))
  }

  readonly property string gpuTooltip: {
    var s = root.service
    if (!Model.known(root.gpu)) return strings.t("tooltip.gpuWaiting")
    var lines = [strings.t("tooltip.gpu").arg(percent(root.gpu))]
    if (s && Model.known(s.gpuMemUsedMib) && s.gpuMemTotalMib > 0)
      lines.push(strings.t("tooltip.vram").arg(gib(s.gpuMemUsedMib, 1024)).arg(gib(s.gpuMemTotalMib, 1024)))
    if (s && Model.known(s.gpuTemp))
      lines.push(strings.t("tooltip.temperature").arg(Commons.I18n.formatNumber(s.gpuTemp, 0)))
    return lines.join("\n")
  }

  implicitWidth: meters.implicitWidth
  implicitHeight: meters.implicitHeight

  Grid {
    id: meters
    anchors.centerIn: parent
    columns: root.bar && root.bar.vertical ? 1 : 3
    spacing: 0

    Meter {
      bar: root.bar
      icon: "\u{F0EE0}"
      value: root.cpu
      tooltipText: root.cpuTooltip
      onPressed: root.openMonitor()
    }

    Meter {
      bar: root.bar
      icon: "\u{F035B}"
      value: root.memory
      tooltipText: root.memoryTooltip
      onPressed: root.openMonitor()
    }

    Meter {
      bar: root.bar
      visible: root.gpuShown
      icon: "\u{F08AE}"
      value: root.gpu
      tooltipText: root.gpuTooltip
      onPressed: root.openMonitor()
    }
  }
}
