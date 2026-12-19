import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Zone-anchored Snap Assist window picker with live ScreencopyView thumbnails,
// icon fallback, and 2D keyboard navigation.
Rectangle {
  id: card

  property var assistSession: null
  property bool active: false
  property var strings: null
  property color bg: "transparent"
  property color fg: "white"
  property color borderColor: "gray"
  property color selectedBg: "blue"
  property int cornerRadius: Style.cornerRadius

  property int selectedCandidateIndex: 0

  signal candidateSelected(string address)
  signal dismissRequested()

  readonly property var assistCandidates: assistSession && Array.isArray(assistSession.candidates) ? assistSession.candidates : []
  readonly property var zRect: assistSession ? assistSession.zoneRect : null

  // Map normalized hex window address -> Wayland Toplevel handle for ScreencopyView
  readonly property var toplevelMap: {
    var map = ({})
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var i = 0; i < list.length; i++) {
      var tl = list[i]
      if (!tl || !tl.address || !tl.wayland) continue
      var key = String(tl.address).replace(/^0x/i, "").toLowerCase()
      if (key) map[key] = tl.wayland
    }
    return map
  }

  function waylandToplevelForAddress(addr) {
    var key = String(addr || "").replace(/^0x/i, "").toLowerCase()
    return key && toplevelMap[key] ? toplevelMap[key] : null
  }

  function iconPathForClass(className) {
    if (!className) return ""
    var entry = DesktopEntries.heuristicLookup(className)
    if (entry && entry.icon) return Quickshell.iconPath(entry.icon, true)
    return ""
  }

  function resetSelection() {
    card.selectedCandidateIndex = 0
  }

  function applyCandidate(index) {
    var list = card.assistCandidates
    if (index < 0 || index >= list.length) {
      card.dismissRequested()
      return
    }
    card.candidateSelected(list[index].address)
  }

  function handleKey(event, rk) {
    var count = card.assistCandidates.length
    if (count === 0) return false
    var gridCols = Math.max(1, assistGrid.columns)

    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
      event.accepted = true
      card.applyCandidate(card.selectedCandidateIndex)
      return true
    }
    if (rk === Qt.Key_Left) {
      event.accepted = true
      card.selectedCandidateIndex = (card.selectedCandidateIndex - 1 + count) % count
      return true
    }
    if (rk === Qt.Key_Right) {
      event.accepted = true
      card.selectedCandidateIndex = (card.selectedCandidateIndex + 1) % count
      return true
    }
    if (event.key === Qt.Key_Up) {
      event.accepted = true
      var upIdx = card.selectedCandidateIndex - gridCols
      card.selectedCandidateIndex = upIdx >= 0 ? upIdx : card.selectedCandidateIndex
      return true
    }
    if (event.key === Qt.Key_Down) {
      event.accepted = true
      var downIdx = card.selectedCandidateIndex + gridCols
      card.selectedCandidateIndex = downIdx < count ? downIdx : card.selectedCandidateIndex
      return true
    }
    return false
  }

  x: zRect ? Math.max(Style.space(8), Math.min(parent.width - width - Style.space(8), zRect.localX)) : Math.round((parent.width - width) / 2)
  y: zRect ? Math.max(Style.space(8), Math.min(parent.height - height - Style.space(8), zRect.localY)) : Math.round((parent.height - height) / 2)
  width: zRect ? Math.max(Style.space(260), Math.min(parent.width - Style.space(16), zRect.localWidth)) : Style.space(520)
  height: zRect ? Math.max(Style.space(220), Math.min(parent.height - Style.space(16), zRect.localHeight)) : Style.space(440)
  radius: card.cornerRadius
  color: Qt.rgba(card.bg.r, card.bg.g, card.bg.b, 0.78)
  border.width: Math.max(1, Style.space(2))
  border.color: Qt.rgba(card.borderColor.r, card.borderColor.g, card.borderColor.b, 0.55)

  // Clicking empty space inside the translucent zone dismisses Snap Assist
  MouseArea {
    anchors.fill: parent
    onClicked: card.dismissRequested()
  }

  Column {
    id: assistCol
    anchors.fill: parent
    anchors.margins: Style.space(16)
    spacing: Style.space(12)

    // Header row
    Row {
      id: assistHeader
      width: parent.width
      spacing: Style.space(8)

      PlainText {
        text: card.strings ? card.strings.t("assist.title") : ""
        color: card.fg
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        text: (card.assistSession && card.strings)
          ? card.strings.t("assist.subtitle")
              .arg(Commons.I18n.formatNumber(card.assistSession.zoneIndex + 1))
              .arg(Commons.I18n.formatNumber(card.assistSession.totalZones))
          : ""
        color: Qt.rgba(card.fg.r, card.fg.g, card.fg.b, 0.68)
        font.pixelSize: Style.font.caption
      }
    }

    // Scrollable live-thumbnail grid
    Flickable {
      id: assistFlick
      width: parent.width
      height: Math.max(Style.space(120), assistCol.height - assistHeader.implicitHeight - assistHintLbl.implicitHeight - Style.space(28))
      contentWidth: width
      contentHeight: assistGrid.implicitHeight
      clip: true

      Grid {
        id: assistGrid
        anchors.horizontalCenter: parent.horizontalCenter
        readonly property int maxCols: assistFlick.width >= Style.space(760)
          ? 3
          : (assistFlick.width >= Style.space(420) ? 2 : 1)
        columns: Math.max(1, Math.min(maxCols, Math.max(1, card.assistCandidates.length)))
        columnSpacing: Style.space(14)
        rowSpacing: Style.space(14)

        readonly property real tileW: Math.min(
          Style.space(340),
          Math.floor((assistFlick.width - columnSpacing * (columns - 1)) / columns)
        )
        readonly property real previewH: Math.round(tileW * 0.62)
        readonly property real footerH: Style.space(32)

        Repeater {
          model: card.assistCandidates.length

          delegate: Rectangle {
            id: candTile
            required property int index
            readonly property var itemData: card.assistCandidates[index]
            readonly property bool isSel: card.selectedCandidateIndex === index
            readonly property string iconSrc: card.iconPathForClass(itemData.className)
            readonly property var waylandHandle: card.waylandToplevelForAddress(itemData.address)

            width: assistGrid.tileW
            height: assistGrid.previewH + assistGrid.footerH
            radius: Math.max(4, card.cornerRadius - 2)
            color: isSel
              ? Qt.rgba(card.selectedBg.r, card.selectedBg.g, card.selectedBg.b, 0.24)
              : Qt.rgba(card.bg.r, card.bg.g, card.bg.b, 0.72)
            border.width: isSel ? Math.max(2, Style.space(2)) : 1
            border.color: isSel
              ? card.selectedBg
              : Qt.rgba(card.borderColor.r, card.borderColor.g, card.borderColor.b, 0.42)
            scale: isSel ? 1.02 : 1.0

            Behavior on scale {
              NumberAnimation {
                duration: Style.duration(120)
                easing.type: Easing.Bezier
                easing.bezierCurve: Style.easeOut
              }
            }

            Column {
              anchors.fill: parent
              anchors.margins: Style.space(6)
              spacing: Style.space(6)

              // Live window preview frame
              Rectangle {
                id: previewFrame
                width: parent.width
                height: Math.max(Style.space(60), assistGrid.previewH - Style.space(12))
                radius: Math.max(3, card.cornerRadius - 4)
                color: Qt.rgba(card.fg.r, card.fg.g, card.fg.b, 0.06)
                clip: true

                ScreencopyView {
                  id: thumbCapture
                  anchors.centerIn: parent
                  captureSource: candTile.waylandHandle
                  live: card.active && !!candTile.waylandHandle
                  paintCursor: false
                  constraintSize: Qt.size(
                    Math.max(1, Math.round(previewFrame.width)),
                    Math.max(1, Math.round(previewFrame.height))
                  )
                  visible: hasContent

                  readonly property real aspect: (sourceSize.width > 0 && sourceSize.height > 0)
                    ? (sourceSize.width / sourceSize.height)
                    : (16 / 10)
                  readonly property real frameAspect: previewFrame.height > 0
                    ? (previewFrame.width / previewFrame.height)
                    : (16 / 10)

                  width: aspect >= frameAspect ? previewFrame.width : Math.round(previewFrame.height * aspect)
                  height: aspect >= frameAspect ? Math.round(previewFrame.width / aspect) : previewFrame.height
                }

                // Graceful icon fallback when no live screencopy frame is available
                Column {
                  anchors.centerIn: parent
                  visible: !thumbCapture.hasContent
                  spacing: Style.space(6)

                  Image {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Style.space(36)
                    height: Style.space(36)
                    source: candTile.iconSrc
                    visible: candTile.iconSrc !== ""
                    sourceSize.width: 72
                    sourceSize.height: 72
                    asynchronous: true
                  }

                  PlainText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: candTile.iconSrc === ""
                    text: "󰖯"
                    color: Qt.rgba(card.fg.r, card.fg.g, card.fg.b, 0.65)
                    font.pixelSize: Style.space(28)
                  }

                  PlainText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(previewFrame.width - Style.space(16), implicitWidth)
                    text: candTile.itemData.className || candTile.itemData.title
                    color: Qt.rgba(card.fg.r, card.fg.g, card.fg.b, 0.62)
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                  }
                }
              }

              // Window title & app icon footer
              Row {
                width: parent.width
                height: assistGrid.footerH - Style.space(6)
                spacing: Style.space(6)

                Image {
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(16)
                  height: Style.space(16)
                  source: candTile.iconSrc
                  visible: candTile.iconSrc !== ""
                  sourceSize.width: 32
                  sourceSize.height: 32
                  asynchronous: true
                }

                PlainText {
                  anchors.verticalCenter: parent.verticalCenter
                  visible: candTile.iconSrc === ""
                  text: "󰖯"
                  color: card.fg
                  font.pixelSize: Style.font.caption
                }

                PlainText {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width - Style.space(24) - (wsBadge.visible ? (wsBadge.implicitWidth + Style.space(8)) : 0)
                  text: candTile.itemData.title
                  color: card.fg
                  font.pixelSize: Style.font.caption
                  font.bold: candTile.isSel
                  elide: Text.ElideRight
                }

                PlainText {
                  id: wsBadge
                  anchors.verticalCenter: parent.verticalCenter
                  visible: !candTile.itemData.sameWorkspace
                  text: card.strings ? card.strings.t("assist.workspaceBadge").arg(Commons.I18n.formatNumber(candTile.itemData.workspaceId)) : ""
                  color: Qt.rgba(card.fg.r, card.fg.g, card.fg.b, 0.62)
                  font.pixelSize: Style.font.caption
                }
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: card.selectedCandidateIndex = candTile.index
              onClicked: card.applyCandidate(candTile.index)
            }
          }
        }
      }
    }

    PlainText {
      visible: card.assistCandidates.length === 0
      width: parent.width
      text: card.strings ? card.strings.t("assist.empty") : ""
      color: Qt.rgba(card.fg.r, card.fg.g, card.fg.b, 0.65)
      font.pixelSize: Style.font.body
      horizontalAlignment: Text.AlignHCenter
    }

    PlainText {
      id: assistHintLbl
      width: parent.width
      text: card.strings ? card.strings.t("assist.hint") : ""
      color: Qt.rgba(card.fg.r, card.fg.g, card.fg.b, 0.6)
      font.pixelSize: Style.font.caption
      horizontalAlignment: Text.AlignHCenter
    }
  }
}
