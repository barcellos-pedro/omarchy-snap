# Omarchy Snap — Domain Glossary

Canonical definitions of the domain concepts, data structures, coordinate systems, state invariants, and UI terms used across **Omarchy Snap** (`io.github.barcellos-pedro.snap`).

---

## Domain Map

```mermaid
flowchart LR
    MON["Monitor"] --> UA["Usable Area<br/>(scale, transform, reserved, dock insets)"]
    LAY["Layout (Preset)"] --> Z["Zone<br/>(normalized 0..1)"]
    UA --> ZR["Zone Rect<br/>(global + monitor-local px)"]
    Z --> ZR
    WIN["Window / Client<br/>(0x address)"] --> PS["Pre-Snap State"]
    WIN --> WS["Window Slot"]
    WS --> GRP["Snap Group<br/>(workspace, monitor, layout)"]
    GRP --> AS["Snap Assist Session"]
```

---

## Spatial & Geometry Concepts

Defined primarily in `Layouts.js` and hydrated by `Service.qml`.

### Monitor
A display object reported by `hyprctl -j monitors` (`name`, `x`, `y`, `width`, `height`, `scale`, `transform`, `reserved`, `focused`, `activeWorkspace`).
- Physical pixel dimensions (`width`, `height`) are divided by `scale` (`Math.floor(dim / scale)`) to obtain logical coordinates.
- Rotated monitors with odd `transform` values (`transform % 2 === 1`, i.e., 90° / 270°) swap logical `width` and `height`.

### Usable Area
The logical pixel rectangle `{ x, y, width, height }` available for snapping on a monitor (`Layouts.usableArea`).
- Computed from the monitor's logical bounds minus `monitor.reserved` (Wayland exclusive zones such as the Omarchy bar, accepted as `[left, top, right, bottom]` or `{ left, top, right, bottom }`) and `extraInsets` (Dock Insets).
- Clamped to a minimum size of `100 × 100` px.

### Dock Insets (`extraInsets`)
Additional `{ left, top, right, bottom }` clearance reserved for `omarchy-dock` (`SnapState.computeDockInsets`).
- Because `omarchy-dock` uses `exclusiveZone: 0`, it does not appear in `monitor.reserved`.
- Insets are applied **only** when `shell.json`'s `dock.visibility === "always"` **and** an `omarchy-dock` layer is present on that monitor in `hyprctl -j layers`.
- Footprint matches Omarchy's `DockWindow.qml`: `Style.spacing.xs + Math.round(36 * Style.fontScale) + Style.spacing.md * 2`.

### Effective Gaps & Titlebar Offset
The spacing and decoration descriptor `{ gapsIn, gapsOut, titlebarHeight }` passed to `Layouts.computeZoneRects` (assembled by `Service.effectiveGaps(client)`):
- **`gapsMode === "hyprland"`**: Reads `general:gaps_in` and `general:gaps_out` via `hyprctl -j getoption`. Because Hyprland's `gaps_in` is the *half-gap per window*, `hyprGapsIn` is doubled (`gIn * 2`) so snapped windows match tiled window spacing.
- **`gapsMode === "custom"`**: Uses `customGapPx` (clamped to `[0, 64]`, default `10`) for both `gapsIn` and `gapsOut`.
- **`titlebarHeight`**: When `plugin:hyprbars:enabled` is true and `Layouts.clientHasTitlebar(client)` returns true (window has an `omarchy-titlebar*` tag and is not excluded by `NO_TITLEBAR_CLASS_RE`, `pip*` tags, or `Hermes HUD`), set to `plugin:hyprbars:bar_height` (default `30` px); otherwise `0`.

