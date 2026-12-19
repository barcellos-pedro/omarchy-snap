import test from "node:test"
import assert from "node:assert/strict"
import { loadPragmaLib } from "./loadPragmaLib.mjs"

const Bridge = loadPragmaLib("HyprlandBridge.js")

test("normalizeAddress validates hex addresses and rejects Lua injection payloads", () => {
  assert.equal(Bridge.normalizeAddress("0xAbCd1234"), "0xabcd1234")
  assert.equal(Bridge.normalizeAddress("deadbeef"), "0xdeadbeef")
  assert.equal(Bridge.normalizeAddress("0x1234\"; os.execute('id'); --"), "")
  assert.equal(Bridge.normalizeAddress(""), "")
})

test("sanitizeText strips control characters, HTML angle brackets, and truncates", () => {
  assert.equal(Bridge.sanitizeText("<b>Hello\nWorld</b>", 100), "bHello World/b")
  assert.equal(Bridge.sanitizeText("1234567890", 6), "12345…")
})

test("buildSnapLua, buildRestoreLua, and buildRaiseGroupLua guard invalid inputs", () => {
  assert.equal(Bridge.buildSnapLua("invalid", { x: 0, y: 0, width: 100, height: 100 }), "")
  const snap = Bridge.buildSnapLua("0x1a", { x: 10.6, y: 20.2, width: 800.4, height: 600.7 }, { workspaceId: 2 })
  assert.match(snap, /address:0x1a/)
  assert.match(snap, /workspace = "2"/)
  assert.match(snap, /x = 800, y = 601/)
  assert.match(snap, /x = 11, y = 20/)

  const restoreTiled = Bridge.buildRestoreLua("0x1a", { floating: false })
  assert.match(restoreTiled, /float\(\{ action = "off"/)

  const restoreFloat = Bridge.buildRestoreLua("0x1a", { floating: true, at: [10, 20], size: [400, 300] })
  assert.match(restoreFloat, /float\(\{ action = "on"/)
  assert.match(restoreFloat, /x = 400, y = 300/)

  const groupLua = Bridge.buildRaiseGroupLua(3, [
    { address: "0x1", rect: { x: 0, y: 0, width: 500, height: 500 } },
    { address: "0x2", rect: { x: 500, y: 0, width: 500, height: 500 } }
  ])
  assert.match(groupLua, /focus\(\{ workspace = "3" \}\)/)
  assert.match(groupLua, /address:0x1/)
  assert.match(groupLua, /address:0x2/)
})

test("buildInstallDragWatcherLua & buildUninstallDragWatcherLua sanitize instanceId", () => {
  const install = Bridge.buildInstallDragWatcherLua({ instanceId: "snap_123'; evil()" })
  assert.match(install, /instanceId = 'snap_123evil'/)
  assert.match(install, /local EDGE = 18/)
  assert.match(install, /local CORNER = 120/)

  const uninstallGuarded = Bridge.buildUninstallDragWatcherLua("snap_123")
  assert.match(uninstallGuarded, /prev\.instanceId == 'snap_123'/)

  const uninstallAll = Bridge.buildUninstallDragWatcherLua("")
  assert.doesNotMatch(uninstallAll, /prev\.instanceId ==/)
})
