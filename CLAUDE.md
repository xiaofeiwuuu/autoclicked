# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

AutoClicker is a native macOS auto-clicker (SwiftUI, Swift 5, deployment target macOS 15.1, bundle id `com.TinyWuyou.AutoClicker`). There are no third-party dependencies and no package manager — everything is in `AutoClicker.xcodeproj` with a single shared scheme, `AutoClicker`.

## Commands

```bash
# Build (Debug)
xcodebuild -project AutoClicker.xcodeproj -scheme AutoClicker -configuration Debug build

# Release build into a local folder (build/ is gitignored)
xcodebuild -project AutoClicker.xcodeproj -scheme AutoClicker -configuration Release -derivedDataPath build build
# -> build/Build/Products/Release/AutoClicker.app

# All tests
xcodebuild test -project AutoClicker.xcodeproj -scheme AutoClicker -destination 'platform=macOS'

# Single test (Swift Testing; AutoClickerTests uses `import Testing`, not XCTest)
xcodebuild test -project AutoClicker.xcodeproj -scheme AutoClicker -destination 'platform=macOS' \
  -only-testing:AutoClickerTests/<SuiteName>/<testName>
```

No linter or formatter is configured. Unit tests cover `ClickHumanizer`, `ShakeDetector`, `SequenceRecording`, `SequenceHistory`, `ClickSettings`, `SettingsStore`, `ClickConfiguration` and the engine's start/stop state; the UI test target is empty. Tests must never let the engine reach a click (use a long interval and stop), since a real click would be posted to the machine running them.

The project uses Xcode file-system-synchronized groups: a new file dropped into `AutoClicker/`, `AutoClickerTests/` or `AutoClickerUITests/` is picked up by its target automatically, so `project.pbxproj` does not need editing to add sources or `.lproj` resources.

## Distribution artifact

`app/AutoClicker.app` and `app/AutoClicker.zip` are a prebuilt binary committed to git, and the READMEs link to the zip as the download. Nothing regenerates them: after a source change that should ship, do a Release build and replace both by hand, otherwise the download silently lags behind the source.

## Architecture

The app is a single `Window` scene (not `WindowGroup`): the global hotkeys and the engine must exist exactly once.

Data flows one way: **`ClickSettings` → `ClickConfiguration` → `ClickerEngine`**.