### Layout (Preset)
A named arrangement of normalized fractional zones `{ id, nameKey, zones }`. Layouts are grouped into three sets:
- **Standard Layouts** (`STANDARD_LAYOUTS`, 6 presets available on all monitors):
  - `split-50-50` (*50 / 50 Split*)
  - `split-70-30` (*70 / 30 Split*)
  - `one-plus-two` (*1 Left + 2 Right*)
  - `grid-2x2` (*2 × 2 Grid*)
  - `cols-3-even` (*3 Columns*)
  - `center-focus` (*25 / 50 / 25 Focus*)
- **Ultrawide Extra Layouts** (`ULTRAWIDE_EXTRA_LAYOUTS`, 2 presets unlocked when `Layouts.isUltrawide(monitor)` is true, i.e., usable aspect ratio `width / height >= 2.0`):
  - `center-focus-split` (*Focus + 2 Right*)
  - `cols-4` (*4 Columns*)
- **Full Layout** (`full`, returned by `Layouts.fullLayout()` / `Layouts.resolveLayout("full")`):
  - Single `{ x: 0, y: 0, w: 1, h: 1 }` zone used by directional maximize (`up`) and top-center Drag-to-Edge.
  - **Invariant**: Snapping a window to `"full"` removes it from any prior Snap Group and never creates a new Snap Group (`groupId: ""`).

### Zone
A normalized sub-rectangle `{ x, y, w, h }` in `[0, 1]` space inside a Layout, addressed by its 0-based `zoneIndex`.

### Zone Rect
A pixel-accurate rectangle produced by `Layouts.computeZoneRects(monitor, layout, gaps, extraInsets)` for a specific Zone. Outer layout edges receive `gapsOut`; interior shared edges split `gapsIn` evenly (`floor(gIn / 2)` and `gIn - floor(gIn / 2)`) to prevent double gaps or 1 px seams.

Each Zone Rect carries **two coordinate spaces**:
- **Global logical coordinates** (`x`, `y`, `width`, `height`): Relative to the compositor's global logical space, with `titlebarHeight` added to `y` and subtracted from `height` (because `hyprbars` draws the titlebar *above* `window.y`). Passed to `HyprlandBridge.buildSnapLua`.
- **Monitor-local overlay coordinates** (`localX`, `localY`, `localWidth`, `localHeight`): Relative to the monitor's top-left corner, **without** the `titlebarHeight` offset so overlays cover the full visual zone (titlebar + client area). Used by `DragPreview.qml` and `AssistZoneCard.qml`.

---

## Window & State Entities

Managed immutably by `SnapState.js` (`Service._state`) so QML bindings re-evaluate cleanly on every transition.

### Window / Client & Window Address
A Hyprland window reported by `hyprctl -j clients` or `activewindow`, uniquely identified by its **Window Address**: a lowercase hex string matching `^0x[0-9a-fA-F]+$` (normalized by `HyprlandBridge.normalizeAddress`). Invalid addresses are rejected at every boundary.

### Pre-Snap State (`_state.preSnapState[address]`)
A snapshot of a window's original mode and geometry captured **once** on its first snap (`SnapState.recordPreSnap`):
```js
{ floating: boolean, at: [x, y], size: [w, h], workspaceId: number }
```
- **Invariants**:
  - Subsequent re-snaps do **not** overwrite an existing entry.
  - Dragging a window away (`detached`) or moving it to another workspace (`movewindowv2`) preserves `preSnapState` (`clearPreSnap: false`) so the user can still restore the original geometry.
  - Cleared (`clearPreSnap: true`) only on explicit Unsnap, `Tile All`, or `closewindow`.

### Window Slot (`_state.windowSlots[address]`)
Per-window placement record tracking where a snapped window currently sits:
```js
{ layoutId: string, zoneIndex: number, monitorName: string, workspaceId: number, groupId: string }
```
- Drives `Layouts.nextDirectionalTarget` for directional snapping.
- When a window is snapped to `"full"` or its group is dissolved via `ungroup`, `groupId` is `""` while `layoutId` and `zoneIndex` remain intact.

