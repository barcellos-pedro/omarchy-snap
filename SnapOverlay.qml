import QtQuick
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Layouts.js" as Layouts

// Fullscreen overlay coordinator powering both:
//   - Snap Flyout (`mode === "flyout"`): FlyoutCard.qml
//   - Snap Assist (`mode === "assist"`): AssistZoneCard.qml
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string omarchyPath: ""
  readonly property string pluginId: (manifest && manifest.id) ? String(manifest.id) : "io.github.barcellos-pedro.snap"

  property bool opened: false
  property string mode: "flyout" // "flyout" | "assist"

  readonly property var snapService: shell ? shell.serviceFor(pluginId) : null
  readonly property var layouts: snapService ? snapService.layoutsForFocusedMonitor() : Layouts.STANDARD_LAYOUTS
  readonly property var assistSession: snapService ? snapService.assistSession : null
  readonly property bool hasActiveWindow: !!(snapService && snapService.activeWindow && snapService.activeWindow.address)

  readonly property color bg: Commons.Color.menu.background
  readonly property color fg: Commons.Color.menu.text
  readonly property color borderColor: Commons.Color.menu.border
  readonly property color scrimColor: Commons.Color.menu.scrim
  readonly property color selectedBg: Commons.Color.menu.selectedBackground
  readonly property int cornerRadius: Style.cornerRadius

  Translations { id: i18nStrings; directory: Qt.resolvedUrl("i18n") }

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
      flyoutCard.resetSelection()
      if (snapService) {
        snapService.clearAssist()
        snapService.refreshSnapshot(null)
      }
    } else {
      assistCard.resetSelection()
      Hyprland.refreshToplevels()
    }

    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
    if (snapService) snapService.clearAssist()
  }

  function dismiss() {
    root.close()
    if (root.shell) root.shell.hide(root.pluginId)
  }

  Connections {
    target: root.snapService
    function onAssistSessionChangedSignal() {
      if (root.snapService && root.snapService.assistSession) {
        root.mode = "assist"
        assistCard.resetSelection()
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

    // Scrim click dismisses (keep assist scrim very light so the snapped window stays clear)
    Rectangle {
      anchors.fill: parent
      color: root.mode === "assist" ? Qt.rgba(root.scrimColor.r, root.scrimColor.g, root.scrimColor.b, 0.12) : root.scrimColor

      MouseArea {
        anchors.fill: parent
        onClicked: root.dismiss()
      }
    }

    // Keyboard navigation handler delegated to the active mode view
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
          flyoutCard.handleKey(event, rk)
        } else {
          assistCard.handleKey(event, rk)
        }
      }

      FlyoutCard {
        id: flyoutCard
        visible: root.mode === "flyout"
        anchors.centerIn: parent
        width: Math.min(Style.space(560), parent.width - Style.space(48))
        layouts: root.layouts
        hasActiveWindow: root.hasActiveWindow
        strings: i18nStrings
        bg: root.bg
        fg: root.fg
        borderColor: root.borderColor
        selectedBg: root.selectedBg
        cornerRadius: root.cornerRadius

        onZoneSelected: function(layoutId, zoneIndex) {
          if (!root.snapService) {
            root.dismiss()
            return
          }
          root.snapService.applyZone(layoutId, zoneIndex, "", true)
        }
      }

      AssistZoneCard {
        id: assistCard
        visible: root.mode === "assist" && !!root.assistSession
        active: root.opened && root.mode === "assist"
        assistSession: root.assistSession
        strings: i18nStrings
        bg: root.bg
        fg: root.fg
        borderColor: root.borderColor
        selectedBg: root.selectedBg
        cornerRadius: root.cornerRadius

        onCandidateSelected: function(address) {
          if (!root.snapService || !root.assistSession) {
            root.dismiss()
            return
          }
          root.snapService.applyZone(root.assistSession.layoutId, root.assistSession.zoneIndex, address, true)
        }
        onDismissRequested: root.dismiss()
      }
    }
  }
}