- `ClickSettings` — everything the user entered, and the single source of truth for the form (`ClickerViewModel.settings`). It keeps each mode's own inputs so switching modes loses nothing. A new user-facing option is added here first. It is persisted as JSON in `UserDefaults` by `SettingsStore` (debounced on every change, restored at launch). Decoding uses synthesized `Codable`, so **adding or renaming a field makes previously saved settings unreadable and they silently reset to defaults**; give new fields a custom `decodeIfPresent` path, or bump `SettingsStore.key`, when that matters. Window ids do not survive a reboot, so `dropStaleAnchors()` runs on load. The view model does not persist when running under tests, so tests cannot overwrite the developer's real settings.
- `ClickConfiguration` — what the engine executes, produced by `ClickSettings.makeConfiguration()` at the moment a run starts and immutable during it. Editing the form while running therefore has no effect until the next start. No randomness lives here.
- `ClickerViewModel` — owns the settings, the delayed-start countdown, start/stop, on-screen picking, preview and hotkey handling, and wires up the engine and the helper objects below. Views hold no logic: `ContentView` composes the mode selector, `ClickSettingsForm` (the three cards: click, target, humanization) and `ControlPanel` (status, start/stop, hotkey hints), each observing the view model.
- `SequenceStep` — one step of the fourth click mode, `.sequence`: a click, a drag (with its sampled path) or a scroll, each with `delayBefore`, a position and an optional `WindowAnchor`. Steps come from two sources that produce the same thing: "add position" (pick a point on screen) and recording. In sequence mode two settings change meaning: `clickCount` is the number of rounds through the whole list and `intervalMs` is the pause between rounds (the form relabels those rows).
- `SequenceRecording` — pure logic turning a stream of `RecordedEvent`s into steps: press/release without movement is a click, consecutive clicks with a rising system click count merge into one double/triple-click step, press-move-release is a drag, and scroll events (including momentum) within 0.25 s merge into one scroll. `SequenceRecorder` is the thin `NSEvent` global-monitor wrapper around it; it listens to mouse events and Esc only and never records keyboard input. While recording, the app's windows are hidden and a click-through `RecordingIndicator` is shown, which is why a global monitor alone is enough and the app never records itself.
- `SequenceHistory` — the last 20 distinct step lists, newest first, shown in the History tab of `SequenceEditorView`. Recording is automatic and exists so that nothing is lost: `ClickerViewModel` records the current steps when a sequence run starts and before they are cleared or replaced by a restore. It is stored by `SequenceHistoryStore` as a JSON file in `~/Library/Application Support/AutoClicker/`, deliberately outside `ClickSettings`/`UserDefaults` (drag paths make it large, and it must survive a settings reset). Not loaded or written under tests.
- `SyntheticMouse` — the only place events are posted (click, drag, scroll), in Quartz coordinates. Every posted event carries `userDataTag` in `eventSourceUserData`; `EmergencyStopMonitor` ignores tagged events so that replaying a back-and-forth drag is not mistaken for the user shaking the mouse.
- `ClickHumanizer` — all randomness, created fresh per run inside the click loop (it carries state between clicks). Intervals are log-normal around the configured value (median = configured interval, range `×e^(-v) … ×e^(1.5v)` for variation `v`) with AR(1) correlation between consecutive clicks; fixed-mode jitter is a 2D Gaussian clipped to the jitter radius (the slider is disabled in the other modes, since jittering `.followMouse` would make the cursor drift — a posted click moves the cursor); a button hold time (30–200 ms, capped at 40% of the interval) applies only when delay variation is above 0, so plain fast clicking is unaffected. It takes an injectable RNG; tests use a seeded one so the statistical assertions are deterministic.
- `ClickerEngine` — `@MainActor`; published state is only mutated on the main actor. `start(with:)` takes the configuration and runs a private `ClickRun` in a detached `Task`: either the repeating loop (sleep a freshly randomized interval, post the click, hop to main to record the count) or the sequence loop (for each step: humanized delay, then the step's action; `clickedCount` counts executed steps). The hold time is taken out of the sleep, not added to the period, and the mouse-up is always posted even if the task is cancelled mid-hold. A run ends on its own when the click count is reached or `maxDuration` elapses, whichever comes first; with a duration set, the loop waits out the remaining time instead of squeezing in a late click. `stop()` cancels the task, and the main-actor callbacks check `Task.isCancelled` so a cancelled loop cannot write into a newer run. Events are posted through `SyntheticMouse` to `.cghidEventTap`; for double/triple clicks `mouseEventClickState` must count up 1, 2, 3 across the repeats.
- `HotkeyManager` — global hotkeys via Carbon `RegisterEventHotKey`. The `HotkeyAction` enum is the single definition of each hotkey (key, modifiers, displayed glyph, title string key); presses arrive through one `onAction` callback handled in `ClickerViewModel`. The capture hotkey is mode-dependent: in `.fixed` it records the cursor position immediately, in `.randomArea` it opens the drag selection, in `.sequence` it appends the cursor position as a new step. The stop hotkey ends a recording when one is in progress.
- `EmergencyStopMonitor` — the way out for a user who cannot reach the Stop button or remember the hotkey: Esc, or shaking the mouse left-right (`ShakeDetector`, driven by hardware deltas so it still works while clicks keep warping the cursor back). The global + local `NSEvent` monitors are installed only while clicking or counting down: `ClickerViewModel` subscribes to `engine.$isRunning` combined with `$isCountingDown`, so every way a run can start or end is covered without touching the monitor by hand.
- `AreaSelectionOverlay` — screenshot-style picking on screen: drag a rectangle (`.area`) or click a spot (`.point`). One borderless transparent window per screen (the app's own windows are hidden meanwhile), returning AppKit global coordinates. It reads mouse positions only and captures nothing, so it needs no Screen Recording permission. Targets are only ever picked on screen: `ClickSettings.fixedPosition` (`CGPoint?`) and `selectedArea` (`CGRect?`) have no manual input fields, and Start is disabled until the current mode has a target (`hasTarget`).
- `WindowAnchor` — when a position or area is picked, the topmost normal window under it is recorded (id, origin, owner name via `CGWindowListCopyWindowInfo`, which needs no permission for those fields). Click coordinates stay absolute; at click time the engine adds "window origin now − origin at pick time" (cached for 100 ms by `WindowAnchorTracker`), so clicks follow the window when it is moved. If the window is gone the run ends rather than clicking blind. Fixed and random-area modes keep separate anchors and every sequence step has its own; the "follow window" toggle decides whether anchors are put into the configuration.
- `RegionHighlighter` — flashes the click target on screen (Preview button and at every start) in click-through windows; for a sequence it shows every step as a numbered marker.
- `AccessibilityManager` — polls `AXIsProcessTrusted` every 2 s; `ClickerViewModel.start()` refuses to run and prompts instead when permission is missing.
- `LocalizationManager` / `ThemeManager` — singletons persisted in `UserDefaults` (`app_language`, `app_theme`).

### UI

The interface is a frosted-glass design drawn with custom controls from `GlassComponents.swift`; system `Form`, `Picker`, `Slider` and bordered buttons are not used in the main window. The deployment target is macOS 15, so this is `NSVisualEffectView` behind-window vibrancy (`GlassWindowBackground`) plus translucent layers, not the macOS 26 Liquid Glass API. New UI should be built from the existing pieces — `GlassCard`, `SettingRow`, `.glassField()`, `GlassSegmented`, `GlassSlider`, `GlassButtonStyle` — and take colors from `GlassPalette`, which holds the dark and light variants.

- The window has a hidden title bar and sizes to its content, and the content height must stay constant: the target card is pinned to the height of its tallest mode (`ClickSettingsForm.targetContentHeight`), because a window that resizes when the click mode changes visibly jitters. There is no scroll view; total height is about 765 pt, which is the budget to keep in mind when adding rows. Anything that appears conditionally has to fit inside an already-reserved height.
- The window material differs by theme: `hudWindow` in dark, `popover` plus a white wash in light. `hudWindow` stays gray under a light appearance, so it cannot be used for both.
- Color is used sparingly: the accent color belongs to the Start button (plus focus rings and slider fills). Other buttons and status text stay neutral; do not tint secondary actions or color-code summaries.
- Row titles use `"key".localizedLabel`, which strips the trailing colon that the strings files carry.
- Label widths vary a lot between languages (German is the longest). Check layout changes in German as well as Chinese; the humanization sliders use a `Grid` for that reason.
- A SwiftUI view can be rendered to a PNG from a unit test with `NSHostingView` + `cacheDisplay(in:to:)` to check layout without Screen Recording permission (the vibrancy background does not render that way, so put a plain color behind it).

### Coordinates

Two global coordinate systems are in play and `ScreenGeometry` is the only place that converts between them. Everything stored in settings and configuration is AppKit (origin bottom-left of the primary display, as from `NSEvent.mouseLocation` and `NSWindow.frame`); Quartz (origin top-left, y down) appears only where events are posted (`ClickerEngine.postClick`) and where windows are queried (`WindowAnchor`, whose offsets are Quartz deltas). The flip uses the primary display (`CGMainDisplayID`), not `NSScreen.main`, which is the screen holding the key window.

### Localization

The app does not use the system language mechanism. `String.localized` looks keys up in the `.lproj` bundle that `LocalizationManager` selected at runtime, with a default of `zh-Hans` regardless of system locale. User-facing strings must go through `"key".localized` (not `LocalizedStringKey` / `NSLocalizedString`), and a new key has to be added to all eight `Localizable.strings` files (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `fr`, `de`, `es`) — a missing key renders as the raw key. Views pick up a language switch only because they observe `LocalizationManager`, so every view that calls `.localized` declares `@ObservedObject private var localizationManager = LocalizationManager.shared`. A reusable component must receive localized text as a value, never as a closure that produces it: with a closure SwiftUI sees unchanged inputs on a language switch and skips the redraw (this is why `GlassSegmented` resolves its titles in `init`). Unused keys were pruned; keep the eight files' key sets identical.

### Places that must change together

- Hotkeys are defined once in `HotkeyAction` (the UI reads its glyphs from there) but are also documented by hand in both READMEs.
- Adding a mouse button means extending the `MouseButton` enum together with its `cgMouseButton`, `eventTypes` and `localizedName` mappings, plus a string in every locale.

### Entitlements

App Sandbox is disabled in `AutoClicker.entitlements`. That is required: posting synthetic mouse events and registering global hotkeys do not work from a sandboxed app, which also rules out Mac App Store distribution in the current design.

## Docs

`README.md` (Chinese) and `README_EN.md` (English) mirror each other; keep both in sync when features change.
