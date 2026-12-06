import QtQuick

// A small area graph of percentages (0-100), newest on the right. Fewer
// samples than `capacity` leave the left side empty, so the graph fills in
// from the right as it starts.
Canvas {
  id: spark

  property var values: []
  property int capacity: 60
  property color color: "white"
  property real lineWidth: 1.25
  property real fillTop: 0.35
  property real fillBottom: 0.03

  function rgba(c, a) {
    return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")"
  }

  onValuesChanged: requestPaint()
  onColorChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    var list = values || []
    var n = Math.min(list.length, capacity)
    if (n < 2 || width <= 0 || height <= 0) return
    var start = list.length - n
    var step = width / (capacity - 1)
    var inset = lineWidth / 2
    function xAt(i) { return width - (n - 1 - i) * step }
    function yAt(i) {
      var v = Math.max(0, Math.min(100, Number(list[start + i]) || 0))
      return height - inset - (height - lineWidth) * v / 100
    }

    ctx.beginPath()
    ctx.moveTo(xAt(0), height)
    for (var i = 0; i < n; i++) ctx.lineTo(xAt(i), yAt(i))
    ctx.lineTo(width, height)
    ctx.closePath()
    var gradient = ctx.createLinearGradient(0, 0, 0, height)
    gradient.addColorStop(0, rgba(color, fillTop))
    gradient.addColorStop(1, rgba(color, fillBottom))
    ctx.fillStyle = gradient
    ctx.fill()

    ctx.beginPath()
    for (var j = 0; j < n; j++) {
      if (j === 0) ctx.moveTo(xAt(j), yAt(j))
      else ctx.lineTo(xAt(j), yAt(j))
    }
    ctx.lineWidth = lineWidth
    ctx.lineJoin = "round"
    ctx.strokeStyle = rgba(color, 1)
    ctx.stroke()
  }
}
