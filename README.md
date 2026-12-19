# Omarchy Snap

A Windows Snap–inspired window arrangement plugin for **Omarchy 4.5 / 4.6+** (`omarchy-shell` / Quickshell + Hyprland).

![Omarchy Snap Overview](preview.jpg)

## Features

- **Drag-to-Edge Snapping** — Drag any window (via titlebar or `Super + Left-Drag`) to the left/right edges for 50/50 halves, any of the 4 corners for 2×2 quarters, or top-center to maximize, with a smooth translucent drop-zone preview.
- **Snap Layouts Flyout (`Super + Z`)** — Keyboard- and mouse-driven layout picker with monitor-adaptive presets:
  - **Standard (16:9 / 16:10):** 50/50 Split, 70/30 Split, 1 Left + 2 Right, 2×2 Grid, 3 Columns, and 25/50/25 Center Focus.
  - **Ultrawide (≥21:9):** Adds Focus + 2 Right and 4 Columns.
- **Directional Keyboard Snapping (`Super + Alt + Arrows`)** — Snap to halves, cycle into quarters, maximize to usable area, or restore (`Super + Alt + Backspace`).
- **Snap Assist with Live Thumbnails** — After placing a window in a multi-zone layout (via drag-to-edge, keyboard, or flyout), automatically opens a translucent overlay in the remaining zone displaying live window thumbnails (`ScreencopyView`) to click or arrow-select into place.
- **Snap Groups** — Automatically groups 2+ windows snapped into the same layout so you can re-focus, re-tile, or ungroup them from the Omarchy bar with one click.
- **Top-Edge Snap Bar** — A subtle top-center trigger pill that expands on hover into a compact layout picker strip.
- **Bar, Dock, Titlebar & HiDPI Aware** — Respects `monitor.reserved` bar insets, fractional scaling, rotated monitors, Omarchy `hyprbars` titlebars on floating workspaces, and the Omarchy dock when set to `"always"`.
- **Native Omarchy Integration** — Follows your live Omarchy theme, animations (`omarchy toggle animations`), corner radius, and language catalog, with zero extra Quickshell processes.

### Screenshots

#### Snap Layouts Flyout

Press `Super + Z` (or right-click the bar icon) to open the keyboard- and mouse-driven layout picker:

![Omarchy Snap Layouts Flyout](assets/snap-flyout.jpg)

#### Snap Assist

After snapping a window into a multi-zone layout, pick another window from live thumbnails to fill the remaining zone:

![Snap Assist with Live Thumbnails](assets/snap-assist.jpg)

#### Top-Edge Snap Bar

Hover the subtle top-center trigger pill to reveal the compact layout picker strip:

![Top-Edge Snap Bar Trigger Pill](assets/snap-bar-pill.png)

![Top-Edge Snap Bar Expanded](assets/snap-bar.png)

#### Bar Widget

Left-click the bar icon to manage active **Snap Groups** or toggle plugin **Settings** (right-click to toggle the **Snap Layouts** flyout):

| Snap Groups | Settings |
|---|---|
| ![Bar Widget — Snap Groups](assets/popup-groups.png) | ![Bar Widget — Settings](assets/popup-settings.png) |

---

## Dependencies

- **Omarchy 4.5 / 4.6+** (`omarchy-shell` / Quickshell)
- **Hyprland** with Omarchy's Lua dispatcher environment (`hyprctl eval`, `hl.dsp.window.*`)
- **Nerd Font** (installed by default in Omarchy) for the bar icon glyph

---

## Installation

### 1. Install and enable the plugin

```bash
omarchy plugin add https://github.com/barcellos-pedro/omarchy-snap --enable
```

If you want to place the bar widget in a specific section (default is `right`):

```bash
omarchy bar put io.github.barcellos-pedro.snap --section right
```

### 2. Add Hyprland keybindings

> [!NOTE]
> Omarchy plugins do not modify Hyprland keybindings automatically. Adding the bindings below to `~/.config/hypr/bindings.lua` enables keyboard snapping (`Super + Z` flyout and directional shortcuts). Without them, you can still snap windows via **Drag to Edge**, the **Bar Widget**, or the **Top-Edge Snap Bar**.

#### Recommended (conflict-free with Omarchy defaults)

These bindings avoid Omarchy's default `SUPER + Arrows` (focus) and `SUPER + SHIFT + Arrows` (swap):

