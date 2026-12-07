# AutoClicker for macOS

> A professional auto clicker for macOS | With humanization simulation, global hotkeys, multi-language support

**Keywords**: macOS auto clicker | mouse automation | humanization | click simulator | accessibility

English Version | **[中文版本](README.md)**

---

## 📦 Download

Packaged app: [AutoClicker.zip](app/AutoClicker.zip) (2.6MB)

Extract and double-click to run. Requires Accessibility permission on first launch.

---

## ✨ Features

### 🖱️ Click Control
- **Mouse Button**: Left / Right / Middle
- **Click Type**: Single / Double / Triple
- **Interval**: Milliseconds / Seconds / Minutes
- **Count**: Specific count or unlimited (0=unlimited)
- **Duration**: Stop automatically after a set number of seconds / minutes / hours (0=unlimited); whichever of count and duration comes first ends the run
- **Delay Start**: Countdown before start

### 📍 Click Modes
1. **Follow Mouse** - Click at current mouse position
2. **Fixed Position** - Click at specified coordinates, picked by clicking on screen
3. **Random Area** - Click randomly within a rectangular area, selected by dragging on screen like a screenshot

4. **Sequence** - Run a list of steps in order, optionally looping
   - **Add Position**: pick click positions on screen one by one
   - **Record**: perform the actions once; clicks, double-clicks, drags and scrolling are captured with their timing. Press `Esc` or `⌘⇧X` to finish (keyboard input is never recorded)
   - **Edit Steps**: change each step's wait time and order, or delete it
   - **History**: the last 20 sequences that were run or cleared are kept automatically and can be restored

After picking you can preview the click target and choose to **follow the window**: when the target window is moved, clicks still land on the same spot inside it

### 🎯 Humanization
- **Delay Variation**: 0-100%, intervals follow a human-like distribution (mostly near the set value, occasional longer pauses, rhythm carried between clicks) and the button is held down for a natural duration
- **Position Jitter**: 0-10px, clicks cluster around the target (Fixed Position mode)

### ⌨️ Global Hotkeys
- **Start**: `⌘ Cmd + ⇧ Shift + S`
- **Stop**: `⌘ Cmd + ⇧ Shift + X`
- **Capture**: `⌘ Cmd + ⇧ Shift + P` (Fixed Position: record cursor position; Random Area: start selection; Sequence: add the cursor position as a step)

### 🛑 Emergency Stop
While running, press `Esc` or shake the mouse quickly left and right to stop immediately (no hotkey to remember)

### 💾 Auto Save
All settings, including recorded steps, are saved automatically and restored on next launch

### 🌍 Languages
Simplified Chinese / Traditional Chinese / English / Japanese / Korean / French / German / Spanish

### 🎨 Themes
System / Light / Dark

---

**Developer**: TinyWuyou | 2025-11-12
