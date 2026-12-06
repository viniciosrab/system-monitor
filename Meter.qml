import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// One reading on the bar: a dim label, a small graph of the last minute and
// the percentage. The number keeps the width of a two-digit reading so the
// bar doesn't shift as it changes.
WidgetButton {
  id: meter

  property string label: ""
  property real value: -1
  property var history: []

  readonly property string valueText: Model.known(value)
    ? Commons.I18n.formatNumber(Math.round(value), 0) + "%"
    : "–"
  readonly property color valueColor: {
    var level = Model.level(value)
    return level === "urgent" ? Commons.Color.urgent : level === "warning" ? Commons.Color.warning : meter.foreground
  }

  labelVisible: false
  hasVisualContent: true
  horizontalMargin: 5
  fixedWidth: vertical ? -1 : Math.ceil(content.implicitWidth + scaledHorizontalMargin * 2)
  fixedHeight: vertical ? Math.ceil(content.implicitHeight + scaledVerticalPadding * 2) : -1

  Grid {
    id: content
    anchors.centerIn: parent
    columns: meter.vertical ? 1 : 3
    columnSpacing: Style.space(5)
    rowSpacing: Style.space(1)
    horizontalItemAlignment: Grid.AlignHCenter
    verticalItemAlignment: Grid.AlignVCenter
    scale: meter.pressScale

    Text {
      textFormat: Text.PlainText
      text: meter.label
      color: Util.alpha(meter.foreground, 0.55)
      font.family: meter.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
      font.letterSpacing: 0.5
      renderType: Text.NativeRendering
    }

    Sparkline {
      visible: !meter.vertical
      width: Style.space(26)
      height: Style.space(12)
      values: meter.history
      capacity: 30
      color: meter.valueColor
      lineWidth: 1
    }

    Text {
      textFormat: Text.PlainText
      width: meter.vertical ? implicitWidth : Math.ceil(Math.max(widest.advanceWidth, implicitWidth))
      horizontalAlignment: Text.AlignRight
      text: meter.valueText
      color: meter.valueColor
      font.family: meter.fontFamily
      font.pixelSize: meter.fontSize
      renderType: Text.NativeRendering

      TextMetrics {
        id: widest
        font.family: meter.fontFamily
        font.pixelSize: meter.fontSize
        text: Commons.I18n.formatNumber(88, 0) + "%"
      }
    }
  }
}
