import QtQuick

// A small ring gauge: a faint track and an arc for the percentage, starting
// at the top and running clockwise.
Canvas {
  id: ring

  property real value: 0
  property color color: "white"
  property real thickness: 2

  function rgba(c, a) {
    return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")"
  }

  onValueChanged: requestPaint()
  onColorChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    var r = Math.min(width, height) / 2 - thickness / 2
    if (r <= 0) return
    var cx = width / 2
    var cy = height / 2
    ctx.lineWidth = thickness
    ctx.lineCap = "round"

    ctx.beginPath()
    ctx.arc(cx, cy, r, 0, Math.PI * 2)
    ctx.strokeStyle = rgba(color, 0.18)
    ctx.stroke()

    var v = Math.max(0, Math.min(100, Number(value) || 0))
    if (v <= 0) return
    ctx.beginPath()
    ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * v / 100)
    ctx.strokeStyle = rgba(color, 1)
    ctx.stroke()
  }
}
