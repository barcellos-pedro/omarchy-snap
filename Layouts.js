.pragma library

// Pure layout definitions, monitor usable-area math, pixel-accurate zone
// rectangles, and directional snapping transitions for Omarchy Snap.

var STANDARD_LAYOUTS = [
  {
    id: "split-50-50",
    nameKey: "layout.split-50-50",
    zones: [
      { x: 0, y: 0, w: 0.5, h: 1 },
      { x: 0.5, y: 0, w: 0.5, h: 1 }
    ]
  },
  {
    id: "split-70-30",
    nameKey: "layout.split-70-30",
    zones: [
      { x: 0, y: 0, w: 0.7, h: 1 },
      { x: 0.7, y: 0, w: 0.3, h: 1 }
    ]
  },
  {
    id: "one-plus-two",
    nameKey: "layout.one-plus-two",
    zones: [
      { x: 0, y: 0, w: 0.5, h: 1 },
      { x: 0.5, y: 0, w: 0.5, h: 0.5 },
      { x: 0.5, y: 0.5, w: 0.5, h: 0.5 }
    ]
  },
  {
    id: "grid-2x2",
    nameKey: "layout.grid-2x2",
    zones: [
      { x: 0, y: 0, w: 0.5, h: 0.5 },
      { x: 0.5, y: 0, w: 0.5, h: 0.5 },
      { x: 0, y: 0.5, w: 0.5, h: 0.5 },
      { x: 0.5, y: 0.5, w: 0.5, h: 0.5 }
    ]
  },
  {
    id: "cols-3-even",
    nameKey: "layout.cols-3-even",
    zones: [
      { x: 0, y: 0, w: 1 / 3, h: 1 },
      { x: 1 / 3, y: 0, w: 1 / 3, h: 1 },
      { x: 2 / 3, y: 0, w: 1 / 3, h: 1 }
    ]
  },
  {
    id: "center-focus",
    nameKey: "layout.center-focus",
    zones: [
      { x: 0, y: 0, w: 0.25, h: 1 },
      { x: 0.25, y: 0, w: 0.5, h: 1 },
      { x: 0.75, y: 0, w: 0.25, h: 1 }
    ]
  }
]

var ULTRAWIDE_EXTRA_LAYOUTS = [
  {
    id: "center-focus-split",
    nameKey: "layout.center-focus-split",
    zones: [
      { x: 0, y: 0, w: 0.25, h: 1 },
      { x: 0.25, y: 0, w: 0.5, h: 1 },
      { x: 0.75, y: 0, w: 0.25, h: 0.5 },
      { x: 0.75, y: 0.5, w: 0.25, h: 0.5 }
    ]
  },
  {
    id: "cols-4",
    nameKey: "layout.cols-4",
    zones: [
      { x: 0, y: 0, w: 0.25, h: 1 },
      { x: 0.25, y: 0, w: 0.25, h: 1 },
      { x: 0.5, y: 0, w: 0.25, h: 1 },
      { x: 0.75, y: 0, w: 0.25, h: 1 }
    ]
  }
]

var ALL_LAYOUTS = STANDARD_LAYOUTS.concat(ULTRAWIDE_EXTRA_LAYOUTS)

function usableArea(monitor, extraInsets) {
  if (!monitor) return { x: 0, y: 0, width: 1920, height: 1080 }
  var scale = Number(monitor.scale)
  if (!isFinite(scale) || scale <= 0) scale = 1

  var width = Math.floor(Number(monitor.width || 0) / scale)
  var height = Math.floor(Number(monitor.height || 0) / scale)

  var transform = Number(monitor.transform || 0)
  if (transform % 2 === 1) {
    var tmp = width
    width = height
    height = tmp
  }

  var left = 0
  var top = 0
  var right = 0
  var bottom = 0
  var reserved = monitor.reserved
  if (Array.isArray(reserved)) {
    left = Number(reserved[0] || 0)
    top = Number(reserved[1] || 0)
    right = Number(reserved[2] || 0)
    bottom = Number(reserved[3] || 0)
  } else if (reserved && typeof reserved === "object") {
    left = Number(reserved.left || 0)
    top = Number(reserved.top || 0)
    right = Number(reserved.right || 0)
    bottom = Number(reserved.bottom || 0)
  }

  if (extraInsets && typeof extraInsets === "object") {
    left += Math.max(0, Number(extraInsets.left || 0))
    top += Math.max(0, Number(extraInsets.top || 0))
    right += Math.max(0, Number(extraInsets.right || 0))
    bottom += Math.max(0, Number(extraInsets.bottom || 0))
  }

  return {
    x: Math.round(Number(monitor.x || 0) + left),
    y: Math.round(Number(monitor.y || 0) + top),
    width: Math.max(100, Math.round(width - left - right)),
    height: Math.max(100, Math.round(height - top - bottom))
  }
}

