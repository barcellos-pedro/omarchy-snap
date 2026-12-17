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