### Group Slot (`group.slots[]`)
Per-group member entry stored inside a Snap Group, always sorted ascending by `zoneIndex`:
```js
{ zoneIndex: number, address: string, title: string, className: string }
```
- `title` (max 80 chars) and `className` (max 48 chars) are sanitized via `HyprlandBridge.sanitizeText` (strips control chars and `<`/`>`).
- **Displacement invariant**: Snapping a new window into an already-occupied `zoneIndex` of a group removes the displaced window from `group.slots` and clears its stale `windowSlots[displacedAddr]` entry if it still pointed to that group.

### Snap Group (`_state.groups[]`)
A logical grouping of windows snapped into the same `(workspaceId, monitorName, layoutId)` tuple:
```js
{ id: "grp-<seq>", workspaceId: number, monitorName: string, layoutId: string, slots: GroupSlot[] }
```
- **Internal vs. Visible Snap Group**:
  - *Internal*: Created as soon as **1** window is snapped into a multi-zone layout so `buildAssistSession` knows which zones are occupied.
  - *Visible* (`SnapState.visibleGroups` / `Service.snapGroups`): Surfaced in `BarWidget.qml` only when `snapGroupsEnabled === true` and `slots.length >= 2`.
- **Single-membership invariant**: A window can belong to at most one Snap Group at a time; snapping it elsewhere removes it from any previous group first, pruning groups that become empty.

### Window & Group Lifecycle Actions

| Action | Service / State Function | Effect on Windows | Effect on State |
|---|---|---|---|
| **Snap** | `Service.applyZone` → `SnapState.snapWindowToZone` | Un-maximizes, floats, resizes, moves, raises, focuses via `buildSnapLua` | Records `preSnapState` (if absent), updates `windowSlots` and `groups`, optionally starts Snap Assist |
| **Unsnap** | `Service.unsnapWindow` → `SnapState.detachWindow(..., { clearPreSnap: true })` | Restores original floating bounds or returns to tiled mode via `buildRestoreLua` | Removes from `groups`, deletes `windowSlots` and `preSnapState`, clears Snap Assist |
| **Detach** | `SnapState.detachWindow` | None (triggered by `closewindow`, `movewindowv2`, or drag-away `detached`) | Removes from `groups` and `windowSlots`; clears `preSnapState` only when `clearPreSnap: true` |
| **Restore / Focus** | `Service.restoreGroup` → `Bridge.buildRaiseGroupLua` | Focuses group workspace, re-applies each live member's Zone Rect, raises all members | Unchanged |
| **Tile All** | `Service.tileGroup` → `SnapState.clearGroupWindows` | Un-floats (`floating: false`) every member window | Deletes the group plus all members' `windowSlots` and `preSnapState` |
| **Ungroup** | `Service.ungroup` → `SnapState.ungroup` | None (windows stay in place) | Deletes the group; clears `groupId` on members' `windowSlots` while keeping `layoutId`/`zoneIndex` |

---

## Interaction Workflows & UI Surfaces

### Snap Layouts Flyout (`FlyoutCard.qml`)
Centered modal overlay (`SnapOverlay.qml` with `mode: "flyout"`, `WlrLayer.Overlay`, `WlrKeyboardFocus.Exclusive`).
- Triggered by `Super + Z` (`omarchy-shell shell toggle io.github.barcellos-pedro.snap`), `ShellIpc.openFlyout()`, or right-clicking the Bar Widget.
- Displays `layoutsForFocusedMonitor()` with mouse and keyboard navigation (`Arrows`, `1–6` layout hotkeys, `Enter` to snap, `Esc` to dismiss).

