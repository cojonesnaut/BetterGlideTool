# Trackpad Keypad

**Trackpad → Keypad** turns the trackpad into a numeric keypad on demand. It is a trackpad-only feature: a Magic Mouse never types, and keeps moving the pointer while the keypad is on.

## Turning it on

Switch on **Trackpad Keypad** at the top of the page. Keypad mode itself is then turned on and off with:

- the **shortcut**, by default **Right ⌘ + Right ⌥**: press both right-hand keys together and let go. Left and right keys are told apart, and the chord only fires when nothing else is typed while it is held, so ⌘⌥ shortcuts in other apps are unaffected. Record any other set of modifier keys (one is enough, such as Right Option) or an ordinary key combination such as ⌃⌥K. The current shortcut is paused while you record a new one;
- the **Trackpad Keypad** item in the menu bar menu;
- the **Turn Trackpad Keypad On/Off** action, which can be assigned to any gesture or keyboard binding on the Gestures page;
- **Preview Overlay** on the Keypad page (it turns keypad mode on, so the trackpad types; **Turn Off** or Esc ends it).

While keypad mode is on, the menu bar icon turns into a **green keypad with a tapping hand**. Esc on the keyboard turns it off (optional), and it turns off by itself when the Mac sleeps, the user session switches, or gestures are disabled. Keypad mode needs the gesture engine running: with gestures off, the shortcut only beeps.

The page has three categories, like Edge Controls: **Layout** (turning it on, the shortcut, and the keypad itself), **General** (what happens while it is on, and the on-screen keypad) and **Haptics**.

## Layout

The whole trackpad is a 4 × 5 grid, laid out like the numeric keypad of an extended keyboard:

```
 ⌫   =   ÷   ×
 7   8   9   −
 4   5   6   +
 1   2   3   ↵
 0 0     .   ↵
```

Choose **Phone** or **Calculator** above the keypad: Phone puts 1 2 3 on top, Calculator 7 8 9. To rearrange keys, click two keys to swap them. Slots keep their size (a key moved into the wide 0 slot becomes wide), and Phone and Calculator each remember their own arrangement. Swap keys back, or use **Reset Keypad to Defaults**, to restore the usual order. Digits and operators are posted as numeric-keypad keys; ⌫ is the ordinary Delete key and ↵ is keypad Enter.

## Typing

- Tap a key with one finger; it types when the finger **lifts**.
- A tap must be shorter than 0.45 s and slide less than 6% of the surface. A finger left resting longer never types, so it can steady your hand while other fingers tap.
- Several fingers can tap in turn. Fingers that lift together type in the order they landed.
- With **Keep Three-Finger Gestures** on, three or more fingers are passed to your gestures instead, so a gesture can turn the keypad back off. Those fingers never type, even as they lift one by one.
- **Show Keypad on Screen** floats a picture of the keypad, at the trackpad's own proportions, with touched keys lit and each typed key flashing. It never takes keyboard focus. Under **General → On-Screen Keypad**:
  - **Position:** bottom center at first. Drag it with a mouse to move it; the spot (and its display) is remembered. **Reset to Bottom Center** puts it back. While it would cover the focused text field, it moves to the mirrored spot on the other half of the screen, then returns. Only the field's position and size are read, never its contents.
  - **Opacity:** 20–100%.
  - **Show on All Displays:** a copy on every connected display; only the main one can be dragged.
- **Haptics → Key Taps** sets the tick for each key typed: Off, Light (default), Medium or Strong. **Turning On and Off** plays a rising buzz when keypad mode starts and a falling one when it stops. Both need a Force Touch trackpad and follow General → Haptic Feedback.

## What is paused

While the keypad is on, pointer movement, clicks, scrolling and native gestures that come **from a trackpad** are swallowed, and Edge Controls and one- or two-finger TipTaps are paused. Events from a Magic Mouse, other mice, the keyboard, and synthetic input pass untouched. An event whose sender macOS does not identify is held back only while a finger is on the trackpad. A button release always passes, so a click held when the keypad turns on cannot get stuck.

**Block Physical Clicks** (on by default) also holds back pressing the trackpad down and click-dragging. Switched off, a press clicks and click-drags as usual and doesn't type its key. Tap to click is always held back while the keypad is on. A press counts as physical when a finger is still down and none lifted in the last 150 ms; tap-to-click arrives as the tapping finger lifts.

## Configuration file

```yaml
  trackpad_keypad:
    enabled: false
    shortcut_kind: modifiers       # modifiers, keys or none
    shortcut_modifier_keys: "right_command right_option"
    shortcut_key_code: -1          # for keys: a macOS virtual key code
    shortcut_modifiers: ""         # for keys: e.g. "control option"
    layout: calculator             # calculator or phone
    calculator_keys: ""            # swapped keys, slot by slot in reading order; "" = default
    phone_keys: ""
    show_overlay: true
    key_haptic: light              # off, light, medium or strong
    toggle_haptic: true
    escape_turns_off: true
    allow_multi_finger_gestures: true
    block_physical_clicks: true
    overlay_opacity: 1.0           # 0.2 to 1.0
    overlay_all_displays: false
    overlay_x: -1.0                # fraction of the display's free space; -1 = bottom center
    overlay_y: -1.0
    overlay_display: 0             # display ID; 0 = the one with the pointer
```

Modifier key names are `left_`/`right_` + `command`, `option`, `control` or `shift`. Older files without this section, or without `shortcut_kind`, get the defaults. Recognition and configuration have automated checks (`Verification/KeypadTests.swift`); typing feel on physical hardware still needs a hands-on check.
