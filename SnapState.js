.pragma library

// Pure domain state engine and data parsers for Omarchy Snap.
// Zero Qt/Quickshell dependencies so all state transitions, group invariants,
// Snap Assist planning, and IPC/settings parsers can be unit-tested directly.

var DEFAULT_SETTINGS = {
  snapAssistEnabled: true,
  snapBarEnabled: true,
  snapGroupsEnabled: true,
  dragToSnapEnabled: true,
  gapMode: "hyprland",
  customGapPx: 10
}

function defaultNormalizeAddress(addr) {
  var raw = String(addr || "").trim()
  if (raw.indexOf("0x") !== 0 && /^[0-9a-fA-F]+$/.test(raw)) {
    raw = "0x" + raw
  }
  return /^0x[0-9a-fA-F]+$/.test(raw) ? raw.toLowerCase() : ""
}

function defaultSanitizeText(value, maxLen) {
  var limit = maxLen && maxLen > 0 ? maxLen : 120
  var s = String(value === undefined || value === null ? "" : value)
  s = s.replace(/[\u0000-\u001F\u007F]/g, " ").replace(/[<>]/g, "")
  if (s.length > limit) s = s.slice(0, limit - 1) + "…"
  return s.trim()
}

// --------------------------------------------------------------- Settings

function cloneSettings(settings) {
  var src = settings || DEFAULT_SETTINGS
  return {
    snapAssistEnabled: typeof src.snapAssistEnabled === "boolean" ? src.snapAssistEnabled : DEFAULT_SETTINGS.snapAssistEnabled,
    snapBarEnabled: typeof src.snapBarEnabled === "boolean" ? src.snapBarEnabled : DEFAULT_SETTINGS.snapBarEnabled,
    snapGroupsEnabled: typeof src.snapGroupsEnabled === "boolean" ? src.snapGroupsEnabled : DEFAULT_SETTINGS.snapGroupsEnabled,
    dragToSnapEnabled: typeof src.dragToSnapEnabled === "boolean" ? src.dragToSnapEnabled : DEFAULT_SETTINGS.dragToSnapEnabled,
    gapMode: (src.gapMode === "hyprland" || src.gapMode === "custom") ? src.gapMode : DEFAULT_SETTINGS.gapMode,
    customGapPx: (typeof src.customGapPx === "number" && isFinite(src.customGapPx))
      ? Math.max(0, Math.min(64, Math.round(src.customGapPx)))
      : DEFAULT_SETTINGS.customGapPx
  }
}

function parseSettings(rawText, baseSettings) {
  var next = cloneSettings(baseSettings)
  var raw = String(rawText || "").trim()
  if (!raw) return { ok: true, settings: next, empty: true }
  try {
    var parsed = JSON.parse(raw)
    if (parsed && typeof parsed === "object") {
      if (typeof parsed.snapAssistEnabled === "boolean") next.snapAssistEnabled = parsed.snapAssistEnabled
      if (typeof parsed.snapBarEnabled === "boolean") next.snapBarEnabled = parsed.snapBarEnabled
      if (typeof parsed.snapGroupsEnabled === "boolean") next.snapGroupsEnabled = parsed.snapGroupsEnabled
      if (typeof parsed.dragToSnapEnabled === "boolean") next.dragToSnapEnabled = parsed.dragToSnapEnabled
      if (parsed.gapMode === "hyprland" || parsed.gapMode === "custom") next.gapMode = parsed.gapMode
      if (typeof parsed.customGapPx === "number" && isFinite(parsed.customGapPx)) {
        next.customGapPx = Math.max(0, Math.min(64, Math.round(parsed.customGapPx)))
      }
    }
    return { ok: true, settings: next, empty: false }
  } catch (e) {
    return { ok: false, settings: next, error: e }
  }
}