```lua
-- Omarchy Snap (io.github.barcellos-pedro.snap)
o.bind("SUPER + Z", "Snap layout picker", "omarchy-shell shell toggle io.github.barcellos-pedro.snap")
o.bind("SUPER + ALT + LEFT", "Snap window left", "omarchy-shell io.github.barcellos-pedro.snap snapDirection left")
o.bind("SUPER + ALT + RIGHT", "Snap window right", "omarchy-shell io.github.barcellos-pedro.snap snapDirection right")
o.bind("SUPER + ALT + UP", "Snap window up", "omarchy-shell io.github.barcellos-pedro.snap snapDirection up")
o.bind("SUPER + ALT + DOWN", "Snap window down", "omarchy-shell io.github.barcellos-pedro.snap snapDirection down")
o.bind("SUPER + ALT + BACKSPACE", "Unsnap window", "omarchy-shell io.github.barcellos-pedro.snap unsnap")
```

#### Alternative & optional keybinding ideas

- **Vim-style directional snapping (`H / J / K / L`):**
  ```lua
  o.bind("SUPER + ALT + H", "Snap window left", "omarchy-shell io.github.barcellos-pedro.snap snapDirection left")
  o.bind("SUPER + ALT + L", "Snap window right", "omarchy-shell io.github.barcellos-pedro.snap snapDirection right")
  o.bind("SUPER + ALT + K", "Snap window up", "omarchy-shell io.github.barcellos-pedro.snap snapDirection up")
  o.bind("SUPER + ALT + J", "Snap window down", "omarchy-shell io.github.barcellos-pedro.snap snapDirection down")
  ```
- **Direct layout zone shortcuts** (jump straight into a favorite zone without opening the flyout):
  ```lua
  -- Snap active window into the 50% center column of 25/50/25 Focus
  o.bind("SUPER + ALT + C", "Snap center focus", "omarchy-shell io.github.barcellos-pedro.snap applyZone center-focus 1")
  -- Snap active window into the 70% main column of 70/30 Split
  o.bind("SUPER + ALT + M", "Snap main 70%", "omarchy-shell io.github.barcellos-pedro.snap applyZone split-70-30 0")
  ```
