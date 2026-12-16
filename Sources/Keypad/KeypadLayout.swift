import Foundation

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Trackpad Keypad: layout and tap recognition
//
// The trackpad surface is split into a 4 × 5 grid laid out like the numeric
// keypad of an extended keyboard. Taps are recognized per finger, on lift, so
// several fingers can type in turn and a resting finger never types anything.
//
// Everything here is plain value logic with no input or UI, so it can be
// exercised by the verification suite without hardware.
// ─────────────────────────────────────────────────────────────────────────────

/// One key of the trackpad keypad.
enum KeypadKey: String, CaseIterable, Codable, Hashable {
    case digit0, digit1, digit2, digit3, digit4, digit5, digit6, digit7, digit8, digit9
    case decimal, enter, plus, minus, multiply, divide, equals, delete

    /// The label drawn on the key.
    var label: String {
        switch self {
        case .digit0: return "0"
        case .digit1: return "1"
        case .digit2: return "2"
        case .digit3: return "3"
        case .digit4: return "4"
        case .digit5: return "5"
        case .digit6: return "6"
        case .digit7: return "7"
        case .digit8: return "8"
        case .digit9: return "9"
        case .decimal: return "."
        case .enter: return "↵"
        case .plus: return "+"
        case .minus: return "−"
        case .multiply: return "×"
        case .divide: return "÷"
        case .equals: return "="
        case .delete: return "⌫"
        }
    }

    /// macOS virtual key code (kVK_ANSI_Keypad…, or kVK_Delete for ⌫).
    var keyCode: UInt16 {
        switch self {
        case .digit0: return 0x52
        case .digit1: return 0x53
        case .digit2: return 0x54
        case .digit3: return 0x55
        case .digit4: return 0x56
        case .digit5: return 0x57
        case .digit6: return 0x58
        case .digit7: return 0x59
        case .digit8: return 0x5B
        case .digit9: return 0x5C
        case .decimal: return 0x41
        case .multiply: return 0x43
        case .plus: return 0x45
        case .divide: return 0x4B
        case .enter: return 0x4C
        case .minus: return 0x4E
        case .equals: return 0x51
        case .delete: return 0x33
        }
    }

    /// Whether the key belongs to the numeric keypad (and so carries the
    /// numeric-pad flag when posted). ⌫ is the ordinary Delete key.
    var isKeypadKey: Bool { self != .delete }

    var isDigit: Bool {
        switch self {
        case .digit0, .digit1, .digit2, .digit3, .digit4,
             .digit5, .digit6, .digit7, .digit8, .digit9: return true
        default: return false
        }
    }
}

/// Where the digits sit on the keypad.
enum KeypadLayoutStyle: String, Codable, CaseIterable, Identifiable {
    /// 7 8 9 on the top digit row, as on a keyboard or calculator.
    case calculator = "calculator"
    /// 1 2 3 on the top digit row, as on a phone.
    case phone = "phone"

    var id: String { rawValue }
    var englishName: String { self == .calculator ? "Calculator" : "Phone" }
    var displayName: String { L(englishName) }
}

/// A place on the grid. Rows count from the top, columns from the left.
struct KeypadSlot: Equatable {
    let column: Int
    let row: Int
    var columnSpan: Int = 1
    var rowSpan: Int = 1
}

/// A key in its slot.
struct KeypadCell: Equatable {
    let key: KeypadKey
    let column: Int
    let row: Int
    var columnSpan: Int = 1
    var rowSpan: Int = 1

    func contains(column c: Int, row r: Int) -> Bool {
        c >= column && c < column + columnSpan && r >= row && r < row + rowSpan
    }
}

struct KeypadLayout: Equatable {
    static let columns = 4
    static let rows = 5

    /// The slots, in reading order. Their sizes never change; swapping keys
    /// only changes which key sits in which slot.
    static let slots: [KeypadSlot] = [
        KeypadSlot(column: 0, row: 0), KeypadSlot(column: 1, row: 0), KeypadSlot(column: 2, row: 0), KeypadSlot(column: 3, row: 0),
        KeypadSlot(column: 0, row: 1), KeypadSlot(column: 1, row: 1), KeypadSlot(column: 2, row: 1), KeypadSlot(column: 3, row: 1),
        KeypadSlot(column: 0, row: 2), KeypadSlot(column: 1, row: 2), KeypadSlot(column: 2, row: 2), KeypadSlot(column: 3, row: 2),
        KeypadSlot(column: 0, row: 3), KeypadSlot(column: 1, row: 3), KeypadSlot(column: 2, row: 3),
        KeypadSlot(column: 3, row: 3, rowSpan: 2),
        KeypadSlot(column: 0, row: 4, columnSpan: 2), KeypadSlot(column: 2, row: 4),
    ]

