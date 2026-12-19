import QtQuick
import qs.Commons

// Centered Snap Layouts flyout card (`Super + Z`).
// Owns preset grid rendering, hover/click interaction, and keyboard navigation.
Rectangle {
  id: card

  property var layouts: []
  property bool hasActiveWindow: false
  property var strings: null
  property color bg: "transparent"
  property color fg: "white"
  property color borderColor: "gray"
  property color selectedBg: "blue"
  property int cornerRadius: Style.cornerRadius

  property int selectedLayoutIndex: 0
  property int selectedZoneIndex: 0

  signal zoneSelected(string layoutId, int zoneIndex)

  function resetSelection() {
    card.selectedLayoutIndex = Math.min(card.selectedLayoutIndex, Math.max(0, card.layouts.length - 1))
    card.selectedZoneIndex = 0
  }

  function applySelected() {
    if (!Array.isArray(card.layouts) || card.layouts.length === 0) return false
    var idx = Math.max(0, Math.min(card.selectedLayoutIndex, card.layouts.length - 1))
    var layout = card.layouts[idx]
    var zi = Math.max(0, Math.min(card.selectedZoneIndex, layout.zones.length - 1))
    card.zoneSelected(layout.id, zi)
    return true
  }

  function moveSelection(dx, dy) {
    if (!Array.isArray(card.layouts) || card.layouts.length === 0) return
    var cols = Math.min(3, card.layouts.length)
    var currentLayout = card.layouts[card.selectedLayoutIndex]
    var zoneCount = currentLayout ? currentLayout.zones.length : 1

    if (dx !== 0) {
      var nextZone = card.selectedZoneIndex + dx
      if (nextZone >= 0 && nextZone < zoneCount) {
        card.selectedZoneIndex = nextZone
      } else {
        var nextLayout = (card.selectedLayoutIndex + (dx > 0 ? 1 : -1) + card.layouts.length) % card.layouts.length
        card.selectedLayoutIndex = nextLayout
        card.selectedZoneIndex = dx > 0 ? 0 : (card.layouts[nextLayout].zones.length - 1)
      }
    } else if (dy !== 0) {
      var rowNext = card.selectedLayoutIndex + dy * cols
      if (rowNext >= 0 && rowNext < card.layouts.length) {
        card.selectedLayoutIndex = rowNext
        card.selectedZoneIndex = Math.min(card.selectedZoneIndex, card.layouts[rowNext].zones.length - 1)
      }
    }
  }

  function handleKey(event, rk) {
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
      event.accepted = true
      card.applySelected()
      return true
    }
    if (rk === Qt.Key_Left) {
      event.accepted = true
      card.moveSelection(-1, 0)
      return true
    }
    if (rk === Qt.Key_Right) {
      event.accepted = true
      card.moveSelection(1, 0)
      return true
    }
    if (event.key === Qt.Key_Up) {
      event.accepted = true
      card.moveSelection(0, -1)
      return true
    }
    if (event.key === Qt.Key_Down) {
      event.accepted = true
      card.moveSelection(0, 1)
      return true
    }
    if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
      var numIdx = event.key - Qt.Key_1
      if (numIdx < card.layouts.length) {
        event.accepted = true
        card.selectedLayoutIndex = numIdx
        card.selectedZoneIndex = 0
      }
      return true
    }
    return false
  }

  height: flyoutCol.implicitHeight + Style.space(32)
  radius: card.cornerRadius
  color: card.bg
  border.width: Math.max(1, Style.space(2))
  border.color: card.borderColor

  // Swallow clicks inside the card so they don't dismiss via scrim
  MouseArea { anchors.fill: parent }

  Column {
    id: flyoutCol
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: Style.space(16)
    spacing: Style.space(12)

    Row {
      width: parent.width
      spacing: Style.space(8)

      PlainText {
        text: card.strings ? card.strings.t("flyout.title") : ""
        color: card.fg
        font.pixelSize: Style.font.title
        font.bold: true
      }

      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        text: card.strings ? (card.hasActiveWindow ? card.strings.t("flyout.subtitle") : card.strings.t("flyout.noWindow")) : ""
        color: Qt.rgba(card.fg.r, card.fg.g, card.fg.b, 0.65)
        font.pixelSize: Style.font.caption
      }
    }

    Grid {
      id: layoutGrid
      width: parent.width
      columns: Math.min(3, Math.max(1, card.layouts.length))
      columnSpacing: Style.space(12)
      rowSpacing: Style.space(12)

      readonly property real cardW: Math.floor((width - columnSpacing * (columns - 1)) / columns)
      readonly property real cardH: Math.round(cardW * 0.62)

      Repeater {
        model: card.layouts.length

        delegate: Rectangle {
          id: presetCard
          required property int index
          readonly property var preset: card.layouts[index]
          readonly property bool isSelectedLayout: card.selectedLayoutIndex === index

          width: layoutGrid.cardW
          height: layoutGrid.cardH + Style.space(28)
          radius: Math.max(4, card.cornerRadius - 2)
          color: Qt.rgba(card.fg.r, card.fg.g, card.fg.b, isSelectedLayout ? 0.08 : 0.03)
          border.width: isSelectedLayout ? 2 : 1
          border.color: isSelectedLayout
            ? card.selectedBg
            : Qt.rgba(card.borderColor.r, card.borderColor.g, card.borderColor.b, 0.35)

          Column {
            anchors.fill: parent
            anchors.margins: Style.space(8)
            spacing: Style.space(6)

            LayoutPreview {
              width: parent.width
              height: layoutGrid.cardH - Style.space(16)
              layout: presetCard.preset
              highlightedZone: presetCard.isSelectedLayout ? card.selectedZoneIndex : -1
              onZoneHovered: function(zi) {
                card.selectedLayoutIndex = presetCard.index
                card.selectedZoneIndex = zi
              }
              onZoneClicked: function(zi) {
                card.selectedLayoutIndex = presetCard.index
                card.selectedZoneIndex = zi
                card.applySelected()
              }
            }

            Row {
              width: parent.width
              spacing: Style.space(4)

              PlainText {
                text: String(presetCard.index + 1) + "."
                color: Qt.rgba(card.fg.r, card.fg.g, card.fg.b, 0.5)
                font.pixelSize: Style.font.caption
              }

              PlainText {
                width: parent.width - Style.space(18)
                text: card.strings ? card.strings.t(presetCard.preset.nameKey) : ""
                color: presetCard.isSelectedLayout ? card.fg : Qt.rgba(card.fg.r, card.fg.g, card.fg.b, 0.78)
                font.pixelSize: Style.font.caption
                font.bold: presetCard.isSelectedLayout
                elide: Text.ElideRight
              }
            }
          }
        }
      }
    }

    PlainText {
      width: parent.width
      text: card.strings ? card.strings.t("flyout.hint") : ""
      color: Qt.rgba(card.fg.r, card.fg.g, card.fg.b, 0.55)
      font.pixelSize: Style.font.caption
      horizontalAlignment: Text.AlignHCenter
    }
  }
}
