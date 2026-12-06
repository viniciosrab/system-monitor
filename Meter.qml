import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// One reading on the bar: a glyph and a percentage. Its width is held at the
// width of a two-digit reading so the bar doesn't shift as numbers change.
WidgetButton {
  id: meter

  property string icon: ""
  property real value: -1

  readonly property string valueText: Model.known(value)
    ? Commons.I18n.formatNumber(Math.round(value), 0) + "%"
    : "–"

  text: vertical ? icon + "\n" + valueText : icon + " " + valueText
  active: Model.isHigh(value)
  horizontalMargin: 4
  fixedWidth: vertical ? -1 : Math.ceil(Math.max(current.advanceWidth, widest.advanceWidth)) + scaledHorizontalMargin * 2

  TextMetrics {
    id: current
    font.family: meter.fontFamily
    font.pixelSize: meter.fontSize
    text: meter.icon + " " + meter.valueText
  }

  TextMetrics {
    id: widest
    font.family: meter.fontFamily
    font.pixelSize: meter.fontSize
    text: meter.icon + " " + Commons.I18n.formatNumber(88, 0) + "%"
  }
}
