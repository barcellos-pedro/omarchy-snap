# AGENTS.md

Guidance for coding agents working on **Omarchy Snap** (`io.github.barcellos-pedro.snap`), a Windows Snap–inspired window arrangement plugin for Omarchy 4.5 / 4.6+ (`omarchy-shell` / Quickshell + Hyprland).

---

## Project Overview & Architecture

Omarchy Snap runs inside Omarchy's single long-lived `omarchy-shell` (Quickshell / Qt 6) process as a multi-kind plugin (`service`, `overlay`, `bar-widget`) with `"keepLoaded": true`. There are no external daemons or build artifacts.

### File Map

| Path | Role |
|---|---|
| `manifest.json` | Plugin metadata (`schemaVersion: 1`, reverse-DNS `id`, `kinds`, `entryPoints`, `barWidget` config) |
| `Service.qml` | Thin reactive state/I/O adapter: `ShellIpc`, Hyprland Socket2 (`Hyprland.rawEvent`) listeners (including `custom>>omarchy_snap_drag:...`), runtime Lua drag-watcher lifecycle, atomic Hyprland snapshots, settings I/O, and `SnapBar.qml` / `DragPreview.qml` `Loader`s; delegates domain state transitions and parsers to `SnapState.js` |
| `SnapState.js` | Pure `.pragma library` domain state engine: immutable Snap Group / window slot / pre-snap state transitions, Snap Assist candidate filtering & session planning, settings/gaps/drag-event parsers, and dock-inset math |
| `Layouts.js` | Pure `.pragma library` geometry engine: standard & ultrawide presets, HiDPI/rotation/inset usable area math, pixel-accurate zone rectangles, edge/corner hit-testing (`edgeZoneTarget`), and directional snapping state machine |
| `HyprlandBridge.js` | Pure `.pragma library` Lua builder: strict address validation, text sanitization, atomic `hyprctl eval` snippet generation (`buildSnapLua`, `buildRestoreLua`, `buildRaiseGroupLua`), and runtime drag-watcher install/uninstall builders (`buildInstallDragWatcherLua`, `buildUninstallDragWatcherLua`) |
| `SnapOverlay.qml` | Fullscreen `OverlayWindow` coordinator routing `mode: "flyout"` to `FlyoutCard.qml` and `mode: "assist"` to `AssistZoneCard.qml` |
| `FlyoutCard.qml` | Centered `Super + Z` Snap Layouts preset grid and keyboard navigation |
| `AssistZoneCard.qml` | Zone-anchored Snap Assist live-thumbnail (`ScreencopyView` via `Hyprland.toplevels`) picker with icon fallback and 2D keyboard navigation |
| `tests/` | Node.js (`node:test`) unit test suite for `.pragma library` modules (`SnapState.js`, `Layouts.js`, `HyprlandBridge.js`) |
| `DragPreview.qml` | Click-through translucent `PanelWindow` (`WlrLayer.Top`, `WlrKeyboardFocus.None`, `mask: Region {}`) loaded dynamically by `Service.qml` when `dragToSnapEnabled` is `true` |
| `BarWidget.qml` | Bar button + `PopupCard` for managing active Snap Groups and toggling plugin settings |
| `SnapBar.qml` | Top-center hover strip (`PanelWindow`) loaded dynamically by `Service.qml` when `snapBarEnabled` is `true` |
| `LayoutPreview.qml` | Reusable miniature layout thumbnail shared by `FlyoutCard.qml`, `SnapBar.qml`, and `BarWidget.qml` |
| `PlainText.qml` | `Text` wrapper enforcing `textFormat: Text.PlainText` and `Style.font.family` |
| `i18n/en.json` | English translation catalog loaded via `Translations` |
| `GLOSSARY.md` | Canonical domain glossary: spatial geometry, state entities, lifecycle invariants, interaction workflows, and code-to-UI term mapping |
| `preview.jpg`, `assets/` | Marketplace preview image and README screenshots |

### Component Wiring & State Boundaries

- **Shared service access**:
  - From `SnapOverlay.qml`: `shell.serviceFor("io.github.barcellos-pedro.snap")`
  - From `BarWidget.qml`: `bar.shell.serviceFor("io.github.barcellos-pedro.snap")`
  - `SnapBar.qml` and `DragPreview.qml` receive `service = root` directly from `Service.qml`'s `Loader`s.
