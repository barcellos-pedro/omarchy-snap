import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "Layouts.js" as Layouts
import "HyprlandBridge.js" as Bridge

Item {
  id: root

  property var shell: null
  property var manifest: null
  property string omarchyPath: ""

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
  property bool snapAssistEnabled: true
  property bool snapBarEnabled: true
  property bool snapGroupsEnabled: true
  property bool dragToSnapEnabled: true
  property string gapMode: "hyprland" // "hyprland" | "custom"
  property int customGapPx: 10

  // Internal tracking maps
  property var _preSnapState: ({})   // addr -> { floating, at, size, workspaceId }
  property var _windowSlots: ({})    // addr -> { layoutId, zoneIndex, monitorName, workspaceId, groupId }
  property var _allGroups: []        // all tracked layouts with >= 1 window
  property int _groupSeq: 1

  // Public Snap Groups list (2+ windows in a layout)
  readonly property var snapGroups: {
    if (!snapGroupsEnabled) return []
    var out = []
    for (var i = 0; i < _allGroups.length; i++) {
      var g = _allGroups[i]
      if (g && Array.isArray(g.slots) && g.slots.length >= 2) {
        out.push(g)
      }
    }
    return out
  }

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

  readonly property string settingsPath: {
    var home = Quickshell.env("HOME") || ""
    var stateHome = Quickshell.env("XDG_STATE_HOME") || (home ? (home + "/.local/state") : "/tmp")
    return stateHome + "/omarchy/io.github.barcellos-pedro.snap.json"
  }

  signal snapshotUpdated()
  signal assistSessionChangedSignal()

  // ------------------------------------------------------------ Settings I/O

  Process {
    id: loadSettingsProc
    command: ["cat", root.settingsPath]
    stdout: StdioCollector {
      onStreamFinished: {
        var raw = String(this.text || "").trim()
        if (!raw) return
        try {
          var parsed = JSON.parse(raw)
          if (typeof parsed.snapAssistEnabled === "boolean") root.snapAssistEnabled = parsed.snapAssistEnabled
          if (typeof parsed.snapBarEnabled === "boolean") root.snapBarEnabled = parsed.snapBarEnabled
          if (typeof parsed.snapGroupsEnabled === "boolean") root.snapGroupsEnabled = parsed.snapGroupsEnabled
          if (typeof parsed.dragToSnapEnabled === "boolean") root.dragToSnapEnabled = parsed.dragToSnapEnabled
          if (parsed.gapMode === "hyprland" || parsed.gapMode === "custom") root.gapMode = parsed.gapMode
          if (typeof parsed.customGapPx === "number" && isFinite(parsed.customGapPx)) {
            root.customGapPx = Math.max(0, Math.min(64, Math.round(parsed.customGapPx)))
          }
          root.syncDragWatcher()
        } catch (e) {
          console.warn("io.github.barcellos-pedro.snap: failed to parse settings:", e)
        }
      }
    }
  }

  function saveSettings() {
    var payload = JSON.stringify({
      snapAssistEnabled: root.snapAssistEnabled,
      snapBarEnabled: root.snapBarEnabled,
      snapGroupsEnabled: root.snapGroupsEnabled,
      dragToSnapEnabled: root.dragToSnapEnabled,
      gapMode: root.gapMode,
      customGapPx: root.customGapPx
    }, null, 2)
    Quickshell.execDetached([
      "sh", "-c",
      "mkdir -p \"$(dirname \"$1\")\" && printf '%s\n' \"$2\" > \"$1\"",
      "--", root.settingsPath, payload
    ])
  }

  function setSetting(key, value) {
    if (key === "snapAssistEnabled") snapAssistEnabled = !!value
    else if (key === "snapBarEnabled") snapBarEnabled = !!value
    else if (key === "snapGroupsEnabled") snapGroupsEnabled = !!value
    else if (key === "dragToSnapEnabled") {
      dragToSnapEnabled = !!value
      syncDragWatcher()
    }
    else if (key === "gapMode" && (value === "hyprland" || value === "custom")) gapMode = value
    else if (key === "customGapPx") customGapPx = Math.max(0, Math.min(64, Math.round(Number(value) || 0)))
    else return
    saveSettings()
  }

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
    var raw = String(payload || "")
    if (!raw || raw === "clear") {
      root.dragPreview = null
      return
    }
    var parts = raw.split(":")
    var action = parts[0]

    if (action === "preview" && parts.length >= 5) {
      if (!root.dragToSnapEnabled) return
      var pAddr = Bridge.normalizeAddress(parts[1])
      var pMonName = parts[2]
      var pLayoutId = parts[3]
      var pZone = Number(parts[4])
      if (!pAddr || !isFinite(pZone)) return

      var applyPreview = function() {
        var mon = root.monitorByName(pMonName) || root.focusedMonitor()
        if (!mon) return
        var layout = Layouts.resolveLayout(pLayoutId)
        var client = root.clientByAddress(pAddr)
        var rects = Layouts.computeZoneRects(mon, layout, root.effectiveGaps(client), root.dockInsetsForMonitor(mon))
        if (pZone < 0 || pZone >= rects.length) return
        root.dragPreview = {
          address: pAddr,
          monitorName: String(mon.name || ""),
          layoutId: layout.id,
          zoneIndex: pZone,
          zoneRect: rects[pZone]
        }
      }

      if (root.monitors.length === 0 || !root.monitorByName(pMonName)) {
        root.refreshSnapshot(applyPreview)
      } else {
        applyPreview()
      }
    } else if (action === "drop" && parts.length >= 5) {
      root.dragPreview = null
      if (!root.dragToSnapEnabled) return
      var dAddr = Bridge.normalizeAddress(parts[1])
      var dMonName = parts[2]
      var dLayoutId = parts[3]
      var dZone = Number(parts[4])
      if (!dAddr || !isFinite(dZone)) return
      root.applyZone(dLayoutId, dZone, dAddr, true, dMonName)
    } else if (action === "detached" && parts.length >= 2) {
      root.dragPreview = null
      var detAddr = Bridge.normalizeAddress(parts[1])
      if (detAddr && root._windowSlots[detAddr]) {
        root.removeAddressFromGroups(detAddr)
        var nextSlots = Object.assign({}, root._windowSlots)
        delete nextSlots[detAddr]
        root._windowSlots = nextSlots
      }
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
        try {
          var data = JSON.parse(String(this.text || "{}"))
          var parseGap = function(obj, fallback) {
            if (!obj) return fallback
            if (typeof obj.custom === "string" && obj.custom.length > 0) {
              var parts = obj.custom.match(/\d+/g)
              if (parts && parts.length > 0) return Number(parts[0])
            }
            if (typeof obj.int === "number" && isFinite(obj.int) && obj.int >= 0) return obj.int
            return fallback
          }
          // Hyprland gaps_in is half-gap per window, so total between two tiled windows is gaps_in * 2
          var gIn = parseGap(data.gapsIn, 5)
          var gOut = parseGap(data.gapsOut, 10)
          root.hyprGapsIn = Math.max(0, gIn * 2)
          root.hyprGapsOut = Math.max(0, gOut)

          var gapsReachable = !!(data.gapsIn && (typeof data.gapsIn.int === "number" || typeof data.gapsIn.custom === "string"))
          if (data.tbEnabled && typeof data.tbEnabled.bool === "boolean") {
            root.hyprTitlebarEnabled = data.tbEnabled.bool
          } else if (gapsReachable) {
            root.hyprTitlebarEnabled = false
          }
          if (data.tbHeight && typeof data.tbHeight.int === "number" && isFinite(data.tbHeight.int) && data.tbHeight.int >= 0) {
            root.hyprTitlebarHeight = data.tbHeight.int
          }
        } catch (e) {
          // Keep defaults
        }
      }
    }
  }

  function clientHasTitlebar(client) {
    return root.hyprTitlebarEnabled && Layouts.clientHasTitlebar(client)
  }

  function monitorHasDockLayer(monitorName) {
    var monLayers = root.layers && root.layers[String(monitorName || "")]
    if (!monLayers || !monLayers.levels) return false
    for (var lvl in monLayers.levels) {
      var list = monLayers.levels[lvl]
      if (!Array.isArray(list)) continue
      for (var i = 0; i < list.length; i++) {
        if (list[i] && String(list[i].namespace || "") === "omarchy-dock") return true
      }
    }
    return false
  }

  function dockInsetsForMonitor(monitor) {
    var insets = { left: 0, top: 0, right: 0, bottom: 0 }
    if (!monitor) return insets
    var vis = String((root.dockConfig && root.dockConfig.visibility) || "first-app").toLowerCase()
    if (vis !== "always") return insets
    if (!monitorHasDockLayer(monitor.name)) return insets

    // Matches DockWindow.qml: gap + slotSize (iconSize + iconInset * 2)
    var iconSize = Math.round(36 * Style.fontScale)
    var dockFootprint = Style.spacing.xs + iconSize + Style.spacing.md * 2
    var pos = String((root.dockConfig && root.dockConfig.position) || "bottom").toLowerCase()
    if (pos === "top") insets.top = dockFootprint
    else if (pos === "left") insets.left = dockFootprint
    else if (pos === "right") insets.right = dockFootprint
    else insets.bottom = dockFootprint
    return insets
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

  function recordPreSnapIfNeeded(client) {
    if (!client) return
    var addr = Bridge.normalizeAddress(client.address)
    if (!addr || _preSnapState[addr]) return
    var next = Object.assign({}, _preSnapState)
    next[addr] = {
      floating: !!client.floating,
      at: Array.isArray(client.at) ? [client.at[0], client.at[1]] : [0, 0],
      size: Array.isArray(client.size) ? [client.size[0], client.size[1]] : [800, 600],
      workspaceId: client.workspace ? Number(client.workspace.id) : root.activeWorkspaceId
    }
    _preSnapState = next
  }

  function removeAddressFromGroups(addr) {
    var norm = Bridge.normalizeAddress(addr)
    if (!norm) return
    var changed = false
    var nextGroups = []
    for (var i = 0; i < _allGroups.length; i++) {
      var g = _allGroups[i]
      var kept = []
      for (var j = 0; j < g.slots.length; j++) {
        if (g.slots[j].address !== norm) kept.push(g.slots[j])
        else changed = true
      }
      if (kept.length > 0) {
        nextGroups.push({
          id: g.id,
          workspaceId: g.workspaceId,
          monitorName: g.monitorName,
          layoutId: g.layoutId,
          slots: kept
        })
      } else {
        changed = true
      }
    }
    if (changed) _allGroups = nextGroups
  }

  function upsertGroupSlot(workspaceId, monitorName, layoutId, zoneIndex, client) {
    var addr = Bridge.normalizeAddress(client.address)
    if (!addr) return null

    removeAddressFromGroups(addr)

    var slotEntry = {
      zoneIndex: zoneIndex,
      address: addr,
      title: Bridge.sanitizeText(client.title || client.class || "Window", 80),
      className: Bridge.sanitizeText(client.class || client.initialClass || "", 48)
    }

    var nextGroups = _allGroups.slice()
    var targetGroup = null
    for (var i = 0; i < nextGroups.length; i++) {
      var g = nextGroups[i]
      if (g.workspaceId === workspaceId && g.monitorName === monitorName && g.layoutId === layoutId) {
        targetGroup = g
        break
      }
    }

    if (targetGroup) {
      var filtered = targetGroup.slots.filter(function(s) { return s.zoneIndex !== zoneIndex })
      filtered.push(slotEntry)
      filtered.sort(function(a, b) { return a.zoneIndex - b.zoneIndex })
      targetGroup = {
        id: targetGroup.id,
        workspaceId: targetGroup.workspaceId,
        monitorName: targetGroup.monitorName,
        layoutId: targetGroup.layoutId,
        slots: filtered
      }
      for (var k = 0; k < nextGroups.length; k++) {
        if (nextGroups[k].id === targetGroup.id) nextGroups[k] = targetGroup
      }
    } else {
      targetGroup = {
        id: "grp-" + (_groupSeq++),
        workspaceId: workspaceId,
        monitorName: monitorName,
        layoutId: layoutId,
        slots: [slotEntry]
      }
      nextGroups.push(targetGroup)
    }

    _allGroups = nextGroups

    var nextSlots = Object.assign({}, _windowSlots)
    nextSlots[addr] = {
      layoutId: layoutId,
      zoneIndex: zoneIndex,
      monitorName: monitorName,
      workspaceId: workspaceId,
      groupId: targetGroup.id
    }
    _windowSlots = nextSlots
    return targetGroup
  }

  function eligibleAssistCandidates(placedAddresses, workspaceId) {
    var placed = ({})
    for (var i = 0; i < placedAddresses.length; i++) placed[placedAddresses[i]] = true

    var out = []
    for (var j = 0; j < clients.length; j++) {
      var c = clients[j]
      if (!c || !c.mapped || c.hidden) continue
      var addr = Bridge.normalizeAddress(c.address)
      if (!addr || placed[addr]) continue
      var wsId = c.workspace ? Number(c.workspace.id) : -1
      if (wsId < 1) continue // Skip special workspaces (scratchpad/qconsole)
      out.push({
        address: addr,
        title: Bridge.sanitizeText(c.title || c.class || "Window", 80),
        className: Bridge.sanitizeText(c.class || c.initialClass || "", 48),
        workspaceId: wsId,
        sameWorkspace: wsId === workspaceId,
        focusHistoryID: typeof c.focusHistoryID === "number" ? c.focusHistoryID : 999
      })
    }

    // Prefer windows on the same workspace, ordered by most recently focused.
    out.sort(function(a, b) {
      if (a.sameWorkspace !== b.sameWorkspace) return a.sameWorkspace ? -1 : 1
      return a.focusHistoryID - b.focusHistoryID
    })
    return out
  }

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

      root.recordPreSnapIfNeeded(client)
      var lua = Bridge.buildSnapLua(addr, rect, {
        workspaceId: wsId,
        raise: true,
        focus: true
      })
      root.execLua(lua)

      if (layout.id === "full") {
        var nextSlots = Object.assign({}, root._windowSlots)
        nextSlots[addr] = {
          layoutId: "full",
          zoneIndex: 0,
          monitorName: String(mon.name || ""),
          workspaceId: wsId,
          groupId: ""
        }
        root._windowSlots = nextSlots
        root.clearAssist()
        if (root.shell) root.shell.hide("io.github.barcellos-pedro.snap")
        return
      }

      var group = root.upsertGroupSlot(wsId, String(mon.name || ""), layout.id, zi, client)

      // Check whether Snap Assist should open in the next unoccupied zone
      if (wantAssist && root.snapAssistEnabled && group && layout.zones.length > 1) {
        var occupied = ({})
        var placedAddrs = []
        for (var i = 0; i < group.slots.length; i++) {
          occupied[group.slots[i].zoneIndex] = true
          placedAddrs.push(group.slots[i].address)
        }
        var nextZone = -1
        for (var z = 0; z < layout.zones.length; z++) {
          if (!occupied[z]) { nextZone = z; break }
        }
        if (nextZone >= 0) {
          var candidates = root.eligibleAssistCandidates(placedAddrs, wsId)
          if (candidates.length > 0) {
            Hyprland.refreshToplevels()
            root.assistSession = {
              layoutId: layout.id,
              monitorName: String(mon.name || ""),
              workspaceId: wsId,
              zoneIndex: nextZone,
              totalZones: layout.zones.length,
              zoneRect: rects[nextZone],
              candidates: candidates
            }
            root.assistSessionChangedSignal()
            if (root.shell) {
              root.shell.summon("io.github.barcellos-pedro.snap", JSON.stringify({ mode: "assist" }))
            }
            return
          }
        }
      }

      root.clearAssist()
      if (root.shell) root.shell.hide("io.github.barcellos-pedro.snap")
    })
  }

  function snapDirection(direction) {
    refreshSnapshot(function() {
      if (!root.activeWindow || !root.activeWindow.address) return
      var addr = Bridge.normalizeAddress(root.activeWindow.address)
      if (!addr) return
      var currentSlot = root._windowSlots[addr] || null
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
      var saved = root._preSnapState[addr] || null
      var lua = Bridge.buildRestoreLua(addr, saved)
      root.execLua(lua)

      var nextPre = Object.assign({}, root._preSnapState)
      delete nextPre[addr]
      root._preSnapState = nextPre

      var nextSlots = Object.assign({}, root._windowSlots)
      delete nextSlots[addr]
      root._windowSlots = nextSlots

      root.removeAddressFromGroups(addr)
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
    if (root.shell && root.shell.isPluginOpen("io.github.barcellos-pedro.snap")) {
      root.shell.hide("io.github.barcellos-pedro.snap")
    }
  }

  // ------------------------------------------------------- Snap Group Actions

  function groupById(groupId) {
    var id = String(groupId || "")
    for (var i = 0; i < _allGroups.length; i++) {
      if (_allGroups[i].id === id) return _allGroups[i]
    }
    return null
  }

  function restoreGroup(groupId) {
    var group = groupById(groupId)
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
    var group = groupById(groupId)
    if (!group) return
    var lines = []
    var nextPre = Object.assign({}, _preSnapState)
    var nextSlots = Object.assign({}, _windowSlots)
    for (var i = 0; i < group.slots.length; i++) {
      var addr = group.slots[i].address
      var lua = Bridge.buildRestoreLua(addr, { floating: false })
      if (lua) lines.push(lua)
      delete nextPre[addr]
      delete nextSlots[addr]
    }
    _preSnapState = nextPre
    _windowSlots = nextSlots
    ungroup(groupId)
    if (lines.length > 0) execLua(lines.join("; "))
  }

  function ungroup(groupId) {
    var id = String(groupId || "")
    var next = []
    for (var i = 0; i < _allGroups.length; i++) {
      if (_allGroups[i].id !== id) next.push(_allGroups[i])
    }
    _allGroups = next
  }

  // ------------------------------------------------ Hyprland Socket2 Events

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!event) return
      var name = String(event.name || "")
      var data = String(event.data || "")

      if (name === "closewindow") {
        var addr = Bridge.normalizeAddress(data)
        if (!addr) return
        root.removeAddressFromGroups(addr)
        if (root._preSnapState[addr]) {
          var nextPre = Object.assign({}, root._preSnapState)
          delete nextPre[addr]
          root._preSnapState = nextPre
        }
        if (root._windowSlots[addr]) {
          var nextSlots = Object.assign({}, root._windowSlots)
          delete nextSlots[addr]
          root._windowSlots = nextSlots
        }
      } else if (name === "movewindowv2") {
        // format: WINDOWADDRESS,WORKSPACEID,WORKSPACENAME
        var parts = data.split(",")
        if (parts.length >= 2) {
          var movedAddr = Bridge.normalizeAddress(parts[0])
          var targetWs = Number(parts[1])
          var slot = movedAddr ? root._windowSlots[movedAddr] : null
          if (slot && isFinite(targetWs) && slot.workspaceId !== targetWs) {
            root.removeAddressFromGroups(movedAddr)
            var updatedSlots = Object.assign({}, root._windowSlots)
            delete updatedSlots[movedAddr]
            root._windowSlots = updatedSlots
          }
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
      if (root.shell) root.shell.toggle("io.github.barcellos-pedro.snap", JSON.stringify({ mode: "flyout" }))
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
    syncDragWatcher()
  }

  Component.onDestruction: {
    snapshotTimeout.stop()
    root._pendingCallbacks = []
    uninstallDragWatcher()
  }
}