function isUltrawide(monitor) {
  var area = usableArea(monitor)
  return area.height > 0 && (area.width / area.height) >= 2.0
}

function layoutsForMonitor(monitor) {
  if (isUltrawide(monitor)) return ALL_LAYOUTS
  return STANDARD_LAYOUTS
}

function layoutById(layoutId) {
  var key = String(layoutId || "")
  for (var i = 0; i < ALL_LAYOUTS.length; i++) {
    if (ALL_LAYOUTS[i].id === key) return ALL_LAYOUTS[i]
  }
  return STANDARD_LAYOUTS[0]
}

// Mirrors Omarchy's hyprbars:no_bar rules in /usr/share/omarchy/default/hypr/workspace-modes.lua.
// Anchored to the full class name so Chromium web apps (chrome-<host>_<path>-<profile>) still keep
// their titlebar offset.
var NO_TITLEBAR_CLASS_RE = /^((google-)?[cC]hrom(e|ium)|[bB]rave-(browser|origin)|[mM]icrosoft-edge|Vivaldi-stable|helium|WebcamOverlay-(small|medium|large))$/

function clientHasTitlebar(client) {
  if (!client || !Array.isArray(client.tags)) return false
  var hasTag = false
  for (var i = 0; i < client.tags.length; i++) {
    var tag = String(client.tags[i] || "")
    if (tag === "pip" || tag === "pip*") return false
    if (tag.indexOf("omarchy-titlebar") === 0) hasTag = true
  }
  if (!hasTag) return false

  var cls = String(client.class || client.initialClass || "")
  if (cls && NO_TITLEBAR_CLASS_RE.test(cls)) return false
  if (cls === "Hermes" && String(client.title || "") === "Hermes HUD") return false
  return true
}

// Compute pixel-accurate zone rectangles in Hyprland logical monitor coordinates.
// Outer edges get `gapsOut`, interior shared edges get `gapsIn` split evenly
// (half on each side) so adjacent windows align without double gaps or 1px seams.
function computeZoneRects(monitor, layout, gaps, extraInsets) {
  var area = usableArea(monitor, extraInsets)
  var gOut = Math.max(0, Math.round(Number(gaps && gaps.gapsOut !== undefined ? gaps.gapsOut : 10)))
  var gIn = Math.max(0, Math.round(Number(gaps && gaps.gapsIn !== undefined ? gaps.gapsIn : 10)))
  var titlebar = Math.max(0, Math.round(Number(gaps && gaps.titlebarHeight !== undefined ? gaps.titlebarHeight : 0)))

  var innerX = area.x + gOut
  var innerY = area.y + gOut
  var innerW = Math.max(100, area.width - gOut * 2)
  var innerH = Math.max(100, area.height - gOut * 2)

  var halfInLeft = Math.floor(gIn / 2)
  var halfInRight = gIn - halfInLeft
  var halfInTop = Math.floor(gIn / 2)
  var halfInBottom = gIn - halfInTop

  var eps = 0.001
  var rects = []
  var zones = layout && Array.isArray(layout.zones) ? layout.zones : []

  for (var i = 0; i < zones.length; i++) {
    var z = zones[i]
    var x0 = innerX + Math.round(z.x * innerW)
    var x1 = innerX + Math.round((z.x + z.w) * innerW)
    var y0 = innerY + Math.round(z.y * innerH)
    var y1 = innerY + Math.round((z.y + z.h) * innerH)

    if (z.x > eps) x0 += halfInRight
    if (z.x + z.w < 1 - eps) x1 -= halfInLeft
    if (z.y > eps) y0 += halfInBottom
    if (z.y + z.h < 1 - eps) y1 -= halfInTop

    var rectY = y0 + titlebar
    var rectH = Math.max(60, (y1 - y0) - titlebar)
    var rectW = Math.max(80, x1 - x0)

    rects.push({
      zoneIndex: i,
      x: x0,
      y: rectY,
      width: rectW,
      height: rectH,
      // Monitor-local overlay coordinates (relative to monitor top-left)
      localX: x0 - Math.round(Number(monitor ? (monitor.x || 0) : 0)),
      localY: y0 - Math.round(Number(monitor ? (monitor.y || 0) : 0)),
      localWidth: rectW,
      localHeight: Math.max(60, y1 - y0)
    })
  }
  return rects
}