    /// Each style's keys, slot by slot.
    static func defaultKeys(for style: KeypadLayoutStyle) -> [KeypadKey] {
        let top: [KeypadKey] = style == .calculator ? [.digit7, .digit8, .digit9] : [.digit1, .digit2, .digit3]
        let bottom: [KeypadKey] = style == .calculator ? [.digit1, .digit2, .digit3] : [.digit7, .digit8, .digit9]
        return [.delete, .equals, .divide, .multiply]
            + top + [.minus]
            + [.digit4, .digit5, .digit6, .plus]
            + bottom + [.enter]
            + [.digit0, .decimal]
    }

    /// Whether `keys` puts every key in exactly one slot.
    static func isValidArrangement(_ keys: [KeypadKey]) -> Bool {
        keys.count == slots.count && Set(keys) == Set(KeypadKey.allCases)
    }

    let style: KeypadLayoutStyle
    /// The key in each slot, in slot order.
    let keys: [KeypadKey]
    let cells: [KeypadCell]

    /// `arrangement` is a custom key order (see `slots`); nil or invalid uses the style's own.
    init(style: KeypadLayoutStyle, arrangement: [KeypadKey]? = nil) {
        self.style = style
        let keys = arrangement.flatMap { Self.isValidArrangement($0) ? $0 : nil } ?? Self.defaultKeys(for: style)
        self.keys = keys
        cells = zip(Self.slots, keys).map { slot, key in
            KeypadCell(key: key, column: slot.column, row: slot.row, columnSpan: slot.columnSpan, rowSpan: slot.rowSpan)
        }
    }

    var isDefaultArrangement: Bool { keys == Self.defaultKeys(for: style) }

    /// The arrangement with two keys' slots exchanged.
    func swapping(_ a: KeypadKey, _ b: KeypadKey) -> [KeypadKey] {
        guard let i = keys.firstIndex(of: a), let j = keys.firstIndex(of: b) else { return keys }
        var swapped = keys
        swapped.swapAt(i, j)
        return swapped
    }

    /// The key under a point in sensor coordinates: 0...1 on both axes, with
    /// y = 0 at the bottom edge (nearest the user), as the trackpad reports it.
    func key(atX x: Float, y: Float) -> KeypadKey? {
        guard x.isFinite, y.isFinite, (0...1).contains(x), (0...1).contains(y) else { return nil }
        let column = min(Self.columns - 1, Int(x * Float(Self.columns)))
        let row = min(Self.rows - 1, Int((1 - y) * Float(Self.rows)))
        return cells.first { $0.contains(column: column, row: row) }?.key
    }

    func cell(for key: KeypadKey) -> KeypadCell? { cells.first { $0.key == key } }
}

/// One contact as the recognizer sees it.
struct KeypadTouch: Equatable {
    let id: Int32
    let x: Float
    let y: Float
}

/// Turns contact frames into key presses. Each finger is judged on its own: it
/// types the key it landed on when it lifts quickly without sliding. A finger
/// left resting past `maximumDuration` never types, so it can steady the hand
/// while others tap.
struct KeypadTapRecognizer {
    /// Longest contact that still counts as a tap, in seconds.
    var maximumDuration: Double = 0.45
    /// Shortest contact that counts, to reject sensor bounce.
    var minimumDuration: Double = 0.012
    /// Furthest a finger may slide (normalized sensor units) and still type.
    var maximumTravel: Float = 0.06

    private struct Contact {
        let key: KeypadKey?
        let startX: Float
        let startY: Float
        let startTime: Double
        var travel: Float = 0
        var cancelled = false
    }

    private var contacts: [Int32: Contact] = [:]
    /// Contacts that are not keypad taps (part of a multi-finger gesture, say)
    /// and must lift before they are considered again.
    private var ignored: Set<Int32> = []

    init() {}

    /// Keys under fingers that are still eligible to type, for highlighting.
    var touchedKeys: Set<KeypadKey> {
        Set(contacts.values.filter { !$0.cancelled }.compactMap(\.key))
    }

    var hasContacts: Bool { !contacts.isEmpty || !ignored.isEmpty }

    /// Forget every contact.
    mutating func reset() {
        contacts.removeAll()
        ignored.removeAll()
    }

    /// Stop treating the current contacts as taps; each is ignored until it lifts.
    mutating func ignoreCurrentContacts(_ ids: [Int32]) {
        for id in ids { ignored.insert(id) }
        for id in contacts.keys { ignored.insert(id) }
        contacts.removeAll()
    }