- **Windows-style `SUPER + Arrows`** (replaces Omarchy's default directional focus bindings — unbind them first):
  ```lua
  hl.unbind("SUPER + LEFT")
  hl.unbind("SUPER + RIGHT")
  hl.unbind("SUPER + UP")
  hl.unbind("SUPER + DOWN")
  o.bind("SUPER + LEFT", "Snap window left", "omarchy-shell io.github.barcellos-pedro.snap snapDirection left")
  o.bind("SUPER + RIGHT", "Snap window right", "omarchy-shell io.github.barcellos-pedro.snap snapDirection right")
  o.bind("SUPER + UP", "Snap window up", "omarchy-shell io.github.barcellos-pedro.snap snapDirection up")
  o.bind("SUPER + DOWN", "Snap window down", "omarchy-shell io.github.barcellos-pedro.snap snapDirection down")
  ```

After editing `~/.config/hypr/bindings.lua`, reload Hyprland:

```bash
hyprctl reload
```

---

## Usage

| Shortcut / Action | Behavior |
|---|---|
| `Super + Z` | Toggle the **Snap Layouts** flyout (`Arrows` / `1–6` to choose, `Enter` to snap, `Esc` to close) |
| `Super + Alt + Left / Right` | Snap active window to left or right half |
| `Super + Alt + Up / Down` | Cycle snapped half into top/bottom quarter, maximize to usable area, or unsnap |
| `Super + Alt + Backspace` | Unsnap active window and restore its previous tiled or floating geometry |
| **Drag window to screen edge / corner** | Show translucent drop preview and release to snap (left/right halves, 4-corner 2×2 quarters, top-center maximize) |
| **Top-center screen edge** | Hover the subtle top-center pill to reveal the compact **Snap Bar** |
| **Bar widget (left-click)** | Open **Snap Groups** & **Settings** popup card |
| **Bar widget (right-click)** | Toggle the **Snap Layouts** flyout directly |

Settings (Drag to Edge, Snap Assist, Snap Bar, Snap Groups, and Hyprland vs. Custom gap size) are persisted in `~/.local/state/omarchy/io.github.barcellos-pedro.snap.json`.

---

## Architecture

Everything runs inside Omarchy's single long-lived `omarchy-shell` (Quickshell) process as one multi-kind plugin (`service`, `overlay`, `bar-widget`) — no background daemons or extra Quickshell instances.

```mermaid
flowchart LR
    subgraph Input["Triggers & Events"]
        KB["Hyprland Keybinds<br/>(~/.config/hypr/bindings.lua)"]
        EV["Hyprland Socket2<br/>(Hyprland.rawEvent)"]
        USER["Mouse / Keyboard<br/>(Bar & Top Edge)"]
    end

    subgraph Plugin["io.github.barcellos-pedro.snap (inside omarchy-shell)"]
        SVC["Service.qml<br/>ShellIpc · Snapshots · Event & Watcher Lifecycle"]

        subgraph Engines["Pure .pragma library Engines (Unit-Tested)"]
            ST["SnapState.js<br/>Groups · Slots · Pre-Snap · Assist · Parsers"]
            LAY["Layouts.js<br/>Monitor Presets · Bar/Dock/Titlebar Insets"]
            BR["HyprlandBridge.js<br/>Validated Atomic Lua Builder"]
        end

        subgraph UI["QML Views (sharing LayoutPreview.qml)"]
            OV["SnapOverlay.qml<br/>FlyoutCard.qml · AssistZoneCard.qml"]
            DP["DragPreview.qml<br/>Translucent Drop-Zone Preview"]
            BW["BarWidget.qml<br/>Groups & Settings PopupCard"]
            SB["SnapBar.qml<br/>Top-Edge Hover Strip"]
        end
    end

    HYPR["Hyprland Compositor<br/>(hyprctl eval · hl.dsp.window.*)"]

    KB -->|"omarchy-shell IPC"| SVC
    KB -->|"shell toggle"| OV
    EV -->|"closewindow / movewindow / workspace / custom drag"| SVC
    USER --> BW
    USER --> SB

    OV <-->|"shell.serviceFor()"| SVC
    DP --> SVC
    BW <-->|"bar.shell.serviceFor()"| SVC
    SB --> SVC

    SVC --> ST
    SVC --> LAY
    SVC --> BR
    BR -->|"atomic snap / restore / drag watcher"| HYPR
    HYPR -.->|"hyprctl -j monitors, clients, layers"| SVC
```

| File | Role |
|---|---|
| `manifest.json` | Declares `service`, `overlay`, and `bar-widget` entry points (`keepLoaded: true`) |
| `Service.qml` | Thin reactive service adapter: `ShellIpc`, atomic Hyprland snapshots, Socket2 event & drag-watcher lifecycle, settings I/O, and view `Loader`s |
| `SnapState.js` | Pure domain state engine: immutable Snap Group / slot / pre-snap transitions, Snap Assist session planning, settings/gaps/drag-event parsers, and dock-inset math |
| `Layouts.js` | Pure geometry math: monitor-adaptive presets, edge/corner hit-testing, HiDPI scale, rotation, `reserved` bar insets, `hyprbars` titlebar offset, and dock clearance |
| `HyprlandBridge.js` | Strict address validation, text sanitization, atomic `hyprctl eval` Lua command generation, and runtime drag-watcher Lua builder |
| `SnapOverlay.qml` | Fullscreen `OverlayWindow` coordinator routing `mode: "flyout"` to `FlyoutCard.qml` and `mode: "assist"` to `AssistZoneCard.qml` |
| `FlyoutCard.qml` | Centered `Super + Z` Snap Layouts preset grid and keyboard navigation |
| `AssistZoneCard.qml` | Zone-anchored Snap Assist live-thumbnail (`ScreencopyView`) picker with icon fallback and 2D keyboard navigation |
| `DragPreview.qml` | Click-through translucent `PanelWindow` showing the target drop zone while dragging a window near a monitor edge or corner |
| `BarWidget.qml` | Bar button + `PopupCard` for managing Snap Groups and toggling settings |
| `SnapBar.qml` | Top-center hover strip for quick mouse-driven layout picking |
| `LayoutPreview.qml` | Reusable miniature layout renderer shared across `FlyoutCard.qml`, `SnapBar.qml`, and `BarWidget.qml` |

---

## Removal

1. Remove the plugin from Omarchy:

```bash
omarchy plugin remove io.github.barcellos-pedro.snap
```

2. Remove the `-- Omarchy Snap` bindings block from `~/.config/hypr/bindings.lua` and run `hyprctl reload`.
3. *(Optional)* Delete saved settings:

```bash
rm -f ~/.local/state/omarchy/io.github.barcellos-pedro.snap.json
```

---

## License

[MIT](LICENSE) © 2026 Pedro Barcellos