- **Runtime drag-to-edge watcher**:
  - Installed inside Hyprland via `hyprctl eval` (`_G.__omarchy_snap_drag`) using `non_consuming = true, transparent = true, ignore_mods = true` binds on `mouse:272` (press & release) and a 33 ms `hl.timer` active only while the left mouse button is held down.
  - Emits `custom>>omarchy_snap_drag:<preview|drop|detached|clear>:...` on Socket2; guarded by a per-instance `_watcherInstanceId` so `Component.onDestruction` during `reloadPlugins` cannot unbind a newly loaded instance's watcher.
- **`ShellIpc` endpoints** (`target: "io.github.barcellos-pedro.snap"` in `Service.qml`):
  - `snapDirection(dir: string)` — directional snap/cycle/unsnap (`left`, `right`, `up`, `down`)
  - `unsnap()` — restore the active window's pre-snap tiled/floating state
  - `applyZone(layoutId: string, zoneIndex: string)` — snap active window directly into a layout zone
  - `restoreGroup(groupId: string)` — switch to group workspace, re-apply zone geometry, and raise members
  - `ungroup(groupId: string)` — dissolve a Snap Group without moving windows
  - `openFlyout()` — clear any active Snap Assist session and toggle the flyout overlay
- **Runtime state persistence**:
  - User settings are stored at `${XDG_STATE_HOME:-~/.local/state}/omarchy/io.github.barcellos-pedro.snap.json`.
  - **Never** write runtime state, logs, or temporary files inside `~/.config/omarchy/plugins/io.github.barcellos-pedro.snap/` — modifying any file in the plugin directory triggers `omarchy-shell` plugin hot-reload.

---

## Build, Validation & Reload Commands

There is no compilation or bundling step; `omarchy-shell` loads `.qml` and `.js` files directly.

### Validation & Linting

Run these before committing or pushing:

```bash
# 1. Validate manifest, entry points, and Marketplace rules
omarchy plugin validate .

# 2. Lint all QML files with Qt 6 qmllint (do NOT use /usr/bin/qmllint, which is Qt 5 and chokes on ShellIpc `: void` types)
/usr/lib/qt6/bin/qmllint -I /usr/share/omarchy/shell ./*.qml

# 3. Visual/headless plugin check
omarchy agent look plugin .

# 4. Confirm omarchy-shell discovers and loads the plugin cleanly
omarchy-shell shell rescanPlugins && omarchy plugin list --json
```

### Reloading During Development

- Standard reload after editing `.qml` files:
  ```bash
  omarchy-shell shell reloadPlugins
  ```
- **`.pragma library` JS edits & stale QML type cache**: Qt caches `.pragma library` JS modules (`SnapState.js`, `Layouts.js`, `HyprlandBridge.js`) in memory across `reloadPlugins`, and may also keep serving a cached compile error after fixing a sibling `.qml` file (e.g., `FlyoutCard.qml`, `AssistZoneCard.qml`, `LayoutPreview.qml`, or `PlainText.qml`). Always restart the shell to flush the cache after editing `.js` files or fixing QML type errors:
  ```bash
  omarchy-restart-shell
  ```

---

## Testing Instructions

### Pure JS Logic (`SnapState.js`, `Layouts.js`, `HyprlandBridge.js`)

All three JS files use `.pragma library` and have zero `Qt`/`Quickshell` dependencies. Run the committed Node.js unit test suite after any change:

```bash
node --test tests/*.test.mjs
```

