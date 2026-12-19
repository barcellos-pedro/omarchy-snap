import test from "node:test"
import assert from "node:assert/strict"
import { loadPragmaLib } from "./loadPragmaLib.mjs"

const SnapState = loadPragmaLib("SnapState.js")
const Layouts = loadPragmaLib("Layouts.js")
const Bridge = loadPragmaLib("HyprlandBridge.js")

const helpers = {
  normalizeAddress: Bridge.normalizeAddress,
  sanitizeText: Bridge.sanitizeText
}

test("parseSettings & applySetting clamp and validate values", () => {
  const empty = SnapState.parseSettings("", null)
  assert.equal(empty.ok, true)
  assert.equal(empty.empty, true)
  assert.equal(empty.settings.dragToSnapEnabled, true)

  const parsed = SnapState.parseSettings(JSON.stringify({
    dragToSnapEnabled: false,
    gapMode: "custom",
    customGapPx: 999
  }), null)
  assert.equal(parsed.ok, true)
  assert.equal(parsed.settings.dragToSnapEnabled, false)
  assert.equal(parsed.settings.gapMode, "custom")
  assert.equal(parsed.settings.customGapPx, 64)

  const invalid = SnapState.parseSettings("{bad json", parsed.settings)
  assert.equal(invalid.ok, false)
  assert.equal(invalid.settings.customGapPx, 64)

  const updated = SnapState.applySetting(parsed.settings, "customGapPx", -5)
  assert.equal(updated.changed, true)
  assert.equal(updated.settings.customGapPx, 0)

  const ignored = SnapState.applySetting(parsed.settings, "gapMode", "invalid")
  assert.equal(ignored.changed, false)
})

test("parseGapsResponse doubles gaps_in and detects hyprbars state", () => {
  const res = SnapState.parseGapsResponse(JSON.stringify({
    gapsIn: { custom: "6 6 6 6" },
    gapsOut: { int: 12 },
    tbEnabled: { bool: true },
    tbHeight: { int: 28 }
  }), {})
  assert.equal(res.hyprGapsIn, 12)
  assert.equal(res.hyprGapsOut, 12)
  assert.equal(res.hyprTitlebarEnabled, true)
  assert.equal(res.hyprTitlebarHeight, 28)

  // Reachable gaps but missing hyprbars option disables titlebar offset
  const noBars = SnapState.parseGapsResponse(JSON.stringify({
    gapsIn: { int: 5 },
    gapsOut: { int: 10 },
    tbEnabled: {},
    tbHeight: {}
  }), { hyprTitlebarEnabled: true, hyprTitlebarHeight: 30 })
  assert.equal(noBars.hyprTitlebarEnabled, false)
  assert.equal(noBars.hyprTitlebarHeight, 30)
})

test("parseDragEvent handles clear, preview, drop, detached, and rejects malformed", () => {
  assert.deepEqual(SnapState.parseDragEvent("clear", Bridge.normalizeAddress), { action: "clear" })
  assert.deepEqual(SnapState.parseDragEvent("", Bridge.normalizeAddress), { action: "clear" })

  assert.deepEqual(
    SnapState.parseDragEvent("preview:0xAbC:DP-1:split-50-50:0", Bridge.normalizeAddress),
    { action: "preview", address: "0xabc", monitorName: "DP-1", layoutId: "split-50-50", zoneIndex: 0 }
  )

  assert.deepEqual(
    SnapState.parseDragEvent("drop:1234:HDMI-A-1:grid-2x2:3", Bridge.normalizeAddress),
    { action: "drop", address: "0x1234", monitorName: "HDMI-A-1", layoutId: "grid-2x2", zoneIndex: 3 }
  )

  assert.deepEqual(
    SnapState.parseDragEvent("detached:0xdeadbeef", Bridge.normalizeAddress),
    { action: "detached", address: "0xdeadbeef" }
  )

  assert.equal(SnapState.parseDragEvent("preview:not_hex:DP-1:split-50-50:0", Bridge.normalizeAddress), null)
  assert.equal(SnapState.parseDragEvent("unknown:0x1", Bridge.normalizeAddress), null)
})