function applySetting(settings, key, value) {
  var next = cloneSettings(settings)
  if (key === "snapAssistEnabled") next.snapAssistEnabled = !!value
  else if (key === "snapBarEnabled") next.snapBarEnabled = !!value
  else if (key === "snapGroupsEnabled") next.snapGroupsEnabled = !!value
  else if (key === "dragToSnapEnabled") next.dragToSnapEnabled = !!value
  else if (key === "gapMode" && (value === "hyprland" || value === "custom")) next.gapMode = value
  else if (key === "customGapPx") next.customGapPx = Math.max(0, Math.min(64, Math.round(Number(value) || 0)))
  else return { changed: false, settings: next }
  return { changed: true, settings: next }
}

// -------------------------------------------------- Hyprland Parsers & Dock

function parseGapOption(obj, fallback) {
  if (!obj) return fallback
  if (typeof obj.custom === "string" && obj.custom.length > 0) {
    var parts = obj.custom.match(/\d+/g)
    if (parts && parts.length > 0) return Number(parts[0])
  }
  if (typeof obj.int === "number" && isFinite(obj.int) && obj.int >= 0) return obj.int
  return fallback
}

function parseGapsResponse(rawText, current) {
  var base = current || {}
  var out = {
    hyprGapsIn: typeof base.hyprGapsIn === "number" ? base.hyprGapsIn : 10,
    hyprGapsOut: typeof base.hyprGapsOut === "number" ? base.hyprGapsOut : 10,
    hyprTitlebarEnabled: typeof base.hyprTitlebarEnabled === "boolean" ? base.hyprTitlebarEnabled : true,
    hyprTitlebarHeight: typeof base.hyprTitlebarHeight === "number" ? base.hyprTitlebarHeight : 30
  }
  try {
    var data = JSON.parse(String(rawText || "{}"))
    // Hyprland gaps_in is half-gap per window, so total between two tiled windows is gaps_in * 2
    var gIn = parseGapOption(data.gapsIn, 5)
    var gOut = parseGapOption(data.gapsOut, 10)
    out.hyprGapsIn = Math.max(0, gIn * 2)
    out.hyprGapsOut = Math.max(0, gOut)

    var gapsReachable = !!(data.gapsIn && (typeof data.gapsIn.int === "number" || typeof data.gapsIn.custom === "string"))
    if (data.tbEnabled && typeof data.tbEnabled.bool === "boolean") {
      out.hyprTitlebarEnabled = data.tbEnabled.bool
    } else if (gapsReachable) {
      out.hyprTitlebarEnabled = false
    }
    if (data.tbHeight && typeof data.tbHeight.int === "number" && isFinite(data.tbHeight.int) && data.tbHeight.int >= 0) {
      out.hyprTitlebarHeight = data.tbHeight.int
    }
  } catch (e) {
    // Keep defaults/current values on malformed output
  }
  return out
}

function parseDragEvent(payload, normalizeAddressFn) {
  var normFn = typeof normalizeAddressFn === "function" ? normalizeAddressFn : defaultNormalizeAddress
  var raw = String(payload || "")
  if (!raw || raw === "clear") {
    return { action: "clear" }
  }
  var parts = raw.split(":")
  var action = parts[0]

  if ((action === "preview" || action === "drop") && parts.length >= 5) {
    var addr = normFn(parts[1])
    var monName = parts[2]
    var layoutId = parts[3]
    var zoneIndex = Number(parts[4])
    if (!addr || !isFinite(zoneIndex)) return null
    return {
      action: action,
      address: addr,
      monitorName: monName,
      layoutId: layoutId,
      zoneIndex: zoneIndex
    }
  }

  if (action === "detached" && parts.length >= 2) {
    var detAddr = normFn(parts[1])
    if (!detAddr) return null
    return {
      action: "detached",
      address: detAddr
    }
  }

  return null
}