- **`SnapState.js` invariants**:
  - `parseSettings` / `applySetting`: safely parses persisted JSON, clamps `customGapPx` to `[0, 64]`, and rejects unknown keys/modes.
  - `parseGapsResponse`: doubles `general:gaps_in`, parses `custom` or `int` values, and detects `plugin:hyprbars:enabled` / `bar_height`.
  - `parseDragEvent`: validates `clear`, `preview`, `drop`, and `detached` payloads and rejects malformed addresses.
  - `computeDockInsets`: applies dock clearance only when `visibility === "always"` and an `omarchy-dock` layer is present on that monitor.
  - `snapWindowToZone`, `detachWindow`, `handleWindowMoved`, `ungroup`, `clearGroupWindows`: maintain immutable consistency across `groups`, `windowSlots`, and `preSnapState` (snapping to `"full"` removes the window from prior groups, replacing an occupied zone clears the displaced window's slot, and `ungroup` clears dangling `groupId` pointers while preserving `layoutId`/`zoneIndex`).
  - `buildAssistSession` / `eligibleAssistCandidates`: excludes unmapped, hidden, placed, and special-workspace (`id < 1`) windows, prioritizing same-workspace windows by `focusHistoryID`.
- **`Layouts.js` invariants**:
  - `usableArea(monitor, extraInsets)`: `Math.floor(width / scale)` × `Math.floor(height / scale)`, swaps width/height when `transform % 2 === 1`, subtracts `monitor.reserved` (`[left, top, right, bottom]` or object) and `extraInsets`.
  - `isUltrawide(monitor)`: aspect ratio `>= 2.0` enables `ULTRAWIDE_EXTRA_LAYOUTS`.
  - `computeZoneRects(...)`: outer edges use `gapsOut`, interior shared edges split `gapsIn` evenly (`floor(gIn / 2)` / `gIn - floor(gIn / 2)`), and `titlebarHeight` offsets `y` down and shrinks `height`.
  - `nextDirectionalTarget(currentSlot, direction)`: verifies half ↔ quarter ↔ full ↔ unsnap transitions.
  - `edgeZoneTarget(cursorX, cursorY, monitor, options)`: verifies left/right halves, 4-corner `grid-2x2` quarters, top-center `full`, interior/bottom `null`, HiDPI scaling, rotation, and multi-monitor offsets.
- **`HyprlandBridge.js` invariants**:
  - `normalizeAddress` accepts valid hex addresses (with or without `0x`) and rejects anything not matching `^0x[0-9a-fA-F]+$`.
  - `sanitizeText` strips control characters (`\u0000-\u001F`, `\u007F`), removes `<` and `>`, and truncates to `maxLen`.
  - `buildSnapLua`, `buildRestoreLua`, and `buildRaiseGroupLua` return `""` for invalid addresses and integer-rounded coordinates for valid inputs.
  - `buildInstallDragWatcherLua` / `buildUninstallDragWatcherLua` generate valid Lua with sanitized `instanceId` guards and clean timer/bind teardown.

### Live Integration & Manual Verification

```bash
# Toggle Snap Layouts flyout
omarchy-shell shell toggle io.github.barcellos-pedro.snap

# Directional snapping and restore via ShellIpc
omarchy-shell io.github.barcellos-pedro.snap snapDirection left
omarchy-shell io.github.barcellos-pedro.snap snapDirection up
omarchy-shell io.github.barcellos-pedro.snap unsnap

# Direct zone placement
omarchy-shell io.github.barcellos-pedro.snap applyZone split-70-30 0
```

Manual checklist for UI or geometry changes:
1. **Drag-to-Edge**: Dragging a window (titlebar or `Super + Left-Drag`) to left/right edges, 4 corners, or top-center shows the click-through translucent `DragPreview` without stealing input; releasing snaps the window and launches Snap Assist for multi-zone layouts; resizing or normal clicks must not trigger preview; toggling `dragToSnapEnabled` cleanly installs/uninstalls `_G.__omarchy_snap_drag`.
2. **Flyout (`Super + Z`)**: Arrow keys, `1–6` layout hotkeys, `Enter` to snap, `Esc` to dismiss.
3. **Snap Assist**: Snapping into a multi-zone layout opens a translucent zone-filling overlay with live `ScreencopyView` thumbnails (and icon fallback when `!hasContent`) when `snapAssistEnabled` is on and eligible windows exist (special workspaces with `id < 1` must be excluded); 2D arrow keys + `Enter` and mouse click both place the chosen window.
4. **Bar Widget**: Left-click opens Groups & Settings `PopupCard`; right-click toggles Flyout; verify vertical bar mode renders compact glyph-only button without clipping.
5. **Top-Edge Snap Bar**: Hovering top-center expands smoothly and collapses cleanly on exit; respects `snapBarEnabled`.
6. **Omarchy Environment Edge Cases**: Verify `hyprbars` 30px titlebar offset on floating workspaces (`omarchy-titlebar*` tag) and `omarchy-dock` clearance when `dock.visibility === "always"`.

---

## Code Style & QML/JS Guidelines

- **Formatting**: 2-space indentation, no semicolons, concise comments explaining *why* (geometry math, Qt quirks, IPC formats).
- **ES5-compatible JS in `.pragma library` files**: Stick to `var`, standard `function` declarations, and basic array/object helpers in `SnapState.js`, `Layouts.js`, and `HyprlandBridge.js` for maximum Qt QML JS engine compatibility.
- **Immutable updates for QML reactivity**: Never mutate `property var` maps or arrays in place (`_state`, `_settings`). Always return new objects/arrays from `SnapState.js` (via `Object.assign({}, ...)` or `.slice()`) and reassign so QML bindings re-evaluate.
- **Omarchy theme & motion tokens**:
  - Use `Commons.Color.*` (e.g., `Commons.Color.menu.*`, `Commons.Color.popups.*`) instead of hardcoded colors.
  - Use `Style.space(...)`, `Style.font.*`, `Style.cornerRadius`, and `Style.duration(...)` / `Style.easeOut` so the plugin honors live theme switches, scaling, and `omarchy toggle animations`.
- **Internationalization**:
  - Place all user-facing strings in `i18n/en.json`.
  - Load with `Translations { id: strings; directory: Qt.resolvedUrl("i18n") }`, use `strings.t(...)` / `strings.tn(...)`, and format numbers with `Commons.I18n.formatNumber(...)`.
- **Qt 6 / Omarchy QML gotchas**:
  - **No `FINAL` property shadowing**: Never declare `property var z`, `state`, `visible`, `width`, or `opacity` on an `Item`/`Rectangle` (`Item.z` is `FINAL` in Qt 6 and breaks type loading).
  - **Vertical bar support**: In `BarWidget.qml`, always size against `root.vertical` and `root.barSize`, and keep button text glyph-only when `root.vertical` is `true` (required for warning-free Marketplace validation).
  - **Hyprland `gaps_in` semantics**: `hyprctl -j getoption general:gaps_in` reports the half-gap per window, so total interior gap between adjacent windows is `gIn * 2`.
  - **Dock & titlebar offsets**: `omarchy-dock` uses `exclusiveZone: 0` (excluded from `monitor.reserved`), so `Service.qml` computes the dock footprint (`Style.spacing.xs + Math.round(36 * Style.fontScale) + Style.spacing.md * 2`) and delegates inset resolution to `SnapState.computeDockInsets` when `dock.visibility === "always"` and `omarchy-dock` is present in `hyprctl -j layers`. Floating windows tagged `omarchy-titlebar*` offset by `plugin:hyprbars:bar_height` (queried dynamically in `Service.qml`, default `30px`) unless excluded by Omarchy's `hyprbars:no_bar` rules (`Layouts.clientHasTitlebar`: Chromium-based browsers, `pip`, `WebcamOverlay-*`, and `Hermes HUD`).
  - **Bounded `snapshotProc` & callbacks**: Keep `snapshotProc` wrapped in `timeout -k 1 3 sh -c ...` (process-group deadline alongside the `snapshotTimeout` QML `Timer`), keep `shell.json` reads bounded (`[ -f "$cfg" ]`, `timeout -k 1 1 head -c 65537`, 64 KiB cap under `LC_ALL=C`), and keep `_pendingCallbacks` as a flat, capped array (never nested closures).

---

## Security Considerations

- **Lua injection prevention**:
  - Every `hyprctl eval` snippet **must** be constructed via `HyprlandBridge.js`.
  - Never interpolate raw window addresses, titles, classes, or untrusted IPC arguments into Lua strings. Addresses must pass `Bridge.normalizeAddress` (`^0x[0-9a-fA-F]+$`) and numeric values must pass `intVal`.
- **Shell argument safety**:
  - When calling `Quickshell.execDetached(["sh", "-c", ...])`, pass dynamic values as positional arguments (`"--", arg1, arg2`), never interpolated into the command string (follow the pattern in `saveSettings()` in `Service.qml`).
- **Rich-text / markup safety**:
  - Always display untrusted window titles and app class names using `PlainText` (`PlainText.qml`, which sets `textFormat: Text.PlainText`) and sanitize via `Bridge.sanitizeText(...)`.
- **Strict local scope**:
  - Do not make network requests or automatically modify user config files such as `~/.config/hypr/bindings.lua`. Keybindings are documented in `README.md` for users to opt into manually.

---

## Git, Commits & Marketplace Release Guidelines

- **Commit messages**: Use short, imperative subject lines describing the change (e.g., `Support vertical bar layouts in BarWidget.qml`).
- **Omarchy Plugin Marketplace (`plugins.omarchy.org`) requirements**:
  - Keep `manifest.json`, `LICENSE`, `README.md`, and `preview.jpg` at the repository root.
  - Do not commit symlinks, temporary test scripts, or runtime state files.
  - Keep the permanent reverse-DNS plugin ID (`io.github.barcellos-pedro.snap`) unchanged.
  - Bump `version` in `manifest.json` when cutting a release.
  - Run `omarchy plugin validate .`, `/usr/lib/qt6/bin/qmllint -I /usr/share/omarchy/shell ./*.qml`, and `omarchy agent look plugin .` cleanly before pushing or submitting updates to `omacom/omarchy-plugin-marketplace`.
