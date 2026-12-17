import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "Layouts.js" as Layouts

// Top-edge hover Snap Bar: a minimal 5px top-center trigger strip that reveals
// a compact single-row layout picker when hovered, without polling or pointer grabs.
PanelWindow {
  id: win

  property var service: null
  property bool expanded: false
  property int hoveredLayoutIndex: -1
  property int hoveredZoneIndex: -1

  readonly property var layouts: service ? service.layoutsForFocusedMonitor() : Layouts.STANDARD_LAYOUTS
  readonly property int thumbW: Style.space(66)
  readonly property int thumbH: Style.space(40)
  readonly property int stripWidth: Math.min(Style.space(640), layouts.length * (thumbW + Style.space(8)) + Style.space(20))
  readonly property int stripHeight: thumbH + Style.space(20)

  anchors { top: true }
  margins.top: 0
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  color: "transparent"

  implicitWidth: expanded ? stripWidth : Style.space(140)
  implicitHeight: expanded ? stripHeight + Style.space(8) : Style.space(6)

  Timer {
    id: collapseTimer
    interval: 220
    repeat: false
    onTriggered: {
      win.expanded = false
      win.hoveredLayoutIndex = -1
      win.hoveredZoneIndex = -1
    }
  }

  MouseArea {
    id: hoverZone
    anchors.fill: parent
    hoverEnabled: true
    onEntered: {
      collapseTimer.stop()
      if (!win.expanded && win.service) {
        win.service.refreshSnapshot(null)
      }
      win.expanded = true
    }
    onExited: collapseTimer.restart()

    // Subtle collapsed pill indicator at top edge
    Rectangle {
      visible: !win.expanded
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      width: Style.space(56)
      height: Style.space(4)
      radius: 2
      color: Qt.rgba(Commons.Color.menu.border.r, Commons.Color.menu.border.g, Commons.Color.menu.border.b, 0.35)
    }

    // Expanded layout strip
    Rectangle {
      id: stripCard
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: Style.space(4)
      width: win.stripWidth
      height: win.stripHeight
      radius: Style.cornerRadius
      color: Commons.Color.menu.background
      border.width: 1
      border.color: Commons.Color.menu.border
      opacity: win.expanded ? 1 : 0
      scale: win.expanded ? 1 : 0.96
      visible: opacity > 0.01

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(win.expanded ? 180 : 120)
          easing.type: Easing.OutCubic
        }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(win.expanded ? 180 : 120)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      Row {
        anchors.centerIn: parent
        spacing: Style.space(8)

        Repeater {
          model: win.layouts.length

          delegate: Rectangle {
            id: thumbWrap
            required property int index
            readonly property var preset: win.layouts[index]

            width: win.thumbW
            height: win.thumbH
            radius: Math.max(3, Style.cornerRadius - 3)
            color: Qt.rgba(Commons.Color.menu.text.r, Commons.Color.menu.text.g, Commons.Color.menu.text.b, 0.04)
            border.width: 1
            border.color: win.hoveredLayoutIndex === index
              ? Commons.Color.menu.selectedBackground
              : Qt.rgba(Commons.Color.menu.border.r, Commons.Color.menu.border.g, Commons.Color.menu.border.b, 0.3)

            LayoutPreview {
              anchors.fill: parent
              anchors.margins: Style.space(4)
              layout: thumbWrap.preset
              highlightedZone: win.hoveredLayoutIndex === thumbWrap.index ? win.hoveredZoneIndex : -1
              zoneGap: 2
              onZoneHovered: function(zi) {
                collapseTimer.stop()
                win.hoveredLayoutIndex = thumbWrap.index
                win.hoveredZoneIndex = zi
              }
              onZoneClicked: function(zi) {
                win.expanded = false
                win.hoveredLayoutIndex = -1
                win.hoveredZoneIndex = -1
                if (win.service) {
                  win.service.applyZone(thumbWrap.preset.id, zi, "", true)
                }
              }
            }
          }
        }
      }
    }
  }
}
