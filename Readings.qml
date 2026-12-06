import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// The three readings (CPU, RAM, GPU) in one bar style. Used on the bar and,
// as live previews, in the style menu.
Grid {
  id: readings

  property var bar: null
  property string barStyle: "graph"
  property bool interactive: true
  property string fontFamily: bar ? bar.fontFamily : Style.font.family
  property color foreground: bar ? bar.barForeground : Commons.Color.foreground

  property real cpu: -1
  property real memory: -1
  property real gpu: -1
  property bool gpuShown: true
  property var cpuHistory: []
  property var memoryHistory: []
  property var gpuHistory: []

  property var labels: ({ cpu: "CPU", memory: "RAM", gpu: "GPU" })
  property var tooltips: ({ cpu: "", memory: "", gpu: "" })

  signal pressed(int button)

  columns: bar && bar.vertical ? 1 : 3
  spacing: barStyle === "levels" ? Style.space(1) : 0

  Meter {
    bar: readings.bar
    interactive: readings.interactive
    fontFamily: readings.fontFamily
    foreground: readings.foreground
    barStyle: readings.barStyle
    label: readings.labels.cpu
    icon: "\u{F0EE0}"
    value: readings.cpu
    history: readings.cpuHistory
    tooltipText: readings.tooltips.cpu
    onPressed: function(button) { readings.pressed(button) }
  }

  Meter {
    bar: readings.bar
    interactive: readings.interactive
    fontFamily: readings.fontFamily
    foreground: readings.foreground
    barStyle: readings.barStyle
    label: readings.labels.memory
    icon: "\u{F035B}"
    value: readings.memory
    history: readings.memoryHistory
    tooltipText: readings.tooltips.memory
    onPressed: function(button) { readings.pressed(button) }
  }

  Meter {
    visible: readings.gpuShown
    bar: readings.bar
    interactive: readings.interactive
    fontFamily: readings.fontFamily
    foreground: readings.foreground
    barStyle: readings.barStyle
    label: readings.labels.gpu
    icon: "\u{F08AE}"
    value: readings.gpu
    history: readings.gpuHistory
    tooltipText: readings.tooltips.gpu
    onPressed: function(button) { readings.pressed(button) }
  }
}