test("computeDockInsets applies clearance only when visibility=always and omarchy-dock layer exists", () => {
  const mon = { name: "DP-1" }
  const layers = {
    "DP-1": { levels: { "2": [{ namespace: "omarchy-dock" }] } }
  }
  assert.deepEqual(
    SnapState.computeDockInsets(mon, layers, { visibility: "always", position: "bottom" }, 52),
    { left: 0, top: 0, right: 0, bottom: 52 }
  )
  assert.deepEqual(
    SnapState.computeDockInsets(mon, layers, { visibility: "always", position: "left" }, 52),
    { left: 52, top: 0, right: 0, bottom: 0 }
  )
  assert.deepEqual(
    SnapState.computeDockInsets(mon, layers, { visibility: "hidden", position: "bottom" }, 52),
    { left: 0, top: 0, right: 0, bottom: 0 }
  )
  assert.deepEqual(
    SnapState.computeDockInsets({ name: "HDMI-1" }, layers, { visibility: "always", position: "bottom" }, 52),
    { left: 0, top: 0, right: 0, bottom: 0 }
  )
})

test("snapWindowToZone forms groups, cleans up displaced windows (Bug #2), and removes from group on full (Bug #1)", () => {
  let state = SnapState.createState()
  const c1 = { address: "0x1", title: "Term", class: "ghostty", floating: false, at: [0, 0], size: [800, 600], workspace: { id: 1 } }
  const c2 = { address: "0x2", title: "Browser", class: "firefox", floating: false, at: [0, 0], size: [800, 600], workspace: { id: 1 } }
  const c3 = { address: "0x3", title: "Editor", class: "code", floating: false, at: [0, 0], size: [800, 600], workspace: { id: 1 } }

  state = SnapState.recordPreSnap(state, c1, 1, Bridge.normalizeAddress)
  let r1 = SnapState.snapWindowToZone(state, { workspaceId: 1, monitorName: "DP-1", layoutId: "split-50-50", zoneIndex: 0, client: c1 }, helpers)
  state = r1.state
  assert.equal(SnapState.visibleGroups(state, true).length, 0) // only 1 window so far

  let r2 = SnapState.snapWindowToZone(state, { workspaceId: 1, monitorName: "DP-1", layoutId: "split-50-50", zoneIndex: 1, client: c2 }, helpers)
  state = r2.state
  assert.equal(SnapState.visibleGroups(state, true).length, 1)
  assert.equal(state.windowSlots["0x1"].groupId, r2.group.id)
  assert.equal(state.windowSlots["0x2"].groupId, r2.group.id)

  // Bug #2 regression: c3 replaces c2 in zone 1 -> c2's stale windowSlots entry must be removed
  let r3 = SnapState.snapWindowToZone(state, { workspaceId: 1, monitorName: "DP-1", layoutId: "split-50-50", zoneIndex: 1, client: c3 }, helpers)
  state = r3.state
  assert.equal(state.windowSlots["0x2"], undefined)
  assert.equal(state.windowSlots["0x3"].groupId, r3.group.id)
  assert.deepEqual(r3.group.slots.map((s) => s.address), ["0x1", "0x3"])

  // Bug #1 regression: snapping c1 to "full" must remove c1 from the group
  let r4 = SnapState.snapWindowToZone(state, { workspaceId: 1, monitorName: "DP-1", layoutId: "full", zoneIndex: 0, client: c1 }, helpers)
  state = r4.state
  assert.equal(r4.group, null)
  assert.equal(state.windowSlots["0x1"].layoutId, "full")
  assert.equal(state.windowSlots["0x1"].groupId, "")
  assert.equal(SnapState.visibleGroups(state, true).length, 0)
  assert.deepEqual(state.groups[0].slots.map((s) => s.address), ["0x3"])
})

test("ungroup clears dangling groupId while preserving directional snap slots (Bug #3)", () => {
  let state = SnapState.createState()
  const c1 = { address: "0x1", title: "A", class: "appA" }
  const c2 = { address: "0x2", title: "B", class: "appB" }

  state = SnapState.snapWindowToZone(state, { workspaceId: 1, monitorName: "DP-1", layoutId: "split-50-50", zoneIndex: 0, client: c1 }, helpers).state
  const res = SnapState.snapWindowToZone(state, { workspaceId: 1, monitorName: "DP-1", layoutId: "split-50-50", zoneIndex: 1, client: c2 }, helpers)
  state = res.state
  const gid = res.group.id

  state = SnapState.ungroup(state, gid)
  assert.equal(state.groups.length, 0)
  assert.equal(state.windowSlots["0x1"].groupId, "")
  assert.equal(state.windowSlots["0x1"].layoutId, "split-50-50")
  assert.equal(state.windowSlots["0x2"].groupId, "")
  assert.equal(state.windowSlots["0x2"].zoneIndex, 1)
})

