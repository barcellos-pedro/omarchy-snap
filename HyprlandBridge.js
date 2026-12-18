.pragma library

// Safe Lua dispatcher builder for Omarchy's Hyprland (`hyprctl eval`).
// Every address and workspace identifier is strictly validated before
// interpolation so untrusted values can never inject arbitrary Lua.

var ADDRESS_RE = /^0x[0-9a-fA-F]+$/

function normalizeAddress(addr) {
  var raw = String(addr || "").trim()
  if (raw.indexOf("0x") !== 0 && /^[0-9a-fA-F]+$/.test(raw)) {
    raw = "0x" + raw
  }
  return ADDRESS_RE.test(raw) ? raw.toLowerCase() : ""
}

function sanitizeText(value, maxLen) {
  var limit = maxLen && maxLen > 0 ? maxLen : 120
  var s = String(value === undefined || value === null ? "" : value)
  s = s.replace(/[\u0000-\u001F\u007F]/g, " ").replace(/[<>]/g, "")
  if (s.length > limit) s = s.slice(0, limit - 1) + "…"
  return s.trim()
}

function windowTargetExpr(address) {
  var norm = normalizeAddress(address)
  if (!norm) return ""
  return "window = \"address:" + norm + "\""
}

function intVal(v) {
  var n = Math.round(Number(v))
  return isFinite(n) ? n : 0
}

// Build an atomic Lua snippet that un-maximizes, floats, resizes, moves, and
// optionally moves to a workspace + focuses/raises a window.
function buildSnapLua(address, rect, options) {
  var target = windowTargetExpr(address)
  if (!target || !rect) return ""
  var opts = options || {}
  var lines = []

  if (opts.workspaceId !== undefined && opts.workspaceId !== null) {
    var wsId = intVal(opts.workspaceId)
    if (wsId > 0) {
      lines.push("hl.dispatch(hl.dsp.window.move({ workspace = \"" + wsId + "\", silent = true, " + target + " }))")
    }
  }

  // Clear maximized/fullscreen state before floating so resize/move take effect.
  lines.push("hl.dispatch(hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"unset\", " + target + " }))")
  lines.push("hl.dispatch(hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"unset\", " + target + " }))")
  lines.push("hl.dispatch(hl.dsp.window.float({ action = \"on\", " + target + " }))")
  lines.push("hl.dispatch(hl.dsp.window.resize({ x = " + intVal(rect.width) + ", y = " + intVal(rect.height) + ", relative = false, " + target + " }))")
  lines.push("hl.dispatch(hl.dsp.window.move({ x = " + intVal(rect.x) + ", y = " + intVal(rect.y) + ", relative = false, " + target + " }))")

  if (opts.raise !== false) {
    lines.push("hl.dispatch(hl.dsp.window.alter_zorder({ mode = \"top\", " + target + " }))")
  }
  if (opts.focus !== false) {
    lines.push("hl.dispatch(hl.dsp.focus({ " + target + " }))")
  }

  return lines.join("; ")
}

// Build an atomic Lua snippet to restore a window to its pre-snap state
// (either back to tiled mode or to its original floating bounds).
function buildRestoreLua(address, savedState) {
  var target = windowTargetExpr(address)
  if (!target) return ""
  var lines = []

  lines.push("hl.dispatch(hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"unset\", " + target + " }))")

  if (savedState && savedState.floating && savedState.size && savedState.at) {
    lines.push("hl.dispatch(hl.dsp.window.float({ action = \"on\", " + target + " }))")
    lines.push("hl.dispatch(hl.dsp.window.resize({ x = " + intVal(savedState.size[0]) + ", y = " + intVal(savedState.size[1]) + ", relative = false, " + target + " }))")
    lines.push("hl.dispatch(hl.dsp.window.move({ x = " + intVal(savedState.at[0]) + ", y = " + intVal(savedState.at[1]) + ", relative = false, " + target + " }))")
  } else {
    lines.push("hl.dispatch(hl.dsp.window.float({ action = \"off\", " + target + " }))")
  }

  lines.push("hl.dispatch(hl.dsp.focus({ " + target + " }))")
  return lines.join("; ")
}