    /// Feeds one frame of the contacts currently touching. Returns the keys
    /// typed by fingers that lifted since the previous frame, in lift order.
    mutating func update(touches: [KeypadTouch], timestamp: Double, layout: KeypadLayout) -> [KeypadKey] {
        let present = Set(touches.map(\.id))
        ignored.formIntersection(present)

        var typed: [(time: Double, key: KeypadKey)] = []
        for (id, contact) in contacts where !present.contains(id) {
            let duration = timestamp - contact.startTime
            if !contact.cancelled, let key = contact.key,
               duration >= minimumDuration, duration <= maximumDuration,
               contact.travel <= maximumTravel {
                typed.append((contact.startTime, key))
            }
            contacts[id] = nil
        }

        for touch in touches where !ignored.contains(touch.id) {
            if var contact = contacts[touch.id] {
                let dx = touch.x - contact.startX, dy = touch.y - contact.startY
                contact.travel = max(contact.travel, (dx * dx + dy * dy).squareRoot())
                if contact.travel > maximumTravel || timestamp - contact.startTime > maximumDuration {
                    contact.cancelled = true
                }
                contacts[touch.id] = contact
            } else {
                contacts[touch.id] = Contact(key: layout.key(atX: touch.x, y: touch.y),
                                             startX: touch.x, startY: touch.y, startTime: timestamp)
            }
        }

        return typed.sorted { $0.time < $1.time }.map(\.key)
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Shortcut
// ─────────────────────────────────────────────────────────────────────────────

/// One physical modifier key, left or right.
enum ModifierKey: String, CaseIterable, Codable, Hashable {
    case leftControl = "left_control", rightControl = "right_control"
    case leftOption = "left_option", rightOption = "right_option"
    case leftShift = "left_shift", rightShift = "right_shift"
    case leftCommand = "left_command", rightCommand = "right_command"

    var keyCode: UInt16 {
        switch self {
        case .leftCommand: return 0x37
        case .rightCommand: return 0x36
        case .leftShift: return 0x38
        case .rightShift: return 0x3C
        case .leftOption: return 0x3A
        case .rightOption: return 0x3D
        case .leftControl: return 0x3B
        case .rightControl: return 0x3E
        }
    }

    /// The device-dependent bit (NX_DEVICE…KEYMASK) set in an event's flags
    /// while this key is held. These tell left from right.
    var deviceMask: UInt64 {
        switch self {
        case .leftControl: return 0x0001
        case .leftShift: return 0x0002
        case .rightShift: return 0x0004
        case .leftCommand: return 0x0008
        case .rightCommand: return 0x0010
        case .leftOption: return 0x0020
        case .rightOption: return 0x0040
        case .rightControl: return 0x2000
        }
    }

    static let allDeviceMasks: UInt64 = allCases.reduce(0) { $0 | $1.deviceMask }

    var symbol: String {
        switch self {
        case .leftCommand, .rightCommand: return "⌘"
        case .leftOption, .rightOption: return "⌥"
        case .leftShift, .rightShift: return "⇧"
        case .leftControl, .rightControl: return "⌃"
        }
    }

    var isRight: Bool {
        switch self {
        case .rightCommand, .rightOption, .rightShift, .rightControl: return true
        default: return false
        }
    }

    /// "Right ⌘".
    var displayName: String { (isRight ? L("Right") : L("Left")) + " " + symbol }

    /// Display order: ⌘ ⌥ ⌃ ⇧, left before right.
    var sortOrder: Int {
        switch self {
        case .leftCommand: return 0
        case .rightCommand: return 1
        case .leftOption: return 2
        case .rightOption: return 3
        case .leftControl: return 4
        case .rightControl: return 5
        case .leftShift: return 6
        case .rightShift: return 7
        }
    }

    static func keys(inDeviceMask mask: UInt64) -> Set<ModifierKey> {
        Set(allCases.filter { mask & $0.deviceMask != 0 })
    }
}

/// What turns keypad mode on and off.
enum KeypadTrigger: Equatable, Codable {
    /// A key with modifiers (⌃⌥K), registered as a global hotkey.
    case keys(KeyboardShortcut)
    /// Modifier keys alone, side by side (Right ⌘ + Right ⌥). Fires when the
    /// chord is pressed and released with nothing else in between.
    case modifiers(Set<ModifierKey>)

    var displayString: String {
        switch self {
        case .keys(let shortcut): return shortcut.displayString
        case .modifiers(let keys):
            return keys.sorted { $0.sortOrder < $1.sortOrder }.map(\.displayName).joined(separator: " + ")
        }
    }

    var deviceMask: UInt64 {
        guard case .modifiers(let keys) = self else { return 0 }
        return keys.reduce(0) { $0 | $1.deviceMask }
    }
}

/// Recognizes a modifier-only chord from successive modifier states: the chord
/// fires when every key in it has been held together and all are then
/// released, with no other key or modifier joining in and within
/// `maximumHold`. Holding the chord and typing a key (⌘⌥V, say) never fires.
struct ModifierChordMatcher {
    let chord: UInt64
    var maximumHold: Double = 1.5
    private var armedAt: Double?
    private var spoiled = false

    init(chord: UInt64) { self.chord = chord & ModifierKey.allDeviceMasks }

    /// A non-modifier key went down: this press can no longer fire.
    mutating func keyDown() {
        armedAt = nil
        spoiled = true
    }

    /// The modifiers changed; `flags` is the event's raw flags. Returns true
    /// when the chord has just been completed.
    mutating func flagsChanged(_ flags: UInt64, time: Double) -> Bool {
        guard chord != 0 else { return false }
        let held = flags & ModifierKey.allDeviceMasks
        if held == 0 {
            defer { armedAt = nil; spoiled = false }
            if let armed = armedAt, !spoiled, time - armed <= maximumHold { return true }
            return false
        }
        if held & ~chord != 0 {
            spoiled = true
            armedAt = nil
        } else if held == chord, !spoiled, armedAt == nil {
            armedAt = time
        }
        return false
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Settings
// ─────────────────────────────────────────────────────────────────────────────

/// Where the on-screen keypad sits: fractions of the free space on a display's
/// visible area (0 = left/bottom edge, 1 = right/top edge), so it stays fully on
/// screen whatever the display's size.
struct KeypadOverlayPosition: Codable, Equatable {
    var x: Double
    var y: Double
    /// The display it was dropped on (CGDirectDisplayID); 0 = whichever has the pointer.
    var display: UInt32 = 0
}

struct TrackpadKeypadSettings: Codable, Equatable {
    /// The feature as a whole: the shortcut, menu item and gesture action do
    /// nothing while this is off.
    var enabled = false
    /// Turns keypad mode on and off. nil = no shortcut (menu or gesture only).
    var trigger: KeypadTrigger? = TrackpadKeypadSettings.defaultTrigger
    var layout: KeypadLayoutStyle = .calculator
    /// Keys the user swapped, per style (slot order, see `KeypadLayout.slots`).
    /// A style without an entry uses its own order.
    var arrangements: [KeypadLayoutStyle: [KeypadKey]] = [:]
    /// Float a picture of the keypad on screen while keypad mode is on.
    var showOverlay = true
    /// The tick on the trackpad for each key typed.
    var keyHaptic: EdgeHapticLevel = .light
    /// A rising buzz when keypad mode turns on, a falling one when it turns off.
    var toggleHaptic = true
    /// Esc on the keyboard turns keypad mode off (and is not passed on).
    var escapeTurnsOff = true
    /// Gestures with three or more fingers keep working while the keypad is on.
    var allowMultiFingerGestures = true
    /// Physical presses of the trackpad (and click-drags) are held back too.
    /// Tap-to-click is always held back while the keypad is on.
    var blockPhysicalClicks = true
    /// nil = bottom center of the display with the pointer.
    var overlayPosition: KeypadOverlayPosition? = nil
    var overlayOpacity: Double = 1.0
    /// Show a copy of the on-screen keypad on every display.
    var overlayAllDisplays = false

    static let overlayOpacityRange: ClosedRange<Double> = 0.2...1.0

    /// Right ⌘ + Right ⌥.
    static let defaultTrigger = KeypadTrigger.modifiers([.rightCommand, .rightOption])

    /// The keypad for a style, with the user's swaps.
    func keypadLayout(for style: KeypadLayoutStyle) -> KeypadLayout {
        KeypadLayout(style: style, arrangement: arrangements[style])
    }

    /// The keypad in use.
    var currentLayout: KeypadLayout { keypadLayout(for: layout) }

    static func normalized(_ s: TrackpadKeypadSettings) -> TrackpadKeypadSettings {
        var s = s
        s.arrangements = s.arrangements.filter { style, keys in
            KeypadLayout.isValidArrangement(keys) && keys != KeypadLayout.defaultKeys(for: style)
        }
        if case .modifiers(let keys)? = s.trigger, keys.isEmpty { s.trigger = nil }
        s.overlayOpacity = s.overlayOpacity.isFinite
            ? min(max(s.overlayOpacity, overlayOpacityRange.lowerBound), overlayOpacityRange.upperBound) : 1.0
        if var position = s.overlayPosition {
            if position.x.isFinite && position.y.isFinite {
                position.x = min(max(position.x, 0), 1)
                position.y = min(max(position.y, 0), 1)
                s.overlayPosition = position
            } else {
                s.overlayPosition = nil
            }
        }
        return s
    }
}
