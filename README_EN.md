# AutoClicker for macOS

A native auto clicker for macOS: repeated clicks at the cursor, at a fixed point or inside a random area, plus recording mouse actions and replaying them in order.

English | **[中文](README.md)**

<p align="center">
  <img src="docs/modes-en.gif" width="330" alt="The four click modes (light theme)">
  &nbsp;&nbsp;
  <img src="docs/main-dark-en.png" width="330" alt="Sequence mode (dark theme)">
</p>

- **Four click modes**: Follow Mouse, Fixed Position, Random Area, Sequence
- **Record and replay**: perform the actions once; clicks, double-clicks, drags and scrolling are captured and replayed with the same timing
- **Always stoppable**: press `Esc` or shake the mouse left and right, no hotkey to remember
- **No network, no keyboard logging**: the app makes no network requests, and recording listens to the mouse only

---

## Download and Install

**Requirements**: macOS 15.1 or later, Apple silicon or Intel.

1. Download [AutoClicker.zip](app/AutoClicker.zip) (about 2.6 MB) and extract it.
2. Drag `AutoClicker.app` into the Applications folder.
3. On first launch macOS reports that the developer cannot be verified, because the app is not notarized by Apple. Open System Settings → Privacy & Security and click **Open Anyway** at the bottom of the page.
4. Grant Accessibility permission as described below.

### Granting Accessibility Permission

Posting clicks and recording mouse actions both need this permission; the app cannot work without it.

1. Open System Settings → Privacy & Security → Accessibility.
2. Click **+**, add `AutoClicker.app` and turn its switch on.

If AutoClicker is already in the list with its switch on but the app still says permission is missing, select it, click **−** to remove it, then add it again. This often happens after updating the app.

---

## Quick Start

1. Choose a click mode at the top.
2. Pick the target in the Target card (not needed in Follow Mouse mode).
3. Set the click interval and a click count or duration.
4. Click **Start**, or press `⌘⇧S`.
5. To stop: press `Esc`, shake the mouse left and right, or press `⌘⇧X`.

For a first run, set the click count to a small number such as 5 and check that the clicks land where you expect.

---

## Click Modes

| Mode | Where it clicks | How to set the target |
|---|---|---|
| Follow Mouse | Wherever the cursor is | Nothing to set |
| Fixed Position | The same point | Click a spot on screen |
| Random Area | A random position inside a rectangle | Drag a rectangle on screen, like taking a screenshot |
| Sequence | A list of steps, in order | Pick positions one by one, or record |

After picking a target, click **Preview** to see on screen where the clicks will go.

**Follow Window**: the window under the picked position is remembered. If that window is moved later, clicks still land on the same spot inside it; if the window is closed, the run ends instead of clicking blind.

### Sequence and Recording

- **Add Position**: click once on screen to add that position as a step. The mouse button and single / double / triple click come from the current click settings.
- **Record**: the window hides and a recording indicator appears at the top of the screen. Perform the actions once, then press `Esc` or `⌘⇧X` to finish. Recording captures:
  - left, right and middle clicks, with double and triple clicks merged into one step
  - drags, including the path and speed
  - mouse wheel and trackpad scrolling
  - the pause between each step and the previous one
- **Edit Steps**: change each step's wait time, reorder steps or delete them.
- **History**: the last 20 sequences that were run, cleared or replaced are kept automatically and can be restored at any time.

<p align="center">
  <img src="docs/editor-en.png" width="420" alt="The Edit Steps panel">
</p>

In this mode, Click Count becomes **Loops** (how many times the whole sequence runs) and Click Interval becomes **Loop Interval**.

---

## Click Settings

| Option | Description |
|---|---|
| Click Interval | Milliseconds / seconds / minutes |
| Click Count | Stops when reached; 0 means unlimited |
| Duration | Seconds / minutes / hours, stops when elapsed; 0 means unlimited. Whichever of count and duration comes first ends the run |
| Mouse Button | Left / right / middle |
| Click Type | Single / double / triple |
| Delay Start | Counts down before starting, giving you time to switch to the target window |

### Humanization

- **Delay Variation** (0–100%): intervals are no longer exactly equal. Most stay close to the configured value, with an occasional longer pause and some rhythm carried from one click to the next; the time the button is held down is simulated too.
- **Position Jitter** (0–10 px): clicks cluster around the target instead of hitting the same pixel. Applies to Fixed Position and Sequence.

---

## Hotkeys

| Action | Hotkey |
|---|---|
| Start | `⌘ ⇧ S` |
| Stop (also ends a recording) | `⌘ ⇧ X` |
| Capture position | `⌘ ⇧ P` |
| Emergency stop | `Esc`, or shake the mouse quickly left and right |

Capture depends on the mode: in Fixed Position it records the cursor position, in Random Area it starts the selection, in Sequence it adds the cursor position as a step.

Hotkeys are global and work while the app is in the background.

---

## Good to Know

- **Replay does not look at the screen.** A sequence runs by position and time only and does not check whether the interface is ready. If the target app responds slowly, later steps may click the wrong place; when that happens, increase the wait time of the affected step in Edit Steps.
- **The keyboard is not recorded.** Recording covers mouse actions only; typed text and keyboard shortcuts are neither captured nor replayed.
- **Pressing `Esc` while recording also reaches the frontmost app** (it may close a dialog, for example). Use `⌘⇧X` to finish recording when that matters.
- **Changes take effect on the next start.** Editing settings during a run does not affect the current run.
- Please respect the terms of use of the apps and websites you automate.

---

## More

- **Auto save**: all settings and steps are saved automatically and restored on next launch.
- **Languages**: 简体中文, 繁體中文, English, 日本語, 한국어, Français, Deutsch, Español
- **Themes**: System, Light, Dark

---

## Build from Source

Requires Xcode 16 or later. There are no third-party dependencies.

```bash
git clone https://github.com/xiaofeiwuuu/autoclicked.git
cd autoclicked
xcodebuild -project AutoClicker.xcodeproj -scheme AutoClicker -configuration Release -derivedDataPath build build
open build/Build/Products/Release/AutoClicker.app
```

Run the tests:

```bash
xcodebuild test -project AutoClicker.xcodeproj -scheme AutoClicker -destination 'platform=macOS'
```

After every rebuild macOS treats the app as a new one, so the old entry has to be removed from Accessibility and added again. Choosing a development team under Signing & Capabilities in Xcode avoids re-granting each time.

---

Developer: TinyWuyou
