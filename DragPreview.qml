import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Click-through translucent drop-zone preview shown while dragging a window
// near a monitor edge or corner.
PanelWindow {
  id: win

  property var service: null

  readonly property var preview: service ? service.dragPreview : null
  readonly property bool hasPreview: !!(preview && preview.zoneRect)
  readonly property var activeRect: hasPreview ? preview.zoneRect : _lastRect

  property var _lastRect: null
  property bool _morphEnabled: false

  onHasPreviewChanged: {
    if (hasPreview && preview && preview.zoneRect) {
      _lastRect = preview.zoneRect
      // Enable smooth geometry morphing only after initial placement
      Qt.callLater(function() { if (win.hasPreview) win._morphEnabled = true })
    } else {
      _morphEnabled = false
    }
  }

  onPreviewChanged: {
    if (preview && preview.zoneRect) {
      _lastRect = preview.zoneRect
    }
  }

  readonly property var targetScreen: {
    var monName = preview ? String(preview.monitorName || "") : ""
    if (!monName) return null
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) {
      if (screens[i] && String(screens[i].name) === monName) return screens[i]
    }
    return null
  }

  screen: targetScreen || (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null)
  visible: hasPreview || previewBox.opacity > 0.01
  anchors { top: true; left: true; bottom: true; right: true }
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  color: "transparent"

  // Completely click-through so window dragging is never interrupted
  mask: Region {}

  Rectangle {
    id: previewBox
    readonly property color accentCol: Commons.Color.menu.selectedBackground
    readonly property color bgCol: Commons.Color.menu.background
    readonly property color borderCol: Commons.Color.menu.border

    x: win.activeRect ? win.activeRect.localX : 0
    y: win.activeRect ? win.activeRect.localY : 0
    width: win.activeRect ? win.activeRect.localWidth : 0
    height: win.activeRect ? win.activeRect.localHeight : 0
    radius: Style.cornerRadius

    // Frosted translucent surface with subtle accent tint
    color: Qt.rgba(
      bgCol.r * 0.65 + accentCol.r * 0.35,
      bgCol.g * 0.65 + accentCol.g * 0.35,
      bgCol.b * 0.65 + accentCol.b * 0.35,
      0.34
    )
    border.width: Math.max(2, Style.space(2))
    border.color: Qt.rgba(borderCol.r, borderCol.g, borderCol.b, 0.72)

    opacity: win.hasPreview ? 1 : 0
    scale: win.hasPreview ? 1 : 0.97

    Behavior on opacity {
      NumberAnimation {
        duration: Style.duration(win.hasPreview ? 140 : 100)
        easing.type: Easing.OutCubic
      }
    }
    Behavior on scale {
      NumberAnimation {
        duration: Style.duration(win.hasPreview ? 160 : 100)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }
    Behavior on x {
      enabled: win._morphEnabled
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }
    Behavior on y {
      enabled: win._morphEnabled
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }
    Behavior on width {
      enabled: win._morphEnabled
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }
    Behavior on height {
      enabled: win._morphEnabled
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
    }

    // Subtle inner highlight border for depth
    Rectangle {
      anchors.fill: parent
      anchors.margins: parent.border.width
      radius: Math.max(2, parent.radius - parent.border.width)
      color: "transparent"
      border.width: 1
      border.color: Qt.rgba(Commons.Color.menu.text.r, Commons.Color.menu.text.g, Commons.Color.menu.text.b, 0.14)
    }
  }
}
