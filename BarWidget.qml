import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// CPU, memory and GPU use on the bar. The numbers come from the plugin's
// service (Service.qml), which samples once for every bar. Left click opens
// the panel (Panel.qml); right click opens a menu of bar styles, each shown
// live. The chosen style is saved in shell.json as this widget's "style".
BarWidget {
  id: root
  moduleName: "vinicios.system-monitor"

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("vinicios.system-monitor") : null
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false

  // Picked in the menu but not yet back from shell.json.
  property string pickedStyle: ""
  property string barStyle: pickedStyle !== "" ? pickedStyle : Model.normalizeStyle(setting("style", Model.STYLES[0]))
  property bool menuOpen: false

  property real cpu: service ? service.cpu : -1
  property real memory: service ? service.memory : -1
  property real gpu: service ? service.gpu : -1
  property bool gpuShown: service ? service.gpuSource !== "none" : true
  property var cpuHistory: service ? service.cpuHistory : []
  property var memoryHistory: service ? service.memoryHistory : []
  property var gpuHistory: service ? service.gpuHistory : []

  readonly property var labels: ({ cpu: strings.t("label.cpu"), memory: strings.t("label.memory"), gpu: strings.t("label.gpu") })

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    target.bar = root.bar
    target.settings = root.settings
    target.anchorItem = readings
    target.hostWidget = root
  }

  function open() { if (panelLoader.item) panelLoader.item.open() }
  function close() { if (panelLoader.item) panelLoader.item.close() }
  function toggle() { if (panelLoader.item) panelLoader.item.toggle() }
  function closeForPopoutSwitch() { if (panelLoader.item) panelLoader.item.closeForPopoutSwitch() }

  function pickStyle(style) {
    var next = Model.normalizeStyle(style)
    root.menuOpen = false
    if (next === root.barStyle) return
    root.pickedStyle = next
    // next is one of Model.STYLES, never free text.
    if (root.bar) root.bar.run("omarchy bar set vinicios.system-monitor style " + next)
  }

  function tooltip(key, value) {
    if (root.opened || root.menuOpen) return ""
    return Model.known(value) ? strings.t(key).arg(Commons.I18n.formatNumber(Math.round(value), 0)) : ""
  }

  implicitWidth: readings.implicitWidth
  implicitHeight: readings.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: {
    injectPanel()
    pickedStyle = ""
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  Readings {
    id: readings
    anchors.centerIn: parent
    bar: root.bar
    barStyle: root.barStyle
    cpu: root.cpu
    memory: root.memory
    gpu: root.gpu
    gpuShown: root.gpuShown
    cpuHistory: root.cpuHistory
    memoryHistory: root.memoryHistory
    gpuHistory: root.gpuHistory
    labels: root.labels
    tooltips: ({
      cpu: root.tooltip("tooltip.cpu", root.cpu),
      memory: root.tooltip("tooltip.memory", root.memory),
      gpu: root.tooltip("tooltip.gpu", root.gpu)
    })
    onPressed: function(button) {
      if (button === Qt.RightButton) {
        root.close()
        root.menuOpen = !root.menuOpen
      } else {
        root.menuOpen = false
        root.toggle()
      }
    }
  }

  // The style menu closes when the user clicks anywhere else.
  QtObject {
    id: menuOwner
    function close() { root.menuOpen = false }
  }

  PopupCard {
    id: menu
    anchorItem: readings
    bar: root.bar
    owner: menuOwner
    open: root.menuOpen
    contentWidth: menu.fittedContentWidth(Style.space(400))
    contentHeight: menu.fittedContentHeight(menuColumn.implicitHeight)

    Column {
      id: menuColumn
      width: parent.width
      spacing: Style.space(2)

      Text {
        textFormat: Text.PlainText
        text: strings.t("styles.title")
        color: Commons.Color.popups.text
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
        bottomPadding: Style.space(6)
      }

      Repeater {
        model: Model.STYLES
        Rectangle {
          id: option
          required property string modelData
          readonly property bool current: modelData === root.barStyle
          width: menuColumn.width
          height: Math.max(preview.implicitHeight, Style.space(30))
          radius: Style.space(6)
          color: current ? Util.alpha(Commons.Color.popups.text, 0.12)
            : hover.hovered ? Util.alpha(Commons.Color.popups.text, 0.06) : "transparent"

          HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }

          Text {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: strings.t("style." + option.modelData)
            color: Commons.Color.popups.text
            opacity: option.current ? 1 : 0.7
            font.family: root.bar ? root.bar.fontFamily : Style.font.family
            font.pixelSize: Style.font.body
            font.bold: option.current
          }

          Readings {
            id: preview
            anchors.right: parent.right
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            interactive: false
            fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
            foreground: Commons.Color.popups.text
            barStyle: option.modelData
            cpu: root.cpu
            memory: root.memory
            gpu: root.gpu
            gpuShown: root.gpuShown
            cpuHistory: root.cpuHistory
            memoryHistory: root.memoryHistory
            gpuHistory: root.gpuHistory
            labels: root.labels
          }

          MouseArea {
            anchors.fill: parent
            onClicked: root.pickStyle(option.modelData)
          }
        }
      }
    }
  }
}