// Build an atomic Lua snippet that switches to the group's workspace, re-applies
// every member's zone geometry, and raises all member windows together.
function buildRaiseGroupLua(workspaceId, entries) {
  if (!Array.isArray(entries) || entries.length === 0) return ""
  var lines = []
  var wsId = intVal(workspaceId)
  if (wsId > 0) {
    lines.push("hl.dispatch(hl.dsp.focus({ workspace = \"" + wsId + "\" }))")
  }

  for (var i = 0; i < entries.length; i++) {
    var item = entries[i]
    var snippet = buildSnapLua(item.address, item.rect, {
      workspaceId: wsId > 0 ? wsId : null,
      raise: true,
      focus: i === entries.length - 1
    })
    if (snippet) lines.push(snippet)
  }

  return lines.join("; ")
}

// Install a lightweight, self-cleaning drag-to-edge watcher inside Hyprland's
// Lua runtime. Uses non-consuming mouse:272 press/release binds and a 33ms
// timer active ONLY while the left mouse button is held down (zero idle CPU).
// Emits Socket2 `custom>>omarchy_snap_drag:...` events consumed by Service.qml.
function buildInstallDragWatcherLua(options) {
  var opts = options || {}
  var edge = Math.max(4, Math.min(64, intVal(opts.edgeThreshold !== undefined ? opts.edgeThreshold : 18)))
  var corner = Math.max(32, Math.min(320, intVal(opts.cornerSize !== undefined ? opts.cornerSize : 120)))
  var pollMs = Math.max(16, Math.min(100, intVal(opts.pollMs !== undefined ? opts.pollMs : 33)))
  var rawId = String(opts.instanceId || "").replace(/[^a-zA-Z0-9_-]/g, "")

  var lines = [
    "do",
    "  local prev = _G.__omarchy_snap_drag",
    "  if prev then",
    "    if prev.timer then pcall(function() prev.timer:set_enabled(false) end) end",
    "    if prev.pressBind then pcall(function() prev.pressBind:unbind() end) end",
    "    if prev.releaseBind then pcall(function() prev.releaseBind:unbind() end) end",
    "    _G.__omarchy_snap_drag = nil",
    "  end",
    "  local EDGE = " + edge,
    "  local CORNER = " + corner,
    "  local st = { instanceId = '" + rawId + "', active = false, dragging = false, addr = nil, sx = 0, sy = 0, sw = 0, sh = 0, lastKey = '', monName = '', layoutId = '', zoneIndex = -1 }",
    "  local function emit(msg)",
    "    hl.dispatch(hl.dsp.event('omarchy_snap_drag:' .. msg))",
    "  end",
    "  local function clearPreview()",
    "    if st.lastKey ~= '' then",
    "      st.lastKey = ''",
    "      st.monName = ''",
    "      st.layoutId = ''",
    "      st.zoneIndex = -1",
    "      emit('clear')",
    "    end",
    "  end",
    "  local function classify(cx, cy, mon)",
    "    if not mon then return nil, -1 end",
    "    local scale = tonumber(mon.scale) or 1",
    "    if scale <= 0 then scale = 1 end",
    "    local w = math.floor((tonumber(mon.width) or 0) / scale)",
    "    local h = math.floor((tonumber(mon.height) or 0) / scale)",
    "    if w <= 0 or h <= 0 then return nil, -1 end",
    "    local tr = tonumber(mon.transform) or 0",
    "    if tr % 2 == 1 then w, h = h, w end",
    "    local lx = cx - (tonumber(mon.x) or 0)",
    "    local ly = cy - (tonumber(mon.y) or 0)",
    "    if lx < -2 or ly < -2 or lx > w + 2 or ly > h + 2 then return nil, -1 end",
    "    local csz = math.min(CORNER, math.floor(math.min(w, h) / 3))",
    "    local nL = lx <= EDGE",
    "    local nR = lx >= (w - EDGE)",
    "    local nT = ly <= EDGE",
    "    local nB = ly >= (h - EDGE)",
    "    if (nL and ly <= csz) or (nT and lx <= csz) then return 'grid-2x2', 0 end",
    "    if (nR and ly <= csz) or (nT and lx >= (w - csz)) then return 'grid-2x2', 1 end",
    "    if (nL and ly >= (h - csz)) or (nB and lx <= csz) then return 'grid-2x2', 2 end",
    "    if (nR and ly >= (h - csz)) or (nB and lx >= (w - csz)) then return 'grid-2x2', 3 end",
    "    if nL then return 'split-50-50', 0 end",
    "    if nR then return 'split-50-50', 1 end",
    "    if nT then return 'full', 0 end",
    "    return nil, -1",
    "  end",
    "  local timer = hl.timer(function()",
    "    if not st.active then return end",
    "    local w = hl.get_active_window()",
    "    if not w or not w.at or not w.size or w.address ~= st.addr then",
    "      st.active = false",
    "      st.dragging = false",
    "      clearPreview()",
    "      if st.timer then st.timer:set_enabled(false) end",
    "      return",
    "    end",
    "    local ax, ay = w.at.x, w.at.y",
    "    local sw, sh = w.size.x, w.size.y",
    "    if math.abs(sw - st.sw) > 2 or math.abs(sh - st.sh) > 2 then",
    "      st.active = false",
    "      st.dragging = false",
    "      clearPreview()",
    "      if st.timer then st.timer:set_enabled(false) end",
    "      return",
    "    end",
    "    if not st.dragging then",
    "      if math.abs(ax - st.sx) >= 6 or math.abs(ay - st.sy) >= 6 then",
    "        st.dragging = true",
    "      else",
    "        return",
    "      end",
    "    end",
    "    local cur = hl.get_cursor_pos()",
    "    local mon = hl.get_monitor_at_cursor()",
    "    if not cur or not mon then clearPreview(); return end",
    "    local lid, zi = classify(cur.x, cur.y, mon)",
    "    if lid then",
    "      local mname = tostring(mon.name or '')",
    "      local key = st.addr .. ':' .. mname .. ':' .. lid .. ':' .. tostring(zi)",
    "      if key ~= st.lastKey then",
    "        st.lastKey = key",
    "        st.monName = mname",
    "        st.layoutId = lid",
    "        st.zoneIndex = zi",
    "        emit('preview:' .. key)",
    "      end",
    "    else",
    "      clearPreview()",
    "    end",
    "  end, { timeout = " + pollMs + ", type = 'repeat' })",
    "  timer:set_enabled(false)",
    "  st.timer = timer",
    "  local pressBind = hl.bind('mouse:272', function()",
    "    local w = hl.get_active_window()",
    "    if not w or not w.address or not w.at or not w.size or (w.fullscreen and w.fullscreen ~= 0) then",
    "      st.active = false",
    "      return",
    "    end",
    "    st.active = true",
    "    st.dragging = false",
    "    st.addr = w.address",
    "    st.sx = w.at.x",
    "    st.sy = w.at.y",
    "    st.sw = w.size.x",
    "    st.sh = w.size.y",
    "    st.lastKey = ''",
    "    st.monName = ''",
    "    st.layoutId = ''",
    "    st.zoneIndex = -1",
    "    timer:set_enabled(true)",
    "  end, { non_consuming = true, transparent = true, ignore_mods = true })",
    "  local releaseBind = hl.bind('mouse:272', function()",
    "    if not st.active then return end",
    "    st.active = false",
    "    timer:set_enabled(false)",
    "    if st.dragging and st.lastKey ~= '' then",
    "      local payload = st.lastKey",
    "      st.dragging = false",
    "      st.lastKey = ''",
    "      emit('drop:' .. payload)",
    "    elseif st.dragging and st.addr then",
    "      local addr = st.addr",
    "      st.dragging = false",
    "      clearPreview()",
    "      emit('detached:' .. addr)",
    "    else",
    "      st.dragging = false",
    "      clearPreview()",
    "    end",
    "  end, { release = true, non_consuming = true, transparent = true, ignore_mods = true })",
    "  st.pressBind = pressBind",
    "  st.releaseBind = releaseBind",
    "  _G.__omarchy_snap_drag = st",
    "end"
  ]
  return lines.join("\n")
}

function buildUninstallDragWatcherLua(instanceId) {
  var rawId = String(instanceId || "").replace(/[^a-zA-Z0-9_-]/g, "")
  var guard = rawId ? (" and prev.instanceId == '" + rawId + "'") : ""
  var lines = [
    "do",
    "  local prev = _G.__omarchy_snap_drag",
    "  if prev" + guard + " then",
    "    if prev.timer then pcall(function() prev.timer:set_enabled(false) end) end",
    "    if prev.pressBind then pcall(function() prev.pressBind:unbind() end) end",
    "    if prev.releaseBind then pcall(function() prev.releaseBind:unbind() end) end",
    "    _G.__omarchy_snap_drag = nil",
    "    hl.dispatch(hl.dsp.event('omarchy_snap_drag:clear'))",
    "  end",
    "end"
  ]
  return lines.join("\n")
}
