import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Layouts.js" as Layouts

// Fullscreen overlay powering both:
//   - Snap Flyout (`mode === "flyout"`): Super+Z centered layout & zone picker
//   - Snap Assist (`mode === "assist"`): Window picker anchored in the next
//     unoccupied zone after snapping a window into a multi-zone layout.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string omarchyPath: ""

  property bool opened: false
  property string mode: "flyout" // "flyout" | "assist"
  property int selectedLayoutIndex: 0
  property int selectedZoneIndex: 0
  property int selectedCandidateIndex: 0

  readonly property var snapService: shell ? shell.serviceFor("io.github.barcellos-pedro.snap") : null
  readonly property var layouts: snapService ? snapService.layoutsForFocusedMonitor() : Layouts.STANDARD_LAYOUTS
  readonly property var assistSession: snapService ? snapService.assistSession : null
  readonly property var assistCandidates: assistSession && Array.isArray(assistSession.candidates) ? assistSession.candidates : []
  readonly property bool hasActiveWindow: !!(snapService && snapService.activeWindow && snapService.activeWindow.address)

  readonly property color bg: Commons.Color.menu.background
  readonly property color fg: Commons.Color.menu.text
  readonly property color borderColor: Commons.Color.menu.border
  readonly property color scrimColor: Commons.Color.menu.scrim
  readonly property color selectedBg: Commons.Color.menu.selectedBackground
  readonly property color selectedFg: Commons.Color.menu.selectedText
  readonly property int cornerRadius: Style.cornerRadius

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function open(payloadJson) {
    var nextMode = "flyout"
    if (payloadJson) {
      try {
        var parsed = JSON.parse(String(payloadJson))
        if (parsed && parsed.mode === "assist") nextMode = "assist"
      } catch (e) {}
    }

    root.mode = nextMode
    root.opened = true

    if (nextMode === "flyout") {
      root.selectedLayoutIndex = Math.min(root.selectedLayoutIndex, Math.max(0, root.layouts.length - 1))
      root.selectedZoneIndex = 0
      if (snapService) {
        snapService.clearAssist()
        snapService.refreshSnapshot(null)
      }
    } else {
      root.selectedCandidateIndex = 0
    }

    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
    if (snapService) snapService.clearAssist()
  }

  function dismiss() {
    root.close()
    if (root.shell) root.shell.hide("io.github.barcellos-pedro.snap")
  }

  function applySelectedFlyoutZone() {
    if (!snapService || root.layouts.length === 0) {
      dismiss()
      return
    }
    var idx = Math.max(0, Math.min(root.selectedLayoutIndex, root.layouts.length - 1))
    var layout = root.layouts[idx]
    var zi = Math.max(0, Math.min(root.selectedZoneIndex, layout.zones.length - 1))
    snapService.applyZone(layout.id, zi, "", true)
  }

  function applySelectedAssistCandidate(index) {
    if (!snapService || !assistSession) {
      dismiss()
      return
    }
    var list = root.assistCandidates
    if (index < 0 || index >= list.length) {
      dismiss()
      return
    }
    var candidate = list[index]
    snapService.applyZone(assistSession.layoutId, assistSession.zoneIndex, candidate.address, true)
  }

  function moveFlyoutSelection(dx, dy) {
    if (root.layouts.length === 0) return
    var cols = Math.min(3, root.layouts.length)
    var currentLayout = root.layouts[root.selectedLayoutIndex]
    var zoneCount = currentLayout ? currentLayout.zones.length : 1

    if (dx !== 0) {
      var nextZone = root.selectedZoneIndex + dx
      if (nextZone >= 0 && nextZone < zoneCount) {
        root.selectedZoneIndex = nextZone
      } else {
        var nextLayout = (root.selectedLayoutIndex + (dx > 0 ? 1 : -1) + root.layouts.length) % root.layouts.length
        root.selectedLayoutIndex = nextLayout
        root.selectedZoneIndex = dx > 0 ? 0 : (root.layouts[nextLayout].zones.length - 1)
      }
    } else if (dy !== 0) {
      var rowNext = root.selectedLayoutIndex + dy * cols
      if (rowNext >= 0 && rowNext < root.layouts.length) {
        root.selectedLayoutIndex = rowNext
        root.selectedZoneIndex = Math.min(root.selectedZoneIndex, root.layouts[rowNext].zones.length - 1)
      }
    }
  }

  function iconPathForClass(className) {
    if (!className) return ""
    var entry = DesktopEntries.heuristicLookup(className)
    if (entry && entry.icon) return Quickshell.iconPath(entry.icon, true)
    return ""
  }

  Connections {
    target: root.snapService
    function onAssistSessionChangedSignal() {
      if (root.snapService && root.snapService.assistSession) {
        root.mode = "assist"
        root.selectedCandidateIndex = 0
        root.opened = true
        Qt.callLater(function() { keyCatcher.forceActiveFocus() })
      }
    }
  }

  OverlayWindow {
    id: overlayWin
    shown: root.opened
    shownLayer: WlrLayer.Overlay
    shownKeyboardFocus: WlrKeyboardFocus.Exclusive

    // Scrim click dismisses
    Rectangle {
      anchors.fill: parent
      color: root.mode === "assist" ? Qt.rgba(root.scrimColor.r, root.scrimColor.g, root.scrimColor.b, 0.35) : root.scrimColor

      MouseArea {
        anchors.fill: parent
        onClicked: root.dismiss()
      }
    }

    // Keyboard navigation handler
    FocusScope {
      id: keyCatcher
      anchors.fill: parent
      focus: root.opened

      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
          event.accepted = true
          root.dismiss()
          return
        }

        var rk = Util.readingKey(event)

        if (root.mode === "flyout") {
          if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            event.accepted = true
            root.applySelectedFlyoutZone()
            return
          }
          if (rk === Qt.Key_Left) {
            event.accepted = true
            root.moveFlyoutSelection(-1, 0)
            return
          }
          if (rk === Qt.Key_Right) {
            event.accepted = true
            root.moveFlyoutSelection(1, 0)
            return
          }
          if (event.key === Qt.Key_Up) {
            event.accepted = true
            root.moveFlyoutSelection(0, -1)
            return
          }
          if (event.key === Qt.Key_Down) {
            event.accepted = true
            root.moveFlyoutSelection(0, 1)
            return
          }
          if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
            var numIdx = event.key - Qt.Key_1
            if (numIdx < root.layouts.length) {
              event.accepted = true
              root.selectedLayoutIndex = numIdx
              root.selectedZoneIndex = 0
            }
            return
          }
        } else {
          // Snap Assist keyboard navigation
          var count = root.assistCandidates.length
          if (count === 0) return
          if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            event.accepted = true
            root.applySelectedAssistCandidate(root.selectedCandidateIndex)
            return
          }
          if (event.key === Qt.Key_Up || rk === Qt.Key_Left) {
            event.accepted = true
            root.selectedCandidateIndex = (root.selectedCandidateIndex - 1 + count) % count
            return
          }
          if (event.key === Qt.Key_Down || rk === Qt.Key_Right) {
            event.accepted = true
            root.selectedCandidateIndex = (root.selectedCandidateIndex + 1) % count
            return
          }
        }
      }

      // ======================================================== FLYOUT CARD
      Rectangle {
        id: flyoutCard
        visible: root.mode === "flyout"
        anchors.centerIn: parent
        width: Math.min(Style.space(560), parent.width - Style.space(48))
        height: flyoutCol.implicitHeight + Style.space(32)
        radius: root.cornerRadius
        color: root.bg
        border.width: Math.max(1, Style.space(2))
        border.color: root.borderColor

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
              text: strings.t("flyout.title")
              color: root.fg
              font.pixelSize: Style.font.title
              font.bold: true
            }

            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: root.hasActiveWindow ? strings.t("flyout.subtitle") : strings.t("flyout.noWindow")
              color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.65)
              font.pixelSize: Style.font.caption
            }
          }

          Grid {
            id: layoutGrid
            width: parent.width
            columns: Math.min(3, Math.max(1, root.layouts.length))
            columnSpacing: Style.space(12)
            rowSpacing: Style.space(12)

            readonly property real cardW: Math.floor((width - columnSpacing * (columns - 1)) / columns)
            readonly property real cardH: Math.round(cardW * 0.62)

            Repeater {
              model: root.layouts.length

              delegate: Rectangle {
                id: presetCard
                required property int index
                readonly property var preset: root.layouts[index]
                readonly property bool isSelectedLayout: root.selectedLayoutIndex === index

                width: layoutGrid.cardW
                height: layoutGrid.cardH + Style.space(28)
                radius: Math.max(4, root.cornerRadius - 2)
                color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, isSelectedLayout ? 0.08 : 0.03)
                border.width: isSelectedLayout ? 2 : 1
                border.color: isSelectedLayout
                  ? root.selectedBg
                  : Qt.rgba(root.borderColor.r, root.borderColor.g, root.borderColor.b, 0.35)

                Column {
                  anchors.fill: parent
                  anchors.margins: Style.space(8)
                  spacing: Style.space(6)

                  LayoutPreview {
                    width: parent.width
                    height: layoutGrid.cardH - Style.space(16)
                    layout: presetCard.preset
                    highlightedZone: presetCard.isSelectedLayout ? root.selectedZoneIndex : -1
                    onZoneHovered: function(zi) {
                      root.selectedLayoutIndex = presetCard.index
                      root.selectedZoneIndex = zi
                    }
                    onZoneClicked: function(zi) {
                      root.selectedLayoutIndex = presetCard.index
                      root.selectedZoneIndex = zi
                      root.applySelectedFlyoutZone()
                    }
                  }

                  Row {
                    width: parent.width
                    spacing: Style.space(4)

                    PlainText {
                      text: String(presetCard.index + 1) + "."
                      color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.5)
                      font.pixelSize: Style.font.caption
                    }

                    PlainText {
                      width: parent.width - Style.space(18)
                      text: strings.t(presetCard.preset.nameKey)
                      color: presetCard.isSelectedLayout ? root.fg : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.78)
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
            text: strings.t("flyout.hint")
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.55)
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignHCenter
          }
        }
      }

      // ===================================================== SNAP ASSIST CARD
      Rectangle {
        id: assistCard
        visible: root.mode === "assist" && !!root.assistSession
        readonly property var zRect: root.assistSession ? root.assistSession.zoneRect : null

        x: zRect ? Math.max(Style.space(12), Math.min(parent.width - width - Style.space(12), zRect.localX + Math.round((zRect.localWidth - width) / 2))) : Math.round((parent.width - width) / 2)
        y: zRect ? Math.max(Style.space(12), Math.min(parent.height - height - Style.space(12), zRect.localY + Math.round((zRect.localHeight - height) / 2))) : Math.round((parent.height - height) / 2)
        width: zRect ? Math.max(Style.space(260), Math.min(Style.space(460), zRect.localWidth - Style.space(24))) : Style.space(360)
        height: Math.min(zRect ? Math.max(Style.space(200), zRect.localHeight - Style.space(24)) : Style.space(400), assistCol.implicitHeight + Style.space(28))
        radius: root.cornerRadius
        color: root.bg
        border.width: Math.max(1, Style.space(2))
        border.color: root.selectedBg

        MouseArea { anchors.fill: parent }

        Column {
          id: assistCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.space(14)
          spacing: Style.space(10)

          Column {
            width: parent.width
            spacing: Style.space(2)

            PlainText {
              text: strings.t("assist.title")
              color: root.fg
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }

            PlainText {
              text: root.assistSession
                ? strings.t("assist.subtitle")
                    .arg(Commons.I18n.formatNumber(root.assistSession.zoneIndex + 1))
                    .arg(Commons.I18n.formatNumber(root.assistSession.totalZones))
                : ""
              color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.65)
              font.pixelSize: Style.font.caption
            }
          }

          Flickable {
            width: parent.width
            height: Math.min(Style.space(320), candidateList.implicitHeight)
            contentHeight: candidateList.implicitHeight
            clip: true

            Column {
              id: candidateList
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: root.assistCandidates.length

                delegate: Rectangle {
                  id: candRow
                  required property int index
                  readonly property var itemData: root.assistCandidates[index]
                  readonly property bool isSel: root.selectedCandidateIndex === index
                  readonly property string iconSrc: root.iconPathForClass(itemData.className)

                  width: candidateList.width
                  height: Style.space(42)
                  radius: Math.max(4, root.cornerRadius - 2)
                  color: isSel ? root.selectedBg : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.05)

                  Row {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    spacing: Style.space(10)

                    Image {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(20)
                      height: Style.space(20)
                      source: candRow.iconSrc
                      visible: candRow.iconSrc !== ""
                      sourceSize.width: 40
                      sourceSize.height: 40
                      asynchronous: true
                    }

                    PlainText {
                      anchors.verticalCenter: parent.verticalCenter
                      visible: candRow.iconSrc === ""
                      text: "󰖯"
                      color: candRow.isSel ? root.selectedFg : root.fg
                      font.pixelSize: Style.font.subtitle
                    }

                    Column {
                      anchors.verticalCenter: parent.verticalCenter
                      width: parent.width - Style.space(90)
                      spacing: Style.space(1)

                      PlainText {
                        width: parent.width
                        text: candRow.itemData.title
                        color: candRow.isSel ? root.selectedFg : root.fg
                        font.pixelSize: Style.font.body
                        font.bold: candRow.isSel
                        elide: Text.ElideRight
                      }

                      PlainText {
                        width: parent.width
                        text: candRow.itemData.className
                        color: candRow.isSel
                          ? Qt.rgba(root.selectedFg.r, root.selectedFg.g, root.selectedFg.b, 0.78)
                          : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.58)
                        font.pixelSize: Style.font.caption
                        elide: Text.ElideRight
                      }
                    }

                    PlainText {
                      anchors.verticalCenter: parent.verticalCenter
                      visible: !candRow.itemData.sameWorkspace
                      text: strings.t("assist.workspaceBadge").arg(Commons.I18n.formatNumber(candRow.itemData.workspaceId))
                      color: candRow.isSel ? root.selectedFg : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.55)
                      font.pixelSize: Style.font.caption
                    }
                  }

                  MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: root.selectedCandidateIndex = candRow.index
                    onClicked: root.applySelectedAssistCandidate(candRow.index)
                  }
                }
              }
            }
          }

          PlainText {
            visible: root.assistCandidates.length === 0
            width: parent.width
            text: strings.t("assist.empty")
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.6)
            font.pixelSize: Style.font.body
            horizontalAlignment: Text.AlignHCenter
          }

          PlainText {
            width: parent.width
            text: strings.t("assist.hint")
            color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.55)
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignHCenter
          }
        }
      }
    }
  }
}
