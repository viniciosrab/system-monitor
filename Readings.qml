import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// The three readings (CPU, RAM, GPU) in one bar style. "divided" is
// minibars with a thin upright line between readings, "dashed" the same with
// a short dash; rings take the upright line too.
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

  readonly property bool vertical: bar ? bar.vertical : false
  readonly property bool dash: barStyle === "dashed"
  readonly property bool divided: barStyle === "divided" || barStyle === "rings" || dash
  readonly property string meterStyle: barStyle === "divided" || barStyle === "dashed" ? "minibars" : barStyle

  columns: vertical ? 1 : 5
  spacing: barStyle === "levels" ? Style.space(1) : 0
  verticalItemAlignment: Grid.AlignVCenter
  horizontalItemAlignment: Grid.AlignHCenter

  // Across the bar's direction, or along it as a dash.
  component Divider: Rectangle {
    readonly property bool along: readings.dash !== readings.vertical
    width: along ? Style.space(readings.dash ? 7 : 14) : 1
    height: along ? 1 : Style.space(readings.dash ? 7 : 14)
    color: Util.alpha(readings.foreground, 0.55)
  }

  Meter {
    bar: readings.bar
    interactive: readings.interactive
    fontFamily: readings.fontFamily
    foreground: readings.foreground
    barStyle: readings.meterStyle
    label: readings.labels.cpu
    icon: "\u{F0EE0}"
    value: readings.cpu
    history: readings.cpuHistory
    tooltipText: readings.tooltips.cpu
    onPressed: function(button) { readings.pressed(button) }
  }

  Divider { visible: readings.divided }

  Meter {
    bar: readings.bar
    interactive: readings.interactive
    fontFamily: readings.fontFamily
    foreground: readings.foreground
    barStyle: readings.meterStyle
    label: readings.labels.memory
    icon: "\u{F035B}"
    value: readings.memory
    history: readings.memoryHistory
    tooltipText: readings.tooltips.memory
    onPressed: function(button) { readings.pressed(button) }
  }

  Divider { visible: readings.divided && readings.gpuShown }

  Meter {
    visible: readings.gpuShown
    bar: readings.bar
    interactive: readings.interactive
    fontFamily: readings.fontFamily
    foreground: readings.foreground
    barStyle: readings.meterStyle
    label: readings.labels.gpu
    icon: "\u{F08AE}"
    value: readings.gpu
    history: readings.gpuHistory
    tooltipText: readings.tooltips.gpu
    onPressed: function(button) { readings.pressed(button) }
  }
}
