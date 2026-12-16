import Foundation
import CoreGraphics
import AppKit

/// Trackpad Keypad: the layout's hit testing, tap recognition from contact
/// frames, and the `trackpad_keypad` config section. Pure value checks; they
/// never turn keypad mode on, post keys or touch Settings.
@MainActor
func verifyTrackpadKeypad() {
    // ── Layout ──────────────────────────────────────────────────────────────
    let calc = KeypadLayout(style: .calculator)
    let phone = KeypadLayout(style: .phone)
    // Sensor y = 0 is the edge nearest the user, so y near 1 is the top row.
    precondition(calc.key(atX: 0.1, y: 0.95) == .delete, "top-left is ⌫")
    precondition(calc.key(atX: 0.9, y: 0.95) == .multiply, "top-right is ×")
    precondition(calc.key(atX: 0.1, y: 0.7) == .digit7 && phone.key(atX: 0.1, y: 0.7) == .digit1,
                 "the top digit row is 7 8 9 on a calculator and 1 2 3 on a phone")
    precondition(calc.key(atX: 0.1, y: 0.3) == .digit1 && phone.key(atX: 0.1, y: 0.3) == .digit7)
    precondition(calc.key(atX: 0.4, y: 0.5) == .digit5 && phone.key(atX: 0.4, y: 0.5) == .digit5, "5 stays central")
    precondition(calc.key(atX: 0.1, y: 0.05) == .digit0 && calc.key(atX: 0.4, y: 0.05) == .digit0, "0 spans two columns")
    precondition(calc.key(atX: 0.6, y: 0.05) == .decimal)
    precondition(calc.key(atX: 0.9, y: 0.3) == .enter && calc.key(atX: 0.9, y: 0.05) == .enter, "↵ spans two rows")
    precondition(calc.key(atX: 1, y: 0) == .enter && calc.key(atX: 0, y: 1) == .delete, "the outer edges still hit a key")
    precondition(calc.key(atX: -0.01, y: 0.5) == nil && calc.key(atX: 0.5, y: 1.01) == nil && calc.key(atX: .nan, y: 0.5) == nil)
    for layout in [calc, phone] {
        precondition(Set(layout.cells.map(\.key)) == Set(KeypadKey.allCases), "every key appears exactly once")
        precondition(layout.cells.count == KeypadKey.allCases.count)
        // Every grid cell belongs to exactly one key.
        for row in 0..<KeypadLayout.rows {
            for column in 0..<KeypadLayout.columns {
                precondition(layout.cells.filter { $0.contains(column: column, row: row) }.count == 1,
                             "cell \(column),\(row) has exactly one key")
            }
        }
    }
    // Swapping: two keys trade slots; slot sizes stay put.
    let swapped = calc.swapping(.digit0, .digit5)
    let custom1 = KeypadLayout(style: .calculator, arrangement: swapped)
    precondition(custom1.key(atX: 0.1, y: 0.05) == .digit5 && custom1.key(atX: 0.4, y: 0.05) == .digit5,
                 "5 moved into the wide slot fills both columns")
    precondition(custom1.key(atX: 0.4, y: 0.5) == .digit0, "0 moved into 5's slot")
    precondition(!custom1.isDefaultArrangement && calc.isDefaultArrangement)
    precondition(KeypadLayout(style: .calculator, arrangement: custom1.swapping(.digit0, .digit5)).isDefaultArrangement,
                 "swapping back restores the default")
    precondition(calc.swapping(.digit1, .digit1) == calc.keys, "a key swapped with itself changes nothing")
    precondition(KeypadLayout(style: .phone, arrangement: [.digit1, .digit2]).isDefaultArrangement,
                 "an incomplete arrangement falls back to the style's own")
    precondition(!KeypadLayout.isValidArrangement(Array(calc.keys.dropLast()) + [.digit1]), "a duplicated key is invalid")
    precondition(KeypadLayout.slots.count == KeypadKey.allCases.count, "one slot per key")
    var arranged = TrackpadKeypadSettings()
    arranged.arrangements[.calculator] = swapped
    precondition(arranged.currentLayout.keys == swapped && arranged.keypadLayout(for: .phone).isDefaultArrangement,
                 "each style remembers its own arrangement")
    arranged.layout = .phone
    precondition(arranged.currentLayout.isDefaultArrangement)
    arranged.arrangements[.phone] = KeypadLayout.defaultKeys(for: .phone)
    precondition(TrackpadKeypadSettings.normalized(arranged).arrangements[.phone] == nil, "a default arrangement isn't stored")

    precondition(KeypadKey.allCases.filter(\.isKeypadKey).count == KeypadKey.allCases.count - 1, "only ⌫ lacks the keypad flag")
    precondition(Set(KeypadKey.allCases.map(\.keyCode)).count == KeypadKey.allCases.count, "key codes are distinct")

    // ── Tap recognition ─────────────────────────────────────────────────────
    func touch(_ id: Int32, _ x: Float, _ y: Float) -> KeypadTouch { KeypadTouch(id: id, x: x, y: y) }
    var r = KeypadTapRecognizer()

    // A quick tap types its key on lift, not on landing.
    precondition(r.update(touches: [touch(1, 0.4, 0.5)], timestamp: 1.00, layout: calc).isEmpty, "nothing types on landing")
    precondition(r.touchedKeys == [.digit5], "the key under the finger is lit")
    precondition(r.update(touches: [touch(1, 0.41, 0.5)], timestamp: 1.05, layout: calc).isEmpty)
    precondition(r.update(touches: [], timestamp: 1.10, layout: calc) == [.digit5], "a quick tap types on lift")
    precondition(!r.hasContacts && r.touchedKeys.isEmpty)

    // A long press is a rest, not a key.
    _ = r.update(touches: [touch(2, 0.1, 0.7)], timestamp: 2.0, layout: calc)
    _ = r.update(touches: [touch(2, 0.1, 0.7)], timestamp: 2.6, layout: calc)
    precondition(r.touchedKeys.isEmpty, "a resting finger is no longer lit")
    precondition(r.update(touches: [], timestamp: 2.7, layout: calc).isEmpty, "a long press types nothing")

    // Lift without any frame in between still measures the whole duration.
    _ = r.update(touches: [touch(3, 0.1, 0.7)], timestamp: 3.0, layout: calc)
    precondition(r.update(touches: [], timestamp: 3.5, layout: calc).isEmpty, "a long press with no middle frames types nothing")

    // A slide is not a tap.
    _ = r.update(touches: [touch(4, 0.2, 0.5)], timestamp: 4.0, layout: calc)
    _ = r.update(touches: [touch(4, 0.3, 0.5)], timestamp: 4.05, layout: calc)
    precondition(r.update(touches: [], timestamp: 4.1, layout: calc).isEmpty, "a slide types nothing")

    // Sensor bounce is ignored.
    _ = r.update(touches: [touch(5, 0.4, 0.5)], timestamp: 5.0, layout: calc)
    precondition(r.update(touches: [], timestamp: 5.005, layout: calc).isEmpty, "a 5 ms bounce types nothing")

    // A resting finger steadies the hand while another taps, repeatedly.
    _ = r.update(touches: [touch(10, 0.1, 0.05)], timestamp: 6.0, layout: calc)
    _ = r.update(touches: [touch(10, 0.1, 0.05)], timestamp: 6.6, layout: calc)        // now resting
    var typed: [KeypadKey] = []
    var t = 6.7
    for (id, x, y) in [(Int32(11), Float(0.1), Float(0.7)), (12, 0.4, 0.7), (13, 0.6, 0.7)] {
        typed += r.update(touches: [touch(10, 0.1, 0.05), touch(id, x, y)], timestamp: t, layout: calc)
        typed += r.update(touches: [touch(10, 0.1, 0.05)], timestamp: t + 0.08, layout: calc)
        t += 0.2
    }
    precondition(typed == [.digit7, .digit8, .digit9], "taps beside a resting finger type in order (got \(typed))")
    precondition(r.update(touches: [], timestamp: t, layout: calc).isEmpty, "lifting the resting finger types nothing")

    // Two fingers lifting together type in the order they landed.
    _ = r.update(touches: [touch(20, 0.9, 0.5)], timestamp: 8.00, layout: calc)
    _ = r.update(touches: [touch(20, 0.9, 0.5), touch(21, 0.1, 0.5)], timestamp: 8.03, layout: calc)
    precondition(r.update(touches: [], timestamp: 8.1, layout: calc) == [.plus, .digit4], "simultaneous lifts keep landing order")

    // Fingers taken by a multi-finger gesture never type, even as they lift one by one.
    _ = r.update(touches: [touch(30, 0.4, 0.5)], timestamp: 9.0, layout: calc)
    r.ignoreCurrentContacts([30, 31, 32])
    precondition(r.update(touches: [touch(30, 0.4, 0.5), touch(31, 0.6, 0.5)], timestamp: 9.05, layout: calc).isEmpty)
    precondition(r.update(touches: [touch(30, 0.4, 0.5)], timestamp: 9.08, layout: calc).isEmpty)
    precondition(r.update(touches: [], timestamp: 9.1, layout: calc).isEmpty, "gesture fingers never type")
    precondition(!r.hasContacts, "ignored fingers are forgotten once lifted")
    // …and a fresh finger afterwards types normally.
    _ = r.update(touches: [touch(33, 0.6, 0.05)], timestamp: 9.2, layout: calc)
    precondition(r.update(touches: [], timestamp: 9.25, layout: calc) == [.decimal])

    // A tap that starts off the surface's keys (cannot happen on hardware) is dropped safely.
    _ = r.update(touches: [touch(40, 1.5, 0.5)], timestamp: 10.0, layout: calc)
    precondition(r.update(touches: [], timestamp: 10.05, layout: calc).isEmpty)

    // reset() forgets everything mid-tap.
    _ = r.update(touches: [touch(41, 0.4, 0.5)], timestamp: 11.0, layout: calc)
    r.reset()
    precondition(r.update(touches: [], timestamp: 11.05, layout: calc).isEmpty && !r.hasContacts)

    // ── Modifier chord shortcut ─────────────────────────────────────────────
    let rcmd = ModifierKey.rightCommand.deviceMask, ropt = ModifierKey.rightOption.deviceMask
    let lcmd = ModifierKey.leftCommand.deviceMask, lopt = ModifierKey.leftOption.deviceMask
    let cmdFlag = CGEventFlags.maskCommand.rawValue, optFlag = CGEventFlags.maskAlternate.rawValue
    precondition(TrackpadKeypadSettings.defaultTrigger == .modifiers([.rightCommand, .rightOption]), "the default is Right ⌘ + Right ⌥")
    precondition(TrackpadKeypadSettings.defaultTrigger.displayString == "Right ⌘ + Right ⌥")
    precondition(ModifierKey.keys(inDeviceMask: rcmd | ropt | cmdFlag | optFlag) == [.rightCommand, .rightOption],
                 "device bits tell right from left, ignoring the side-independent flags")
    func chord(_ steps: [(UInt64?, Double)]) -> Int {
        var matcher = ModifierChordMatcher(chord: TrackpadKeypadSettings.defaultTrigger.deviceMask)
        var fired = 0
        for (flags, time) in steps {
            if let flags { if matcher.flagsChanged(flags, time: time) { fired += 1 } } else { matcher.keyDown() }
        }
        return fired
    }
    let both = rcmd | ropt | cmdFlag | optFlag
    precondition(chord([(rcmd | cmdFlag, 0), (both, 0.05), (ropt | optFlag, 0.2), (0, 0.25)]) == 1, "press both, release both: fires once")
    precondition(chord([(ropt | optFlag, 0), (both, 0.05), (rcmd | cmdFlag, 0.2), (0, 0.25)]) == 1, "either order fires")
    precondition(chord([(rcmd | cmdFlag, 0), (both, 0.05), (0, 0.1), (rcmd | cmdFlag, 1), (both, 1.05), (0, 1.1)]) == 2, "twice fires twice")
    precondition(chord([(rcmd | cmdFlag, 0), (0, 0.1)]) == 0, "Right ⌘ alone does nothing")
    precondition(chord([(lcmd | cmdFlag, 0), (lcmd | ropt | cmdFlag | optFlag, 0.05), (0, 0.1)]) == 0, "Left ⌘ + Right ⌥ does nothing")
    precondition(chord([(rcmd | cmdFlag, 0), (rcmd | lopt | cmdFlag | optFlag, 0.05), (0, 0.1)]) == 0, "Right ⌘ + Left ⌥ does nothing")
    precondition(chord([(rcmd | cmdFlag, 0), (both, 0.05), (nil, 0.1), (0, 0.2)]) == 0, "⌘⌥ + a key (a shortcut) never fires")
    precondition(chord([(rcmd | cmdFlag, 0), (both, 0.05), (both | CGEventFlags.maskShift.rawValue | ModifierKey.leftShift.deviceMask, 0.1), (0, 0.2)]) == 0,
                 "an extra modifier spoils the chord")
    precondition(chord([(rcmd | cmdFlag, 0), (both, 0.05), (0, 3.0)]) == 0, "held too long: not a tap")
    precondition(chord([(rcmd | cmdFlag, 0), (both | ModifierKey.leftShift.deviceMask, 0.05), (0, 0.1), (rcmd | cmdFlag, 0.5), (both, 0.55), (0, 0.6)]) == 1,
                 "a spoiled press doesn't block the next one")
    var single = ModifierChordMatcher(chord: ModifierKey.rightOption.deviceMask)
    precondition(!single.flagsChanged(ropt | optFlag, time: 0) && single.flagsChanged(0, time: 0.1), "a one-key chord works too")
    precondition(KeypadTrigger.keys(KeyboardShortcut(keyCode: 0x28, control: true, option: true)).deviceMask == 0)
    precondition(!TrackpadKeypad.shared.isActive && !TrackpadKeypad.shared.needsSparseFrames, "keypad mode starts off")
    precondition(!TrackpadKeypad.shared.consume(nil, count: 0, timestamp: 0), "frames pass through while keypad mode is off")

    // ── Configuration ───────────────────────────────────────────────────────
    let defaults = TrackpadKeypadSettings()
    precondition(!defaults.enabled && defaults.layout == .calculator && defaults.showOverlay && defaults.keyHaptic == .light && defaults.toggleHaptic
                 && defaults.escapeTurnsOff && defaults.allowMultiFingerGestures && defaults.trigger == TrackpadKeypadSettings.defaultTrigger,
                 "defaults: off, calculator, Right ⌘ + Right ⌥, every option on")
    let legacy = GlideConfigParser.parse(yaml: "touchpad:\n  gesture_schema_version: 1\n")!
    precondition(legacy.trackpadKeypad == defaults, "a config without the section gets the defaults")

    func roundTrip(_ keypad: TrackpadKeypadSettings) -> TrackpadKeypadSettings {
        var cfg = GlideConfig()
        cfg.trackpadKeypad = keypad
        return GlideConfigParser.parse(yaml: GlideConfigSerializer.serialize(cfg))!.trackpadKeypad
    }
    precondition(roundTrip(defaults) == defaults, "defaults round-trip")
    var custom = TrackpadKeypadSettings()
    custom.enabled = true
    custom.layout = .phone
    custom.showOverlay = false
    custom.keyHaptic = .strong
    custom.toggleHaptic = false
    custom.escapeTurnsOff = false
    custom.allowMultiFingerGestures = false
    custom.trigger = .keys(KeyboardShortcut(keyCode: 0x2D, command: true, shift: true, control: true, option: true))
    precondition(roundTrip(custom) == custom, "every option and a four-modifier key shortcut round-trip")
    custom.trigger = .modifiers([.leftControl, .rightShift, .rightOption])
    precondition(roundTrip(custom) == custom, "a modifier chord round-trips with its sides")
    custom.trigger = nil
    precondition(roundTrip(custom) == custom, "no shortcut round-trips")
    custom.trigger = .modifiers([])
    precondition(TrackpadKeypadSettings.normalized(custom).trigger == nil, "an empty chord is no shortcut")
    // 3.5.0 builds before the chord shortcut wrote ⌃⌥K with no shortcut_kind: the new default applies.
    let early = GlideConfigParser.parse(yaml: "touchpad:\n  trackpad_keypad:\n    enabled: true\n    shortcut_key_code: 40\n    shortcut_modifiers: \"control option\"\n")!.trackpadKeypad
    precondition(early.enabled && early.trigger == TrackpadKeypadSettings.defaultTrigger, "files without shortcut_kind get Right ⌘ + Right ⌥")

    let odd = GlideConfigParser.parse(yaml: """
    touchpad:
      trackpad_keypad:
        enabled: true
        layout: sideways
        shortcut_kind: keys
        shortcut_key_code: 99999
        shortcut_modifiers: "Control, OPTION"
        show_overlay: false
    """)!.trackpadKeypad
    precondition(odd.enabled && odd.layout == .calculator && !odd.showOverlay, "an unknown layout keeps the default")
    precondition(GlideConfigParser.parse(yaml: "touchpad:\n  trackpad_keypad:\n    show_overlay: maybe\n") == nil,
                 "a malformed value rejects the import as a whole, like every other section")
    precondition(odd.trigger == nil, "an out-of-range key code means no shortcut")
    let mods = GlideConfigParser.parse(yaml: "touchpad:\n  trackpad_keypad:\n    shortcut_kind: keys\n    shortcut_key_code: 40\n    shortcut_modifiers: \"Control, OPTION\"\n")!.trackpadKeypad
    precondition(mods.trigger == .keys(KeyboardShortcut(keyCode: 40, control: true, option: true)), "modifiers parse case- and comma-insensitively")
    let chordFile = GlideConfigParser.parse(yaml: "touchpad:\n  trackpad_keypad:\n    shortcut_kind: modifiers\n    shortcut_modifier_keys: \"Right_Option, right_command bogus\"\n")!.trackpadKeypad
    precondition(chordFile.trigger == TrackpadKeypadSettings.defaultTrigger, "chord key names parse case-insensitively; unknown names are skipped")
    for level in EdgeHapticLevel.allCases {
        custom.keyHaptic = level
        precondition(roundTrip(custom).keyHaptic == level, "key haptic \(level) round-trips")
    }
    precondition(EdgeHapticLevel.light.pattern(attenuated: false) == .softTick && EdgeHapticLevel.off.pattern(attenuated: false) == .none)
    // The single switch of early 3.5.0 builds still imports, and off turns both haptics off.
    let oldOff = GlideConfigParser.parse(yaml: "touchpad:\n  trackpad_keypad:\n    enabled: true\n    haptic_feedback: false\n")
    precondition(oldOff?.trackpadKeypad.keyHaptic == .off && oldOff?.trackpadKeypad.toggleHaptic == false,
                 "an early file with haptic_feedback: false imports with both haptics off")
    let oldOn = GlideConfigParser.parse(yaml: "touchpad:\n  trackpad_keypad:\n    haptic_feedback: true\n")
    precondition(oldOn?.trackpadKeypad.keyHaptic == .light && oldOn?.trackpadKeypad.toggleHaptic == true)
    // On-screen keypad and click settings.
    precondition(defaults.blockPhysicalClicks && defaults.overlayPosition == nil && defaults.overlayOpacity == 1
                 && !defaults.overlayAllDisplays, "defaults: clicks blocked, bottom centre, opaque, one display")
    custom = TrackpadKeypadSettings()
    custom.blockPhysicalClicks = false
    custom.overlayOpacity = 0.45
    custom.overlayAllDisplays = true
    custom.overlayPosition = KeypadOverlayPosition(x: 0.25, y: 0.875, display: 69733248)
    precondition(roundTrip(custom) == custom, "overlay position, display, opacity, all displays and clicks round-trip")
    custom.overlayPosition = KeypadOverlayPosition(x: 0, y: 1, display: 0)
    precondition(roundTrip(custom) == custom, "positions at the very edges round-trip")
    custom.overlayOpacity = 0.01
    custom.overlayPosition = KeypadOverlayPosition(x: 7, y: -3)
    let clamped = TrackpadKeypadSettings.normalized(custom)
    precondition(clamped.overlayOpacity == 0.2 && clamped.overlayPosition == KeypadOverlayPosition(x: 1, y: 0),
                 "opacity and position are clamped")
    let reset = GlideConfigParser.parse(yaml: "touchpad:\n  trackpad_keypad:\n    overlay_x: -1.0\n    overlay_y: 0.5\n")!.trackpadKeypad
    precondition(reset.overlayPosition == nil, "-1 means bottom centre")

    // Overlay placement geometry.
    let visible = NSRect(x: 100, y: 50, width: 1000, height: 700)
    let size = NSSize(width: 360, height: 300)
    let bottom = KeypadOverlayController.origin(for: nil, size: size, in: visible)
    precondition(bottom == NSPoint(x: 100 + 320, y: 50 + 40), "default: centred, 40 pt above the bottom (got \(bottom))")
    let corner = KeypadOverlayController.origin(for: KeypadOverlayPosition(x: 1, y: 1), size: size, in: visible)
    precondition(corner == NSPoint(x: 100 + 640, y: 50 + 400), "1,1 is the top-right corner, fully on screen")
    let dropped = NSRect(origin: NSPoint(x: 260, y: 330), size: size)
    let saved = KeypadOverlayController.position(of: dropped, in: visible, display: 3)
    precondition(KeypadOverlayController.origin(for: saved, size: size, in: visible) == dropped.origin && saved.display == 3,
                 "a dropped spot is saved and restored exactly")
    let offscreen = KeypadOverlayController.position(of: NSRect(origin: NSPoint(x: -500, y: 5000), size: size), in: visible, display: 0)
    precondition(offscreen.x == 0 && offscreen.y == 1, "a spot dragged past the edge is kept on screen")
    let away = KeypadOverlayController.flipped(NSRect(origin: bottom, size: size), in: visible)
    precondition(away.minY == visible.maxY - 40 - size.height && away.minX == bottom.x, "dodging mirrors to the top half")
    let field = FocusedFieldLocator.cocoaFrame(axOrigin: CGPoint(x: 10, y: 20), size: CGSize(width: 200, height: 30), primaryScreenHeight: 900)
    precondition(field == NSRect(x: 10, y: 850, width: 200, height: 30), "AX top-left coordinates convert to Cocoa")

    // Physical press vs tap-to-click.
    precondition(TrackpadKeypad.isPhysicalPress(contacts: 1, lastLift: 0, now: 5), "a finger pressing, nothing lifted: physical")
    precondition(!TrackpadKeypad.isPhysicalPress(contacts: 0, lastLift: 4.99, now: 5), "no finger down: tap-to-click")
    precondition(!TrackpadKeypad.isPhysicalPress(contacts: 1, lastLift: 4.95, now: 5), "a lift just now beside a resting finger: tap-to-click")

    // Arrangements in the config.
    custom = TrackpadKeypadSettings()
    custom.arrangements[.calculator] = swapped
    custom.arrangements[.phone] = KeypadLayout(style: .phone).swapping(.enter, .delete)
    precondition(roundTrip(custom) == custom, "both layouts' arrangements round-trip")
    let badKeys = GlideConfigParser.parse(yaml: "touchpad:\n  trackpad_keypad:\n    calculator_keys: \"digit1 digit2 bogus\"\n    phone_keys: \"\"\n")!.trackpadKeypad
    precondition(badKeys.arrangements.isEmpty, "a damaged or empty arrangement uses the layout's own order")

    let noneFile = GlideConfigParser.parse(yaml: "touchpad:\n  trackpad_keypad:\n    shortcut_kind: none\n")!.trackpadKeypad
    precondition(noneFile.trigger == nil, "shortcut_kind none means no shortcut")

    // The gesture action survives a rule round-trip.
    precondition(GestureAction.catalog.contains { $0.actions.contains(.toggleKeypad) }, "the action is offered in the picker")
    precondition(GestureAction(rawValue: GestureAction.toggleKeypad.rawValue) == .toggleKeypad)

    print("PASS: trackpad keypad layout, per-finger tap recognition (rests, slides, bounce, gestures, order) and Right ⌘ + Right ⌥ chord matching and trackpad_keypad config round-trips")
}
