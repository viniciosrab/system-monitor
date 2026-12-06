import QtQuick
import QtQuick.Shapes

// A small graph of percentages (0-100), newest on the right. Fewer samples
// than `capacity` leave the left side empty, so the graph fills in from the
// right as it starts. Drawn with the curve renderer for a clean, even line;
// `smoothing` averages each point with its neighbours for a calmer line, and
// a fillTop of 0 leaves out the area under it.
Item {
  id: spark

  property var values: []
  property int capacity: 60
  property color color: "white"
  property real lineWidth: 1.25
  property real fillTop: 0.35
  property real fillBottom: 0.03
  property bool smoothing: false

  function tint(alpha) { return Qt.rgba(color.r, color.g, color.b, alpha) }

  readonly property var line: {
    var list = values || []
    var n = Math.min(list.length, capacity)
    if (n < 2 || width <= 0 || height <= 0 || capacity < 2) return []
    var start = list.length - n
    var raw = []
    for (var i = 0; i < n; i++) raw.push(Math.max(0, Math.min(100, Number(list[start + i]) || 0)))
    var step = width / (capacity - 1)
    var inset = lineWidth / 2
    var points = []
    for (var j = 0; j < n; j++) {
      var v = raw[j]
      if (smoothing) {
        var a = raw[Math.max(0, j - 1)], b = raw[Math.min(n - 1, j + 1)]
        v = (a + 2 * v + b) / 4
      }
      points.push(Qt.point(width - (n - 1 - j) * step, height - inset - (height - lineWidth) * v / 100))
    }
    return points
  }

  readonly property var area: line.length < 2 ? []
    : [Qt.point(line[0].x, height)].concat(line).concat([Qt.point(width, height)])

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeColor: "transparent"
      fillColor: "transparent"
      fillGradient: spark.fillTop > 0 ? areaGradient : null
      property LinearGradient areaGradient: LinearGradient {
        x1: 0; y1: 0; x2: 0; y2: spark.height
        GradientStop { position: 0; color: spark.tint(spark.fillTop) }
        GradientStop { position: 1; color: spark.tint(spark.fillBottom) }
      }
      PathPolyline { path: spark.fillTop > 0 ? spark.area : [] }
    }

    ShapePath {
      strokeColor: spark.color
      strokeWidth: spark.lineWidth
      fillColor: "transparent"
      joinStyle: ShapePath.RoundJoin
      capStyle: ShapePath.RoundCap
      PathPolyline { path: spark.line }
    }
  }
}
