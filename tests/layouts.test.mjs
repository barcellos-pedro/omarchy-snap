import test from "node:test"
import assert from "node:assert/strict"
import { loadPragmaLib } from "./loadPragmaLib.mjs"

const Layouts = loadPragmaLib("Layouts.js")

test("usableArea accounts for HiDPI scale, rotation transform, reserved, and extraInsets", () => {
  const mon = {
    x: 100,
    y: 50,
    width: 3840,
    height: 2160,
    scale: 2,
    transform: 1, // 90 deg rotation swaps logical 1920x1080 -> 1080x1920
    reserved: [0, 32, 0, 0]
  }
  const area = Layouts.usableArea(mon, { left: 0, top: 0, right: 0, bottom: 48 })
  assert.deepEqual(area, { x: 100, y: 82, width: 1080, height: 1840 })
})

test("isUltrawide enables extra layouts when aspect ratio >= 2.0", () => {
  const standard = { width: 1920, height: 1080, scale: 1 }
  const ultrawide = { width: 3440, height: 1440, scale: 1 }
  assert.equal(Layouts.isUltrawide(standard), false)
  assert.equal(Layouts.isUltrawide(ultrawide), true)
  assert.equal(Layouts.layoutsForMonitor(standard).length, Layouts.STANDARD_LAYOUTS.length)
  assert.equal(Layouts.layoutsForMonitor(ultrawide).length, Layouts.ALL_LAYOUTS.length)
})

test("clientHasTitlebar respects omarchy-titlebar tag and hyprbars:no_bar exclusions", () => {
  assert.equal(Layouts.clientHasTitlebar({ tags: ["omarchy-titlebar"], class: "ghostty" }), true)
  assert.equal(Layouts.clientHasTitlebar({ tags: ["omarchy-titlebar"], class: "chrome-example.com__-Default" }), true)
  assert.equal(Layouts.clientHasTitlebar({ tags: ["omarchy-titlebar"], class: "google-chrome" }), false)
  assert.equal(Layouts.clientHasTitlebar({ tags: ["omarchy-titlebar"], class: "brave-browser" }), false)
  assert.equal(Layouts.clientHasTitlebar({ tags: ["omarchy-titlebar", "pip"], class: "firefox" }), false)
  assert.equal(Layouts.clientHasTitlebar({ tags: ["omarchy-titlebar"], class: "Hermes", title: "Hermes HUD" }), false)
  assert.equal(Layouts.clientHasTitlebar({ tags: [], class: "ghostty" }), false)
})

test("computeZoneRects splits interior gaps evenly and applies titlebar offset", () => {
  const mon = { x: 0, y: 0, width: 1920, height: 1080, scale: 1, reserved: [0, 0, 0, 0] }
  const layout = Layouts.resolveLayout("split-50-50")
  const rects = Layouts.computeZoneRects(mon, layout, { gapsIn: 10, gapsOut: 20, titlebarHeight: 30 })

  assert.equal(rects.length, 2)
  assert.equal(rects[0].x, 20)
  assert.equal(rects[0].y, 50) // 20 + 30 titlebar
  assert.equal(rects[0].localY, 20) // overlay coordinate excludes titlebar
  assert.equal(rects[1].x - (rects[0].x + rects[0].width), 10) // exact gapsIn seam
  assert.equal(rects[1].x + rects[1].width, 1900) // exact right gapsOut
})

test("nextDirectionalTarget handles half <-> quarter <-> full <-> unsnap transitions", () => {
  assert.deepEqual(Layouts.nextDirectionalTarget(null, "left"), { action: "snap", layoutId: "split-50-50", zoneIndex: 0 })
  assert.deepEqual(
    Layouts.nextDirectionalTarget({ layoutId: "split-50-50", zoneIndex: 0 }, "up"),
    { action: "snap", layoutId: "grid-2x2", zoneIndex: 0 }
  )
  assert.deepEqual(
    Layouts.nextDirectionalTarget({ layoutId: "grid-2x2", zoneIndex: 0 }, "right"),
    { action: "snap", layoutId: "grid-2x2", zoneIndex: 1 }
  )
  assert.deepEqual(
    Layouts.nextDirectionalTarget({ layoutId: "full", zoneIndex: 0 }, "down"),
    { action: "unsnap" }
  )
})

test("edgeZoneTarget classifies edges, 4 corners, top-center full, and interior null", () => {
  const mon = { x: 0, y: 0, width: 1920, height: 1080, scale: 1, transform: 0 }
  assert.deepEqual(Layouts.edgeZoneTarget(5, 500, mon), { layoutId: "split-50-50", zoneIndex: 0 })
  assert.deepEqual(Layouts.edgeZoneTarget(1915, 500, mon), { layoutId: "split-50-50", zoneIndex: 1 })
  assert.deepEqual(Layouts.edgeZoneTarget(960, 5, mon), { layoutId: "full", zoneIndex: 0 })
  assert.deepEqual(Layouts.edgeZoneTarget(10, 10, mon), { layoutId: "grid-2x2", zoneIndex: 0 })
  assert.deepEqual(Layouts.edgeZoneTarget(1910, 10, mon), { layoutId: "grid-2x2", zoneIndex: 1 })
  assert.deepEqual(Layouts.edgeZoneTarget(10, 1070, mon), { layoutId: "grid-2x2", zoneIndex: 2 })
  assert.deepEqual(Layouts.edgeZoneTarget(1910, 1070, mon), { layoutId: "grid-2x2", zoneIndex: 3 })
  assert.equal(Layouts.edgeZoneTarget(960, 540, mon), null)
  assert.equal(Layouts.edgeZoneTarget(960, 1075, mon), null)
})
