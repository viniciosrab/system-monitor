import QtQuick
import QtQuick.Shapes

// A small ring gauge: a faint track and an arc for the percentage, starting
// at the top and running clockwise. Drawn with the curve renderer so a ring
// this small stays smooth and even at any fill.
Item {
  id: ring

  property real value: 0
  property color color: "white"
  property real thickness: 2

  readonly property real fill: Math.max(0, Math.min(100, Number(value) || 0))
  readonly property real radius: Math.min(width, height) / 2 - thickness / 2

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeColor: Qt.rgba(ring.color.r, ring.color.g, ring.color.b, 0.22)
      strokeWidth: ring.thickness
      fillColor: "transparent"
      capStyle: ShapePath.FlatCap
      PathAngleArc {
        centerX: ring.width / 2
        centerY: ring.height / 2
        radiusX: ring.radius
        radiusY: ring.radius
        startAngle: 0
        sweepAngle: 360
      }
    }

    ShapePath {
      strokeColor: ring.fill > 0 ? ring.color : "transparent"
      strokeWidth: ring.thickness
      fillColor: "transparent"
      capStyle: ShapePath.FlatCap
      PathAngleArc {
        centerX: ring.width / 2
        centerY: ring.height / 2
        radiusX: ring.radius
        radiusY: ring.radius
        startAngle: -90
        sweepAngle: 360 * ring.fill / 100
      }
    }
  }
}
