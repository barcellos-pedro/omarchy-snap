import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "Layouts.js" as Layouts
import "HyprlandBridge.js" as Bridge
import "SnapState.js" as SnapState

Item {
  id: root

  property var shell: null
  property var manifest: null
  property string omarchyPath: ""
  readonly property string pluginId: (manifest && manifest.id) ? String(manifest.id) : "io.github.barcellos-pedro.snap"

  // Live Hyprland state snapshot (refreshed on demand)
  property var monitors: []
  property var clients: []
  property var activeWindow: null
  property var layers: ({})
  property var dockConfig: ({ position: "bottom", visibility: "hidden" })
  property int hyprGapsIn: 10
  property int hyprGapsOut: 10
  property bool hyprTitlebarEnabled: true
  property int hyprTitlebarHeight: 30
  property int activeWorkspaceId: 1
  property string focusedMonitorName: ""

  // User settings (persisted to ~/.local/state/omarchy/io.github.barcellos-pedro.snap.json)
  property var _settings: SnapState.cloneSettings(null)
  readonly property bool snapAssistEnabled: _settings.snapAssistEnabled
  readonly property bool snapBarEnabled: _settings.snapBarEnabled
  readonly property bool snapGroupsEnabled: _settings.snapGroupsEnabled
  readonly property bool dragToSnapEnabled: _settings.dragToSnapEnabled
  readonly property string gapMode: _settings.gapMode
  readonly property int customGapPx: _settings.customGapPx

  // Pure domain state container managed via SnapState.js
  property var _state: SnapState.createState()
  readonly property var snapGroups: SnapState.visibleGroups(_state, snapGroupsEnabled)
  readonly property int groupCount: snapGroups.length

  // Active Snap Assist session (consumed by SnapOverlay.qml)
  property var assistSession: null

  // Active drag-to-edge preview (consumed by DragPreview.qml)
  property var dragPreview: null
  readonly property string _watcherInstanceId: "snap_" + Date.now() + "_" + Math.floor(Math.random() * 100000)

  // Queued callbacks to run after the next Hyprland snapshot completes
  property var _pendingCallbacks: []
  readonly property int _maxPendingCallbacks: 16
  property bool _snapshotTimedOut: false
  property bool _snapshotStreamDone: false
  property bool _settingsStreamDone: false
  property bool _initialWatcherSynced: false

  readonly property var _bridgeHelpers: ({
    normalizeAddress: Bridge.normalizeAddress,
    sanitizeText: Bridge.sanitizeText
  })

  readonly property string settingsPath: {
    var home = Quickshell.env("HOME") || ""
    var stateHome = Quickshell.env("XDG_STATE_HOME") || (home ? (home + "/.local/state") : "/tmp")
    return stateHome + "/omarchy/io.github.barcellos-pedro.snap.json"
  }

  signal snapshotUpdated()
  signal assistSessionChangedSignal()

  // ------------------------------------------------------------ Settings I/O

  function _syncInitialDragWatcher() {
    if (root._initialWatcherSynced) return
    if (root._settingsStreamDone && !loadSettingsProc.running) {
      root._initialWatcherSynced = true
      root.syncDragWatcher()
    }
  }

  Process {
    id: loadSettingsProc
    command: ["cat", root.settingsPath]
    onExited: root._syncInitialDragWatcher()
    stdout: StdioCollector {
      onStreamFinished: {
        var res = SnapState.parseSettings(this.text, root._settings)
        if (!res.ok) {
          console.warn("io.github.barcellos-pedro.snap: failed to parse settings:", res.error)
        } else if (!res.empty) {
          root._settings = res.settings
        }
        root._settingsStreamDone = true
        root._syncInitialDragWatcher()
      }
    }
  }

  function saveSettings() {
    var payload = JSON.stringify(root._settings, null, 2)
    Quickshell.execDetached([
      "sh", "-c",
      "mkdir -p \"$(dirname \"$1\")\" && printf '%s\n' \"$2\" > \"$1\"",
      "--", root.settingsPath, payload
    ])
  }

  function setSetting(key, value) {
    var res = SnapState.applySetting(root._settings, key, value)
    if (!res.changed) return
    root._settings = res.settings
    if (key === "dragToSnapEnabled") {
      root.syncDragWatcher()
    }
    saveSettings()
  }

  // -------------------------------------------------------- Drag-to-Edge IPC

  function syncDragWatcher() {
    if (root.dragToSnapEnabled) {
      execLua(Bridge.buildInstallDragWatcherLua({ instanceId: root._watcherInstanceId }))
    } else {
      root.dragPreview = null
      execLua(Bridge.buildUninstallDragWatcherLua(""))
    }
  }

  function uninstallDragWatcher() {
    root.dragPreview = null
    execLua(Bridge.buildUninstallDragWatcherLua(root._watcherInstanceId))
  }

  function handleDragEvent(payload) {
    var ev = SnapState.parseDragEvent(payload, Bridge.normalizeAddress)
    if (!ev) return

    if (ev.action === "clear") {
      root.dragPreview = null
      return
    }

    if (ev.action === "preview") {
      if (!root.dragToSnapEnabled) return
      var applyPreview = function() {
        var mon = root.monitorByName(ev.monitorName) || root.focusedMonitor()
        if (!mon) return
        var layout = Layouts.resolveLayout(ev.layoutId)
        var client = root.clientByAddress(ev.address)
        var rects = Layouts.computeZoneRects(mon, layout, root.effectiveGaps(client), root.dockInsetsForMonitor(mon))
        if (ev.zoneIndex < 0 || ev.zoneIndex >= rects.length) return
        root.dragPreview = {
          address: ev.address,
          monitorName: String(mon.name || ""),
          layoutId: layout.id,
          zoneIndex: ev.zoneIndex,
          zoneRect: rects[ev.zoneIndex]
        }
      }

      if (root.monitors.length === 0 || !root.monitorByName(ev.monitorName)) {
        root.refreshSnapshot(applyPreview)
      } else {
        applyPreview()
      }
      return
    }

    if (ev.action === "drop") {
      root.dragPreview = null
      if (!root.dragToSnapEnabled) return
      root.applyZone(ev.layoutId, ev.zoneIndex, ev.address, true, ev.monitorName)
      return
    }

    if (ev.action === "detached") {
      root.dragPreview = null
      root._state = SnapState.detachWindow(root._state, ev.address, { clearPreSnap: false }, Bridge.normalizeAddress)
    }
  }

  // ------------------------------------------------------ Hyprland Gaps Sync

  Process {
    id: gapsProc
    command: [
      "sh", "-c",
      "printf '{\"gapsIn\":%s,\"gapsOut\":%s,\"tbEnabled\":%s,\"tbHeight\":%s}' \"$(hyprctl -j getoption general:gaps_in 2>/dev/null || echo '{}')\" \"$(hyprctl -j getoption general:gaps_out 2>/dev/null || echo '{}')\" \"$(hyprctl -j getoption plugin:hyprbars:enabled 2>/dev/null || echo '{}')\" \"$(hyprctl -j getoption plugin:hyprbars:bar_height 2>/dev/null || echo '{}')\""
    ]
    stdout: StdioCollector {
      onStreamFinished: {
        var parsed = SnapState.parseGapsResponse(this.text, {
          hyprGapsIn: root.hyprGapsIn,
          hyprGapsOut: root.hyprGapsOut,
          hyprTitlebarEnabled: root.hyprTitlebarEnabled,
          hyprTitlebarHeight: root.hyprTitlebarHeight
        })
        root.hyprGapsIn = parsed.hyprGapsIn
        root.hyprGapsOut = parsed.hyprGapsOut
        root.hyprTitlebarEnabled = parsed.hyprTitlebarEnabled
        root.hyprTitlebarHeight = parsed.hyprTitlebarHeight
      }
    }
  }

  function clientHasTitlebar(client) {
    return root.hyprTitlebarEnabled && Layouts.clientHasTitlebar(client)
  }

  function dockInsetsForMonitor(monitor) {
    // Matches DockWindow.qml: gap + slotSize (iconSize + iconInset * 2)
    var iconSize = Math.round(36 * Style.fontScale)
    var dockFootprint = Style.spacing.xs + iconSize + Style.spacing.md * 2
    return SnapState.computeDockInsets(monitor, root.layers, root.dockConfig, dockFootprint)
  }

  function effectiveGaps(client) {
    // Omarchy floating windows with hyprbars render a titlebar above window.y
    var tb = clientHasTitlebar(client) ? root.hyprTitlebarHeight : 0
    if (root.gapMode === "custom") {
      return { gapsIn: root.customGapPx, gapsOut: root.customGapPx, titlebarHeight: tb }
    }
    return { gapsIn: root.hyprGapsIn, gapsOut: root.hyprGapsOut, titlebarHeight: tb }
  }

  // ------------------------------------------------- Atomic State Snapshot

  Timer {
    id: snapshotTimeout
    interval: 3000
    repeat: false
    onTriggered: {
      if (snapshotProc.running) {
        console.warn("io.github.barcellos-pedro.snap: snapshot subprocess timed out; aborting")
        root._snapshotTimedOut = true
        root._pendingCallbacks = []
        snapshotProc.running = false
      }
    }
  }

  Process {
    id: snapshotProc
    command: [
      "timeout", "-k", "1", "3",
      "sh", "-c",
      "LC_ALL=C; cfg=\"${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/shell.json\"; sc='{}'; if [ -f \"$cfg\" ]; then if raw=$(timeout -k 1 1 head -c 65537 \"$cfg\" 2>/dev/null); then if [ -n \"$raw\" ] && [ \"${#raw}\" -le 65536 ]; then sc=$raw; fi; fi; fi; printf '{\"monitors\":%s,\"clients\":%s,\"active\":%s,\"layers\":%s,\"shellConfig\":%s}' \"$(timeout -k 1 2 hyprctl -j monitors 2>/dev/null || echo '[]')\" \"$(timeout -k 1 2 hyprctl -j clients 2>/dev/null || echo '[]')\" \"$(timeout -k 1 2 hyprctl -j activewindow 2>/dev/null || echo '{}')\" \"$(timeout -k 1 2 hyprctl -j layers 2>/dev/null || echo '{}')\" \"$sc\""
    ]
    onExited: {
      snapshotTimeout.stop()
      if (root._snapshotStreamDone && !root._snapshotTimedOut && root._pendingCallbacks.length > 0 && !snapshotProc.running) {
        root._snapshotStreamDone = false
        snapshotTimeout.restart()
        snapshotProc.running = true
      }
    }
    stdout: StdioCollector {
      onStreamFinished: {
        snapshotTimeout.stop()
        root._snapshotStreamDone = true
        if (root._snapshotTimedOut) return
        try {
          var data = JSON.parse(String(this.text || "{}"))
          if (Array.isArray(data.monitors)) root.monitors = data.monitors
          if (Array.isArray(data.clients)) root.clients = data.clients
          root.activeWindow = (data.active && data.active.address) ? data.active : null
          if (data.layers && typeof data.layers === "object") root.layers = data.layers
          if (data.shellConfig && data.shellConfig.dock && typeof data.shellConfig.dock === "object") {
            root.dockConfig = data.shellConfig.dock
          }
          var mon = root.focusedMonitor()
          if (mon) {
            root.focusedMonitorName = String(mon.name || "")
            if (mon.activeWorkspace && typeof mon.activeWorkspace.id === "number") {
              root.activeWorkspaceId = mon.activeWorkspace.id
            }
          }
        } catch (e) {
          console.warn("io.github.barcellos-pedro.snap: snapshot parse error:", e)
        }
        root.snapshotUpdated()
        var callbacks = root._pendingCallbacks
        root._pendingCallbacks = []
        for (var i = 0; i < callbacks.length; i++) {
          try {
            callbacks[i]()
          } catch (e) {
            console.warn("io.github.barcellos-pedro.snap: snapshot callback error:", e)
          }
        }
      }
    }
  }

  function refreshSnapshot(callback) {
    if (typeof callback === "function") {
      var next = root._pendingCallbacks.slice()
      if (next.length >= root._maxPendingCallbacks) {
        next.shift()
      }
      next.push(callback)
      root._pendingCallbacks = next
    }
    if (!snapshotProc.running) {
      root._snapshotTimedOut = false
      root._snapshotStreamDone = false
      snapshotTimeout.restart()
      snapshotProc.running = true
    }
  }

  // ------------------------------------------------------- Monitor Helpers

  function monitorByName(name) {
    var target = String(name || "")
    for (var i = 0; i < monitors.length; i++) {
      if (monitors[i] && String(monitors[i].name) === target) return monitors[i]
    }
    return null
  }

  function focusedMonitor() {
    for (var i = 0; i < monitors.length; i++) {
      if (monitors[i] && monitors[i].focused) return monitors[i]
    }
    return monitors.length > 0 ? monitors[0] : null
  }

  function layoutsForFocusedMonitor() {
    return Layouts.layoutsForMonitor(focusedMonitor())
  }

  function clientByAddress(address) {
    var norm = Bridge.normalizeAddress(address)
    if (!norm) return null
    for (var i = 0; i < clients.length; i++) {
      if (clients[i] && Bridge.normalizeAddress(clients[i].address) === norm) {
        return clients[i]
      }
    }
    return null
  }

  // ------------------------------------------------------- Hyprland Eval

  function execLua(lua) {
    if (!lua || !String(lua).trim()) return
    Quickshell.execDetached(["hyprctl", "eval", String(lua)])
  }

  // ------------------------------------------------------- Core Snap Logic

  function applyZone(layoutId, zoneIndex, targetAddress, allowAssist, targetMonitorName) {
    var zi = Number(zoneIndex)
    var wantAssist = allowAssist !== false
    refreshSnapshot(function() {
      var mon = (targetMonitorName ? root.monitorByName(targetMonitorName) : null) || root.focusedMonitor()
      if (!mon) return
      var client = targetAddress ? root.clientByAddress(targetAddress) : root.activeWindow
      if (!client || !client.address) return

      var addr = Bridge.normalizeAddress(client.address)
      if (!addr) return

      var layout = Layouts.resolveLayout(layoutId)
      var dockInsets = root.dockInsetsForMonitor(mon)
      var rects = Layouts.computeZoneRects(mon, layout, root.effectiveGaps(client), dockInsets)
      if (zi < 0 || zi >= rects.length) return
      var rect = rects[zi]
      var wsId = mon.activeWorkspace ? Number(mon.activeWorkspace.id) : root.activeWorkspaceId

      root._state = SnapState.recordPreSnap(root._state, client, root.activeWorkspaceId, Bridge.normalizeAddress)
      var lua = Bridge.buildSnapLua(addr, rect, {
        workspaceId: wsId,
        raise: true,
        focus: true
      })
      root.execLua(lua)

      var snapped = SnapState.snapWindowToZone(root._state, {
        workspaceId: wsId,
        monitorName: String(mon.name || ""),
        layoutId: layout.id,
        zoneIndex: zi,
        client: client
      }, root._bridgeHelpers)
      root._state = snapped.state

      if (wantAssist && root.snapAssistEnabled && snapped.group) {
        var session = SnapState.buildAssistSession(
          snapped.group, layout, rects, root.clients, wsId, root._bridgeHelpers
        )
        if (session) {
          Hyprland.refreshToplevels()
          root.assistSession = session
          root.assistSessionChangedSignal()
          if (root.shell) {
            root.shell.summon(root.pluginId, JSON.stringify({ mode: "assist" }))
          }
          return
        }
      }

      root.clearAssist()
      if (root.shell) root.shell.hide(root.pluginId)
    })
  }

  function snapDirection(direction) {
    refreshSnapshot(function() {
      if (!root.activeWindow || !root.activeWindow.address) return
      var addr = Bridge.normalizeAddress(root.activeWindow.address)
      if (!addr) return
      var currentSlot = root._state.windowSlots[addr] || null
      var decision = Layouts.nextDirectionalTarget(currentSlot, direction)
      if (!decision) return
      if (decision.action === "unsnap") {
        root.unsnapWindow(addr)
      } else if (decision.action === "snap") {
        root.applyZone(decision.layoutId, decision.zoneIndex, addr, true)
      }
    })
  }

  function unsnapWindow(targetAddress) {
    refreshSnapshot(function() {
      var addr = Bridge.normalizeAddress(targetAddress || (root.activeWindow ? root.activeWindow.address : ""))
      if (!addr) return
      var saved = root._state.preSnapState[addr] || null
      var lua = Bridge.buildRestoreLua(addr, saved)
      root.execLua(lua)

      root._state = SnapState.detachWindow(root._state, addr, { clearPreSnap: true }, Bridge.normalizeAddress)
      root.clearAssist()
    })
  }

  function clearAssist() {
    if (assistSession !== null) {
      assistSession = null
      assistSessionChangedSignal()
    }
  }

  function dismissOverlay() {
    root.clearAssist()
    root.dragPreview = null
    if (root.shell && root.shell.isPluginOpen(root.pluginId)) {
      root.shell.hide(root.pluginId)
    }
  }

  // ------------------------------------------------------- Snap Group Actions

  function restoreGroup(groupId) {
    var group = SnapState.groupById(root._state, groupId)
    if (!group) return
    refreshSnapshot(function() {
      var mon = root.monitorByName(group.monitorName) || root.focusedMonitor()
      if (!mon) return
      var layout = Layouts.resolveLayout(group.layoutId)
      var dockInsets = root.dockInsetsForMonitor(mon)
      var entries = []
      for (var i = 0; i < group.slots.length; i++) {
        var s = group.slots[i]
        var liveClient = root.clientByAddress(s.address)
        if (!liveClient) continue
        var rects = Layouts.computeZoneRects(mon, layout, root.effectiveGaps(liveClient), dockInsets)
        if (s.zoneIndex >= 0 && s.zoneIndex < rects.length) {
          entries.push({ address: s.address, rect: rects[s.zoneIndex] })
        }
      }
      if (entries.length > 0) {
        root.execLua(Bridge.buildRaiseGroupLua(group.workspaceId, entries))
      }
    })
  }

  function tileGroup(groupId) {
    var res = SnapState.clearGroupWindows(root._state, groupId)
    if (res.addresses.length === 0) return
    root._state = res.state
    var lines = []
    for (var i = 0; i < res.addresses.length; i++) {
      var lua = Bridge.buildRestoreLua(res.addresses[i], { floating: false })
      if (lua) lines.push(lua)
    }
    if (lines.length > 0) execLua(lines.join("; "))
  }

  function ungroup(groupId) {
    root._state = SnapState.ungroup(root._state, groupId)
  }

  // ------------------------------------------------ Hyprland Socket2 Events

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!event) return
      var name = String(event.name || "")
      var data = String(event.data || "")

      if (name === "closewindow") {
        root._state = SnapState.detachWindow(root._state, data, { clearPreSnap: true }, Bridge.normalizeAddress)
      } else if (name === "movewindowv2") {
        // format: WINDOWADDRESS,WORKSPACEID,WORKSPACENAME
        var parts = data.split(",")
        if (parts.length >= 2) {
          root._state = SnapState.handleWindowMoved(root._state, parts[0], Number(parts[1]), Bridge.normalizeAddress)
        }
      } else if (name === "workspacev2") {
        // format: WORKSPACEID,WORKSPACENAME
        var wsParts = data.split(",")
        var wsNum = Number(wsParts[0])
        if (isFinite(wsNum) && wsNum > 0) root.activeWorkspaceId = wsNum
        root.dismissOverlay()
      } else if (name === "activespecial" || name === "activespecialv2") {
        root.dismissOverlay()
      } else if (name === "focusedmon") {
        var monParts = data.split(",")
        if (monParts.length >= 1) root.focusedMonitorName = monParts[0]
      } else if (name === "configreloaded") {
        gapsProc.running = true
        root.syncDragWatcher()
      } else if (name === "custom") {
        if (data.indexOf("omarchy_snap_drag:") === 0) {
          root.handleDragEvent(data.slice("omarchy_snap_drag:".length))
        }
      }
    }
  }

  // --------------------------------------------------------------- Shell IPC

  ShellIpc {
    target: "io.github.barcellos-pedro.snap"

    function snapDirection(dir: string): void {
      root.snapDirection(dir)
    }

    function unsnap(): void {
      root.unsnapWindow("")
    }

    function applyZone(layoutId: string, zoneIndex: string): void {
      root.applyZone(layoutId, Number(zoneIndex), "", true)
    }

    function restoreGroup(groupId: string): void {
      root.restoreGroup(groupId)
    }

    function ungroup(groupId: string): void {
      root.ungroup(groupId)
    }

    function openFlyout(): void {
      root.clearAssist()
      if (root.shell) root.shell.toggle(root.pluginId, JSON.stringify({ mode: "flyout" }))
    }
  }

  // ---------------------------------------------------------- Top Snap Bar

  Loader {
    id: snapBarLoader
    active: root.snapBarEnabled
    source: Qt.resolvedUrl("SnapBar.qml")
    onLoaded: {
      if (item) item.service = root
    }
  }

  Loader {
    id: dragPreviewLoader
    active: root.dragToSnapEnabled
    source: Qt.resolvedUrl("DragPreview.qml")
    onLoaded: {
      if (item) item.service = root
    }
  }

  Component.onCompleted: {
    loadSettingsProc.running = true
    gapsProc.running = true
    refreshSnapshot(null)
  }

  Component.onDestruction: {
    snapshotTimeout.stop()
    root._pendingCallbacks = []
    uninstallDragWatcher()
  }
}
