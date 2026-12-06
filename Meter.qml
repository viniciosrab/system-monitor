import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// One reading on the bar, drawn in one of the styles in Model.STYLES:
//   graph    label, a graph of the last minute, percentage as small as the label
//   compact  label, percentage
//   icons    glyph, percentage
//   bars     label, a thin fill bar, percentage
//   minibars bars, tighter, with the percentage as small as the label
//   rings    label, a small ring gauge, percentage as small as the label
//   levels   a thin vertical fill bar, nothing else
// The percentage keeps the width of a two-digit reading so the bar doesn't
// shift as it changes.
WidgetButton {
  id: meter

  property string barStyle: "graph"
  property string label: ""
  property string icon: ""
  property real value: -1
  property var history: []

  readonly property bool showsLabel: ["graph", "compact", "bars", "minibars", "rings"].indexOf(barStyle) >= 0
  readonly property bool showsValue: ["graph", "compact", "icons", "bars", "minibars", "rings"].indexOf(barStyle) >= 0
  readonly property bool mini: ["graph", "minibars", "rings"].indexOf(barStyle) >= 0
  // graph, minibars and rings: the percentage in the label's size, right after its gauge
  readonly property real valueSize: mini ? Style.font.caption : fontSize
  readonly property real fill: Model.known(value) ? Math.max(0, Math.min(100, value)) : 0
  readonly property string valueText: Model.known(value)
    ? Commons.I18n.formatNumber(Math.round(value), 0) + "%"
    : "–"
  readonly property color valueColor: {
    var level = Model.level(value)
    return level === "urgent" ? Commons.Color.urgent : level === "warning" ? Commons.Color.warning : meter.foreground
  }

  labelVisible: false
  hasVisualContent: true
  horizontalMargin: barStyle === "levels" ? 1.5 : ["compact", "rings", "minibars"].indexOf(barStyle) >= 0 ? 4 : 5
  fixedWidth: vertical ? -1 : Math.ceil(content.implicitWidth + scaledHorizontalMargin * 2)
  fixedHeight: vertical ? Math.ceil(content.implicitHeight + scaledVerticalPadding * 2) : -1

  Grid {
    id: content
    anchors.centerIn: parent
    columns: meter.vertical ? 1 : 4
    columnSpacing: meter.mini ? Style.space(3) : meter.barStyle === "compact" ? Style.space(4) : Style.space(5)
    rowSpacing: Style.space(2)
    horizontalItemAlignment: Grid.AlignHCenter
    verticalItemAlignment: Grid.AlignVCenter
    scale: meter.pressScale

    Text {
      visible: meter.showsLabel
      textFormat: Text.PlainText
      text: meter.label
      color: Util.alpha(meter.foreground, 0.55)
      font.family: meter.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
      font.letterSpacing: 0.5
      renderType: Text.NativeRendering
    }

    Text {
      visible: meter.barStyle === "icons"
      textFormat: Text.PlainText
      text: meter.icon
      color: meter.foreground
      font.family: meter.fontFamily
      font.pixelSize: meter.fontSize
      renderType: Text.NativeRendering
    }

    Sparkline {
      visible: meter.barStyle === "graph" && !meter.vertical
      width: Style.space(23)
      height: Style.space(9)
      values: meter.history
      capacity: 30
      color: meter.valueColor
      lineWidth: 1
      fillTop: 0
      smoothing: true
    }

    // bars and minibars: a thin horizontal fill
    Rectangle {
      readonly property bool short: meter.barStyle === "minibars"
      visible: meter.barStyle === "bars" || short
      width: meter.vertical ? Style.space(16) : short ? Style.space(18) : Style.space(24)
      height: short ? Style.space(3) : Style.space(4)
      radius: height / 2
      color: Util.alpha(meter.foreground, 0.15)
      Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: parent.width * meter.fill / 100
        radius: parent.radius
        color: meter.valueColor
        Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      }
    }

    Ring {
      visible: meter.barStyle === "rings"
      width: Style.space(11)
      height: Style.space(11)
      value: meter.fill
      color: meter.valueColor
      thickness: Math.max(1.5, Style.space(2))
    }

    // levels: a thin vertical fill
    Rectangle {
      visible: meter.barStyle === "levels"
      width: meter.vertical ? Style.space(14) : Style.space(4)
      height: meter.vertical ? Style.space(4) : Style.space(14)
      radius: Math.min(width, height) / 2
      color: Util.alpha(meter.foreground, 0.15)
      Rectangle {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: meter.vertical ? parent.width * meter.fill / 100 : parent.width
        height: meter.vertical ? parent.height : parent.height * meter.fill / 100
        radius: parent.radius
        color: meter.valueColor
        Behavior on height { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
        Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      }
    }

    Text {
      visible: meter.showsValue
      textFormat: Text.PlainText
      width: meter.vertical ? implicitWidth : Math.ceil(Math.max(widest.advanceWidth, implicitWidth))
      // the small styles keep the number against their gauge; the others line numbers up on the right
      horizontalAlignment: meter.mini ? Text.AlignLeft : Text.AlignRight
      text: meter.valueText
      color: meter.valueColor
      font.family: meter.fontFamily
      font.pixelSize: meter.valueSize
      renderType: Text.NativeRendering

      TextMetrics {
        id: widest
        font.family: meter.fontFamily
        font.pixelSize: meter.valueSize
        text: Commons.I18n.formatNumber(88, 0) + "%"
      }
    }
  }
}