### Snap Assist (`AssistZoneCard.qml`, `Service.assistSession`)
Zone-anchored overlay (`SnapOverlay.qml` with `mode: "assist"`) opened automatically after snapping into a multi-zone layout when `snapAssistEnabled` is true, at least one zone remains unoccupied, and eligible candidates exist (`SnapState.buildAssistSession`).
- Renders live window previews via Quickshell `ScreencopyView` (matching normalized addresses against `Hyprland.toplevels`), falling back to desktop app icons when `!hasContent`.
- **Assist Candidate** (`SnapState.eligibleAssistCandidates`): A Hyprland client that is `mapped`, not `hidden`, not already placed in the group, and on a regular workspace (`workspace.id >= 1`, excluding special workspaces such as scratchpads). Sorted with `sameWorkspace === true` first, then `focusHistoryID` ascending (most recently focused first).

### Directional Snapping (`Service.snapDirection`, `Layouts.nextDirectionalTarget`)
Keyboard-driven state machine (`left`, `right`, `up`, `down`) based on the active window's current `Window Slot`:
- `left` / `right`: Moves between left/right halves (`split-50-50` zones `0` / `1`), or horizontally between quarters (`grid-2x2` `0↔1`, `2↔3`).
- `up`: Promotes a left/right half into a top quarter (`grid-2x2` `0` / `1`), promotes a bottom quarter back to a half, or maximizes to `full`.
- `down`: Demotes a left/right half into a bottom quarter (`grid-2x2` `2` / `3`), demotes a top quarter back to a half, or triggers `unsnap`.

### Drag-to-Edge & Drag Watcher (`HyprlandBridge.js`, `Service.qml`)
Mouse-driven edge/corner snapping powered by a runtime Lua watcher installed inside Hyprland (`_G.__omarchy_snap_drag`) when `dragToSnapEnabled` is true:
- Uses `non_consuming = true, transparent = true, ignore_mods = true` binds on `mouse:272` (press & release) and a `33 ms` `hl.timer` enabled **only while the left mouse button is held down** (zero idle CPU).
- Distinguishes window drags (`|Δx| >= 6` or `|Δy| >= 6`) from clicks and resizes (`|Δw| > 2` or `|Δh| > 2` cancels tracking).
- Classifies cursor position against monitor edges (`edgeThreshold = 18` px) and corners (`cornerSize = min(120, floor(min(w, h) / 3))` px) via `Layouts.edgeZoneTarget` / Lua `classify`:
  - 4 corners → `grid-2x2` zones `0..3`
  - Left / right edges → `split-50-50` zones `0` / `1`
  - Top center → `full` zone `0`
- Emits Socket2 events `custom>>omarchy_snap_drag:<preview|drop|detached|clear>:...` parsed by `SnapState.parseDragEvent`.
- Guarded by `Service._watcherInstanceId` so `Component.onDestruction` during plugin hot-reload cannot unbind a newly loaded instance's watcher.

### Drag Preview (`DragPreview.qml`, `Service.dragPreview`)
Click-through (`mask: Region {}`, `WlrLayer.Top`, `WlrKeyboardFocus.None`) translucent drop-zone indicator rendered on the target monitor using `zoneRect`'s monitor-local coordinates (`localX`, `localY`, `localWidth`, `localHeight`). Loaded dynamically by `Service.qml` only when `dragToSnapEnabled` is true.

### Top-Edge Snap Bar (`SnapBar.qml`)
Minimal top-center hover trigger pill (`WlrLayer.Overlay`, `WlrKeyboardFocus.None`) that expands on pointer entry into a single-row strip of `LayoutPreview` thumbnails and collapses after a `220 ms` exit timer. Loaded dynamically by `Service.qml` only when `snapBarEnabled` is true.

### Bar Widget (`BarWidget.qml`)
Omarchy bar integration displaying the Snap glyph (plus visible group count on horizontal bars; glyph-only when `root.vertical` is true).
- **Left-click**: Toggles the `PopupCard` with **Groups** and **Settings** tabs.
- **Right-click**: Toggles the **Snap Layouts Flyout** directly.

---

## Infrastructure & Boundary Terms