test("detachWindow, handleWindowMoved, and clearGroupWindows maintain state consistency", () => {
  let state = SnapState.createState()
  const c1 = { address: "0x1", title: "A", class: "appA", floating: true, at: [10, 20], size: [500, 400], workspace: { id: 1 } }
  const c2 = { address: "0x2", title: "B", class: "appB", floating: false, at: [0, 0], size: [500, 400], workspace: { id: 1 } }

  state = SnapState.recordPreSnap(state, c1, 1, Bridge.normalizeAddress)
  state = SnapState.snapWindowToZone(state, { workspaceId: 1, monitorName: "DP-1", layoutId: "split-50-50", zoneIndex: 0, client: c1 }, helpers).state
  const r2 = SnapState.snapWindowToZone(state, { workspaceId: 1, monitorName: "DP-1", layoutId: "split-50-50", zoneIndex: 1, client: c2 }, helpers)
  state = r2.state

  // Moving to same workspace is a no-op
  const sameWs = SnapState.handleWindowMoved(state, "0x1", 1, Bridge.normalizeAddress)
  assert.equal(sameWs, state)

  // Moving to different workspace detaches slot/group but keeps preSnapState
  const moved = SnapState.handleWindowMoved(state, "0x1", 2, Bridge.normalizeAddress)
  assert.equal(moved.windowSlots["0x1"], undefined)
  assert.ok(moved.preSnapState["0x1"])

  // clearGroupWindows clears all members' preSnapState & windowSlots
  const cleared = SnapState.clearGroupWindows(state, r2.group.id)
  assert.deepEqual(cleared.addresses, ["0x1", "0x2"])
  assert.equal(cleared.state.groups.length, 0)
  assert.equal(cleared.state.windowSlots["0x1"], undefined)
  assert.equal(cleared.state.preSnapState["0x1"], undefined)
})

test("buildAssistSession excludes special workspaces and prioritizes same workspace by focusHistoryID", () => {
  const mon = { name: "DP-1", x: 0, y: 0, width: 1920, height: 1080, scale: 1, transform: 0, reserved: [0, 0, 0, 0] }
  const layout = Layouts.resolveLayout("split-50-50")
  const rects = Layouts.computeZoneRects(mon, layout, { gapsIn: 10, gapsOut: 10, titlebarHeight: 0 })

  const group = {
    id: "grp-1",
    workspaceId: 1,
    monitorName: "DP-1",
    layoutId: "split-50-50",
    slots: [{ zoneIndex: 0, address: "0x1", title: "Placed", className: "app" }]
  }

  const clients = [
    { address: "0x1", mapped: true, hidden: false, workspace: { id: 1 }, title: "Placed", class: "app", focusHistoryID: 0 },
    { address: "0x2", mapped: true, hidden: false, workspace: { id: -99 }, title: "Scratchpad", class: "term", focusHistoryID: 1 },
    { address: "0x3", mapped: true, hidden: false, workspace: { id: 2 }, title: "OtherWS", class: "browser", focusHistoryID: 1 },
    { address: "0x4", mapped: true, hidden: false, workspace: { id: 1 }, title: "OlderSameWS", class: "notes", focusHistoryID: 5 },
    { address: "0x5", mapped: true, hidden: false, workspace: { id: 1 }, title: "RecentSameWS", class: "editor", focusHistoryID: 2 },
    { address: "0x6", mapped: false, hidden: false, workspace: { id: 1 }, title: "Unmapped", class: "ghost", focusHistoryID: 0 }
  ]

  const session = SnapState.buildAssistSession(group, layout, rects, clients, 1, helpers)
  assert.ok(session)
  assert.equal(session.zoneIndex, 1)
  assert.equal(session.totalZones, 2)
  assert.deepEqual(session.candidates.map((c) => c.address), ["0x5", "0x4", "0x3"])
})