function monitorHasDockLayer(layers, monitorName) {
  var monLayers = layers && layers[String(monitorName || "")]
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

function computeDockInsets(monitor, layers, dockConfig, dockFootprint) {
  var insets = { left: 0, top: 0, right: 0, bottom: 0 }
  if (!monitor) return insets
  var vis = String((dockConfig && dockConfig.visibility) || "first-app").toLowerCase()
  if (vis !== "always") return insets
  if (!monitorHasDockLayer(layers, monitor.name)) return insets

  var footprint = Math.max(0, Math.round(Number(dockFootprint) || 0))
  var pos = String((dockConfig && dockConfig.position) || "bottom").toLowerCase()
  if (pos === "top") insets.top = footprint
  else if (pos === "left") insets.left = footprint
  else if (pos === "right") insets.right = footprint
  else insets.bottom = footprint
  return insets
}

// ------------------------------------------------------ Core State Machine

function createState() {
  return {
    preSnapState: ({}),
    windowSlots: ({}),
    groups: [],
    groupSeq: 1
  }
}

function visibleGroups(state, enabled) {
  if (!enabled || !state || !Array.isArray(state.groups)) return []
  var out = []
  for (var i = 0; i < state.groups.length; i++) {
    var g = state.groups[i]
    if (g && Array.isArray(g.slots) && g.slots.length >= 2) {
      out.push(g)
    }
  }
  return out
}

function groupById(state, groupId) {
  if (!state || !Array.isArray(state.groups)) return null
  var id = String(groupId || "")
  for (var i = 0; i < state.groups.length; i++) {
    if (state.groups[i].id === id) return state.groups[i]
  }
  return null
}

function _removeAddressFromGroupsList(groups, normAddr) {
  var changed = false
  var nextGroups = []
  for (var i = 0; i < groups.length; i++) {
    var g = groups[i]
    var kept = []
    for (var j = 0; j < g.slots.length; j++) {
      if (g.slots[j].address !== normAddr) kept.push(g.slots[j])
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
  return { changed: changed, groups: changed ? nextGroups : groups }
}

function recordPreSnap(state, client, fallbackWorkspaceId, normalizeAddressFn) {
  if (!state || !client) return state
  var normFn = typeof normalizeAddressFn === "function" ? normalizeAddressFn : defaultNormalizeAddress
  var addr = normFn(client.address)
  if (!addr || state.preSnapState[addr]) return state

  var nextPre = Object.assign({}, state.preSnapState)
  nextPre[addr] = {
    floating: !!client.floating,
    at: Array.isArray(client.at) ? [client.at[0], client.at[1]] : [0, 0],
    size: Array.isArray(client.size) ? [client.size[0], client.size[1]] : [800, 600],
    workspaceId: client.workspace ? Number(client.workspace.id) : fallbackWorkspaceId
  }
  return {
    preSnapState: nextPre,
    windowSlots: state.windowSlots,
    groups: state.groups,
    groupSeq: state.groupSeq
  }
}

function snapWindowToZone(state, params, helpers) {
  var h = helpers || {}
  var normFn = typeof h.normalizeAddress === "function" ? h.normalizeAddress : defaultNormalizeAddress
  var sanitizeFn = typeof h.sanitizeText === "function" ? h.sanitizeText : defaultSanitizeText

  if (!state || !params || !params.client) return { state: state, group: null }
  var addr = normFn(params.client.address)
  if (!addr) return { state: state, group: null }

  var wsId = Number(params.workspaceId)
  var monName = String(params.monitorName || "")
  var layoutId = String(params.layoutId || "")
  var zoneIndex = Number(params.zoneIndex)

  // Always remove the window from any previous group first (including when snapping to "full")
  var cleaned = _removeAddressFromGroupsList(state.groups, addr)
  var nextSlots = Object.assign({}, state.windowSlots)

  if (layoutId === "full") {
    nextSlots[addr] = {
      layoutId: "full",
      zoneIndex: 0,
      monitorName: monName,
      workspaceId: wsId,
      groupId: ""
    }
    return {
      state: {
        preSnapState: state.preSnapState,
        windowSlots: nextSlots,
        groups: cleaned.groups,
        groupSeq: state.groupSeq
      },
      group: null
    }
  }

  var slotEntry = {
    zoneIndex: zoneIndex,
    address: addr,
    title: sanitizeFn(params.client.title || params.client.class || "Window", 80),
    className: sanitizeFn(params.client.class || params.client.initialClass || "", 48)
  }

  var nextGroups = cleaned.groups.slice()
  var nextSeq = state.groupSeq
  var targetIdx = -1
  for (var i = 0; i < nextGroups.length; i++) {
    var g = nextGroups[i]
    if (g.workspaceId === wsId && g.monitorName === monName && g.layoutId === layoutId) {
      targetIdx = i
      break
    }
  }

  var targetGroup = null
  if (targetIdx >= 0) {
    var existing = nextGroups[targetIdx]
    var filtered = []
    for (var j = 0; j < existing.slots.length; j++) {
      var s = existing.slots[j]
      if (s.zoneIndex === zoneIndex) {
        // Clear displaced window's stale slot pointer
        if (nextSlots[s.address] && nextSlots[s.address].groupId === existing.id) {
          delete nextSlots[s.address]
        }
      } else {
        filtered.push(s)
      }
    }
    filtered.push(slotEntry)
    filtered.sort(function(a, b) { return a.zoneIndex - b.zoneIndex })
    targetGroup = {
      id: existing.id,
      workspaceId: existing.workspaceId,
      monitorName: existing.monitorName,
      layoutId: existing.layoutId,
      slots: filtered
    }
    nextGroups[targetIdx] = targetGroup
  } else {
    targetGroup = {
      id: "grp-" + (nextSeq++),
      workspaceId: wsId,
      monitorName: monName,
      layoutId: layoutId,
      slots: [slotEntry]
    }
    nextGroups.push(targetGroup)
  }

  nextSlots[addr] = {
    layoutId: layoutId,
    zoneIndex: zoneIndex,
    monitorName: monName,
    workspaceId: wsId,
    groupId: targetGroup.id
  }

  return {
    state: {
      preSnapState: state.preSnapState,
      windowSlots: nextSlots,
      groups: nextGroups,
      groupSeq: nextSeq
    },
    group: targetGroup
  }
}

function detachWindow(state, address, opts, normalizeAddressFn) {
  if (!state) return state
  var normFn = typeof normalizeAddressFn === "function" ? normalizeAddressFn : defaultNormalizeAddress
  var addr = normFn(address)
  if (!addr) return state

  var clearPreSnap = !!(opts && opts.clearPreSnap)
  var cleaned = _removeAddressFromGroupsList(state.groups, addr)
  var hadSlot = !!state.windowSlots[addr]
  var hadPre = clearPreSnap && !!state.preSnapState[addr]

  if (!cleaned.changed && !hadSlot && !hadPre) return state

  var nextSlots = hadSlot ? Object.assign({}, state.windowSlots) : state.windowSlots
  if (hadSlot) delete nextSlots[addr]

  var nextPre = hadPre ? Object.assign({}, state.preSnapState) : state.preSnapState
  if (hadPre) delete nextPre[addr]

  return {
    preSnapState: nextPre,
    windowSlots: nextSlots,
    groups: cleaned.groups,
    groupSeq: state.groupSeq
  }
}

function handleWindowMoved(state, address, targetWorkspaceId, normalizeAddressFn) {
  if (!state) return state
  var normFn = typeof normalizeAddressFn === "function" ? normalizeAddressFn : defaultNormalizeAddress
  var addr = normFn(address)
  var targetWs = Number(targetWorkspaceId)
  var slot = addr ? state.windowSlots[addr] : null
  if (slot && isFinite(targetWs) && slot.workspaceId !== targetWs) {
    return detachWindow(state, addr, { clearPreSnap: false }, normFn)
  }
  return state
}

function ungroup(state, groupId) {
  if (!state) return state
  var id = String(groupId || "")
  var found = false
  var nextGroups = []
  for (var i = 0; i < state.groups.length; i++) {
    if (state.groups[i].id === id) found = true
    else nextGroups.push(state.groups[i])
  }
  if (!found) return state

  // Clear dangling groupId references while preserving layoutId/zoneIndex for directional snap
  var nextSlots = Object.assign({}, state.windowSlots)
  var slotsChanged = false
  for (var addr in nextSlots) {
    var slot = nextSlots[addr]
    if (slot && slot.groupId === id) {
      nextSlots[addr] = {
        layoutId: slot.layoutId,
        zoneIndex: slot.zoneIndex,
        monitorName: slot.monitorName,
        workspaceId: slot.workspaceId,
        groupId: ""
      }
      slotsChanged = true
    }
  }

  return {
    preSnapState: state.preSnapState,
    windowSlots: slotsChanged ? nextSlots : state.windowSlots,
    groups: nextGroups,
    groupSeq: state.groupSeq
  }
}

function clearGroupWindows(state, groupId) {
  var group = groupById(state, groupId)
  if (!group) return { state: state, addresses: [] }

  var addresses = []
  var nextPre = Object.assign({}, state.preSnapState)
  var nextSlots = Object.assign({}, state.windowSlots)
  for (var i = 0; i < group.slots.length; i++) {
    var addr = group.slots[i].address
    addresses.push(addr)
    delete nextPre[addr]
    delete nextSlots[addr]
  }

  var id = group.id
  var nextGroups = []
  for (var j = 0; j < state.groups.length; j++) {
    if (state.groups[j].id !== id) nextGroups.push(state.groups[j])
  }

  return {
    state: {
      preSnapState: nextPre,
      windowSlots: nextSlots,
      groups: nextGroups,
      groupSeq: state.groupSeq
    },
    addresses: addresses
  }
}

// --------------------------------------------------- Snap Assist Planning

function eligibleAssistCandidates(clients, placedAddresses, workspaceId, helpers) {
  var h = helpers || {}
  var normFn = typeof h.normalizeAddress === "function" ? h.normalizeAddress : defaultNormalizeAddress
  var sanitizeFn = typeof h.sanitizeText === "function" ? h.sanitizeText : defaultSanitizeText

  var placed = ({})
  if (Array.isArray(placedAddresses)) {
    for (var i = 0; i < placedAddresses.length; i++) placed[placedAddresses[i]] = true
  }

  var list = Array.isArray(clients) ? clients : []
  var out = []
  for (var j = 0; j < list.length; j++) {
    var c = list[j]
    if (!c || !c.mapped || c.hidden) continue
    var addr = normFn(c.address)
    if (!addr || placed[addr]) continue
    var wsId = c.workspace ? Number(c.workspace.id) : -1
    if (wsId < 1) continue // Skip special workspaces (scratchpad/qconsole)
    out.push({
      address: addr,
      title: sanitizeFn(c.title || c.class || "Window", 80),
      className: sanitizeFn(c.class || c.initialClass || "", 48),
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

function buildAssistSession(group, layout, rects, clients, workspaceId, helpers) {
  if (!group || !layout || !Array.isArray(layout.zones) || layout.zones.length <= 1) return null
  if (!Array.isArray(rects)) return null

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
  if (nextZone < 0 || nextZone >= rects.length) return null

  var candidates = eligibleAssistCandidates(clients, placedAddrs, workspaceId, helpers)
  if (candidates.length === 0) return null

  return {
    layoutId: layout.id,
    monitorName: String(group.monitorName || ""),
    workspaceId: workspaceId,
    zoneIndex: nextZone,
    totalZones: layout.zones.length,
    zoneRect: rects[nextZone],
    candidates: candidates
  }
}