### Atomic Snapshot (`Service.snapshotProc`, `Service.refreshSnapshot`)
A single bounded (`timeout -k 1 3 sh -c ...`) subprocess capturing `hyprctl -j monitors`, `clients`, `activewindow`, `layers`, and `~/.config/omarchy/shell.json` (capped at 64 KiB under `LC_ALL=C`) in one round-trip, avoiding cross-call races. Callers enqueue continuations into `_pendingCallbacks` (capped at 16).

### Settings (`Service._settings`, `SnapState.DEFAULT_SETTINGS`)
User configuration persisted as JSON at `${XDG_STATE_HOME:-~/.local/state}/omarchy/io.github.barcellos-pedro.snap.json`:
- `snapAssistEnabled` (default `true`)
- `snapBarEnabled` (default `true`)
- `snapGroupsEnabled` (default `true`)
- `dragToSnapEnabled` (default `true`)
- `gapMode` (`"hyprland"` | `"custom"`, default `"hyprland"`)
- `customGapPx` (integer `0..64`, default `10`)

Runtime state is never written inside `~/.config/omarchy/plugins/io.github.barcellos-pedro.snap/`, as modifying files there triggers `omarchy-shell` plugin hot-reload.

### Lua Bridge (`HyprlandBridge.js`)
Pure `.pragma library` module that constructs every `hyprctl eval` Lua snippet (`buildSnapLua`, `buildRestoreLua`, `buildRaiseGroupLua`, `buildInstallDragWatcherLua`, `buildUninstallDragWatcherLua`). Enforces `normalizeAddress` (`^0x[0-9a-fA-F]+$`) and integer rounding (`intVal`) so untrusted window metadata or IPC arguments can never inject arbitrary Lua.

---

## Code-to-UI Terminology Cross-Reference

Several concepts use slightly different names across code, IPC, settings, and UI strings. Use this table to translate accurately without introducing accidental renames:

| Canonical Concept | Code / State Symbol | `ShellIpc` Endpoint | `i18n/en.json` Key | User-Facing UI Label |
|---|---|---|---|---|
| **Snap Layouts Flyout** | `FlyoutCard.qml`, `mode: "flyout"` | `openFlyout()` | `flyout.title` | *Snap Layouts* |
| **Snap Assist** | `AssistZoneCard.qml`, `assistSession`, `snapAssistEnabled` | *(automatic after `applyZone`)* | `assist.title`, `settings.snapAssist` | *Snap Assist* |
| **Drag-to-Edge** | `dragToSnapEnabled`, `_G.__omarchy_snap_drag`, `DragPreview.qml` | *(Socket2 `custom>>omarchy_snap_drag:*`)* | `settings.dragToSnap` | *Drag to Edge* |
| **Top-Edge Snap Bar** | `SnapBar.qml`, `snapBarEnabled` | — | `settings.snapBar` | *Snap Bar* |
| **Snap Group** | `_state.groups[]` (internal), `snapGroups` (visible, `>= 2` slots) | — | `settings.snapGroups`, `popup.tab.groups` | *Snap Groups* / *Groups* |
| **Restore Group** | `Service.restoreGroup(groupId)` | `restoreGroup(groupId)` | `popup.group.restore` | *Focus* |
| **Tile Group** | `Service.tileGroup(groupId)` → `clearGroupWindows` | — | `popup.group.tileAll` | *Tile All* |
| **Ungroup** | `Service.ungroup(groupId)` → `SnapState.ungroup` | `ungroup(groupId)` | `popup.group.ungroup` | *Ungroup* |
| **Unsnap Window** | `Service.unsnapWindow(addr)` | `unsnap()` | `popup.unsnapActive` | *Unsnap Active Window* |
| **Window Slot vs. Group Slot** | `_state.windowSlots[addr]` vs. `group.slots[i]` | — | — | *(internal)* |
| **Global vs. Local Zone Rect** | `rect.{x,y,width,height}` vs. `rect.{localX,localY,localWidth,localHeight}` | — | — | *(internal)* |
