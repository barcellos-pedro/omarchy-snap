import QtQuick
import qs.Commons
import qs.Commons as Commons

// Miniature interactive layout thumbnail used in Snap Flyout, Snap Bar, and
// Snap Groups popup cards.
Item {
  id: root

  property var layout: null
  property int highlightedZone: -1
  property var occupiedZones: ({})
  property bool interactive: true
  property int zoneGap: Math.max(2, Style.space(3))
  property real tileRadius: Math.max(2, Math.min(6, Style.cornerRadius > 0 ? Math.round(Style.cornerRadius * 0.5) : 3))

  signal zoneHovered(int zoneIndex)
  signal zoneClicked(int zoneIndex)

  readonly property var zones: layout && Array.isArray(layout.zones) ? layout.zones : []

  Repeater {
    model: root.zones.length

    delegate: Rectangle {
      id: zoneTile
      required property int index
      readonly property var zone: root.zones[index] || { x: 0, y: 0, w: 1, h: 1 }
      readonly property bool isHighlighted: root.highlightedZone === index
      readonly property bool isOccupied: !!(root.occupiedZones && root.occupiedZones[index])

      readonly property real halfGap: root.zoneGap / 2
      readonly property real leftInset: zone.x > 0.001 ? halfGap : 0
      readonly property real rightInset: (zone.x + zone.w) < 0.999 ? halfGap : 0
      readonly property real topInset: zone.y > 0.001 ? halfGap : 0
      readonly property real bottomInset: (zone.y + zone.h) < 0.999 ? halfGap : 0

      x: Math.round(zone.x * root.width + leftInset)
      y: Math.round(zone.y * root.height + topInset)
      width: Math.max(8, Math.round(zone.w * root.width - leftInset - rightInset))
      height: Math.max(8, Math.round(zone.h * root.height - topInset - bottomInset))
      radius: root.tileRadius

      color: isHighlighted
        ? Commons.Color.menu.selectedBackground
        : (isOccupied
            ? Qt.rgba(Commons.Color.menu.selectedBackground.r, Commons.Color.menu.selectedBackground.g, Commons.Color.menu.selectedBackground.b, 0.45)
            : Qt.rgba(Commons.Color.menu.text.r, Commons.Color.menu.text.g, Commons.Color.menu.text.b, 0.14))

      border.width: 1
      border.color: isHighlighted
        ? Commons.Color.menu.selectedText
        : Qt.rgba(Commons.Color.menu.border.r, Commons.Color.menu.border.g, Commons.Color.menu.border.b, isOccupied ? 0.85 : 0.45)

      Behavior on color {
        ColorAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic }
      }

      MouseArea {
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: root.interactive
        cursorShape: root.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onEntered: root.zoneHovered(zoneTile.index)
        onClicked: root.zoneClicked(zoneTile.index)
      }
    }
  }
}