// Directional snapping state machine (SUPER + ALT + LEFT/RIGHT/UP/DOWN).
// Returns { action: "snap", layoutId, zoneIndex } or { action: "unsnap" }.
function nextDirectionalTarget(currentSlot, direction) {
  var dir = String(direction || "").toLowerCase()
  var lid = currentSlot ? String(currentSlot.layoutId || "") : ""
  var zi = currentSlot && typeof currentSlot.zoneIndex === "number" ? currentSlot.zoneIndex : -1

  if (dir === "left") {
    if (lid === "grid-2x2" && zi === 1) return { action: "snap", layoutId: "grid-2x2", zoneIndex: 0 }
    if (lid === "grid-2x2" && zi === 3) return { action: "snap", layoutId: "grid-2x2", zoneIndex: 2 }
    return { action: "snap", layoutId: "split-50-50", zoneIndex: 0 }
  }

  if (dir === "right") {
    if (lid === "grid-2x2" && zi === 0) return { action: "snap", layoutId: "grid-2x2", zoneIndex: 1 }
    if (lid === "grid-2x2" && zi === 2) return { action: "snap", layoutId: "grid-2x2", zoneIndex: 3 }
    return { action: "snap", layoutId: "split-50-50", zoneIndex: 1 }
  }

  if (dir === "up") {
    if (lid === "split-50-50" && zi === 0) return { action: "snap", layoutId: "grid-2x2", zoneIndex: 0 }
    if (lid === "split-50-50" && zi === 1) return { action: "snap", layoutId: "grid-2x2", zoneIndex: 1 }
    if (lid === "grid-2x2" && zi === 2) return { action: "snap", layoutId: "split-50-50", zoneIndex: 0 }
    if (lid === "grid-2x2" && zi === 3) return { action: "snap", layoutId: "split-50-50", zoneIndex: 1 }
    // Default UP: vertical maximize / top-half fallback -> full usable area
    return { action: "snap", layoutId: "full", zoneIndex: 0 }
  }

  if (dir === "down") {
    if (lid === "split-50-50" && zi === 0) return { action: "snap", layoutId: "grid-2x2", zoneIndex: 2 }
    if (lid === "split-50-50" && zi === 1) return { action: "snap", layoutId: "grid-2x2", zoneIndex: 3 }
    if (lid === "grid-2x2" && zi === 0) return { action: "snap", layoutId: "split-50-50", zoneIndex: 0 }
    if (lid === "grid-2x2" && zi === 1) return { action: "snap", layoutId: "split-50-50", zoneIndex: 1 }
    if (lid === "full") return { action: "unsnap" }
    return { action: "unsnap" }
  }

  return null
}

function fullLayout() {
  return {
    id: "full",
    nameKey: "layout.full",
    zones: [{ x: 0, y: 0, w: 1, h: 1 }]
  }
}

function resolveLayout(layoutId) {
  if (String(layoutId || "") === "full") return fullLayout()
  return layoutById(layoutId)
}

// Classify a cursor position against a monitor's edges and corners for
// drag-to-edge snapping. Returns { layoutId, zoneIndex } or null.
function edgeZoneTarget(cursorX, cursorY, monitor, options) {
  if (!monitor) return null
  var cx = Number(cursorX)
  var cy = Number(cursorY)
  if (!isFinite(cx) || !isFinite(cy)) return null

  var scale = Number(monitor.scale)
  if (!isFinite(scale) || scale <= 0) scale = 1

  var logW = Math.floor(Number(monitor.width || 0) / scale)
  var logH = Math.floor(Number(monitor.height || 0) / scale)
  if (logW <= 0 || logH <= 0) return null

  var transform = Number(monitor.transform || 0)
  if (transform % 2 === 1) {
    var tmp = logW
    logW = logH
    logH = tmp
  }

  var monX = Number(monitor.x || 0)
  var monY = Number(monitor.y || 0)
  var lx = cx - monX
  var ly = cy - monY
  if (lx < -2 || ly < -2 || lx > logW + 2 || ly > logH + 2) return null

  var opts = options || {}
  var edge = (typeof opts.edgeThreshold === "number" && opts.edgeThreshold > 0) ? opts.edgeThreshold : 18
  var cornerRaw = (typeof opts.cornerSize === "number" && opts.cornerSize > 0) ? opts.cornerSize : 120
  var corner = Math.min(cornerRaw, Math.floor(Math.min(logW, logH) / 3))

  var nearLeft = lx <= edge
  var nearRight = lx >= (logW - edge)
  var nearTop = ly <= edge
  var nearBottom = ly >= (logH - edge)

  if ((nearLeft && ly <= corner) || (nearTop && lx <= corner)) {
    return { layoutId: "grid-2x2", zoneIndex: 0 }
  }
  if ((nearRight && ly <= corner) || (nearTop && lx >= (logW - corner))) {
    return { layoutId: "grid-2x2", zoneIndex: 1 }
  }
  if ((nearLeft && ly >= (logH - corner)) || (nearBottom && lx <= corner)) {
    return { layoutId: "grid-2x2", zoneIndex: 2 }
  }
  if ((nearRight && ly >= (logH - corner)) || (nearBottom && lx >= (logW - corner))) {
    return { layoutId: "grid-2x2", zoneIndex: 3 }
  }

  if (nearLeft) return { layoutId: "split-50-50", zoneIndex: 0 }
  if (nearRight) return { layoutId: "split-50-50", zoneIndex: 1 }
  if (nearTop) return { layoutId: "full", zoneIndex: 0 }

  return null
}
