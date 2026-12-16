import Cocoa
import Combine
import IOKit

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - TrackpadKeypad
//
// Keypad mode turns the trackpad into a numeric keypad. While it is on:
//
//  • one- and two-finger contact frames from the trackpad bridge are taken
//    here and never reach gestures, Edge Controls or TipTaps;
//  • a finger that taps a key types it, on lift;
//  • pointer movement, clicks, scrolling and native gestures that come from a
//    trackpad are swallowed. Everything else — Magic Mouse, other mice, the
//    keyboard and synthetic events — passes untouched.
//
// Only the trackpad can type: the bridge that feeds `consume` opens the
// default multitouch device and refuses mice (see GlideMultitouchBridge.c), and
// Magic Mouse frames arrive through MagicMouseInput, which never calls in here.
// ─────────────────────────────────────────────────────────────────────────────

final class TrackpadKeypad: ObservableObject {
    static let shared = TrackpadKeypad()

    /// `eventSourceUserData` on the key events the keypad posts.
    static let syntheticTag: Int64 = 0x4247_4B45_5950   // 'BGKEYP'

    // MARK: Published state (main thread only)

    @Published private(set) var isActive = false
    @Published private(set) var settings = TrackpadKeypadSettings()
    /// Keys under fingers that can still type, for the overlay.
    @Published private(set) var touchedKeys: Set<KeypadKey> = []
    /// The most recently typed key, and a counter that changes with every press
    /// so the same key typed twice flashes twice.
    @Published private(set) var lastTyped: KeypadKey?
    @Published private(set) var typedCount = 0
    /// Contacts on the keypad, in sensor coordinates (y = 0 at the bottom).
    @Published private(set) var contactPoints: [CGPoint] = []

    var layout: KeypadLayout { settings.currentLayout }

    // MARK: Multitouch-thread state (guarded by `lock`)

    private let lock = NSLock()
    private var _active = false
    private var _recognizer = KeypadTapRecognizer()
    private var _layout = KeypadLayout(style: .calculator)
    private var _keyHaptic: HapticPattern = .softTick
    private var _allowMultiFinger = true
    private var _hasContacts = false
    /// Fingers touching right now, and when one last lifted (system uptime), to
    /// tell a physical press from tap-to-click (see `isPhysicalPress`).
    private var _contactCount = 0
    private var _lastLiftUptime: Double = 0
    private var _blockPhysicalClicks = true
    /// A physical press was let through; its drags pass until the button is up.
    private var _physicalButtonDown = false
    private var _lastPublish: Double = 0

    // MARK: Main-thread plumbing

    private lazy var keySource = CGEventSource(stateID: .privateState)
    private let identity = MouseEventIdentity()
    private var trackpadSenders: [UInt64: Bool] = [:]
    private var blockTap: CFMachPort?
    private var blockSource: CFRunLoopSource?
    private var escapeTap: CFMachPort?
    private var escapeSource: CFRunLoopSource?
    private var overlay: KeypadOverlayController?
    private var systemObservers: [NSObjectProtocol] = []
    private var modifierMonitors: [Any] = []

    private init() {}

    // MARK: - Settings

    /// Picks up the saved settings. Safe in both processes; only the menu bar
    /// app installs monitors or changes keypad mode.
    func applySettings() {
        let s = Settings.shared.trackpadKeypad
        if settings != s { settings = s }
        lock.lock()
        _layout = s.currentLayout
        _keyHaptic = s.keyHaptic.pattern(attenuated: false)
        _allowMultiFinger = s.allowMultiFingerGestures
        _blockPhysicalClicks = s.blockPhysicalClicks
        lock.unlock()

        guard !AppMode.isSettings else { return }
        if !s.enabled && isActive { setActive(false) }
        if isActive {
            // Options can change while the keypad is on.
            if s.showOverlay { showOverlay() } else { hideOverlay() }
            if s.escapeTurnsOff { installEscapeTap() } else { removeEscapeTap() }
        }
        updateModifierShortcutMonitor()
        MainActor.assumeIsolated { HotkeyManager.shared.reload() }
    }

    /// Settings process: the menu bar app's keypad state, from the live status stream.
    func applyRemote(active: Bool) {
        guard AppMode.isSettings, isActive != active else { return }
        isActive = active
    }

    // MARK: - On / off

    func toggle() { setActive(!isActive) }

    /// Turns keypad mode on or off. Does nothing while the feature is disabled,
    /// or while the gesture engine (and so the trackpad bridge) is stopped.
    func setActive(_ on: Bool) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.setActive(on) }
            return
        }
        guard !AppMode.isSettings else {
            _ = AppMode.tellMenuBarApp(.setKeypadActive(on))
            return
        }
        guard on != isActive else { return }
        if on {
            guard settings.enabled else { NSSound.beep(); return }
            guard GestureEngine.shared.isRunning, MultitouchBridge.shared.isRunning else {
                AppLogger.debug("[Keypad] Gesture engine is not running — keypad mode unavailable")
                NSSound.beep()
                return
            }
        }

        lock.lock()
        _active = on
        _recognizer.reset()
        _hasContacts = false
        _contactCount = 0
        _physicalButtonDown = false
        lock.unlock()

        isActive = on
        touchedKeys = []
        contactPoints = []
        lastTyped = nil
        MultitouchBridge.shared.updateMinimumContactCount()

        if on {
            installBlockTap()
            if settings.escapeTurnsOff { installEscapeTap() }
            if settings.showOverlay { showOverlay() }
            observeSystemEvents()
            if settings.toggleHaptic { HapticEngine.shared.play(.rising) }
            AppLogger.debug("[Keypad] On")
        } else {
            removeBlockTap()
            removeEscapeTap()
            hideOverlay()
            stopObservingSystemEvents()
            if settings.toggleHaptic { HapticEngine.shared.play(.falling) }
            AppLogger.debug("[Keypad] Off")
        }
    }

    /// Whether the multitouch bridge must deliver single contacts.
    var needsSparseFrames: Bool {
        lock.lock(); defer { lock.unlock() }
        return _active
    }

    // MARK: - Contact frames (multitouch thread)

    /// Takes a trackpad frame while keypad mode is on. Returns true when the
    /// frame belongs to the keypad and must not reach any other recognizer;
    /// false when keypad mode is off, or for a three-plus-finger frame that is
    /// left to the gesture engine.
    func consume(_ points: UnsafePointer<GLDTouchPoint>?, count: Int32, timestamp: Double) -> Bool {
        lock.lock()
        guard _active else { lock.unlock(); return false }

        var touches: [KeypadTouch] = []
        if let points, count > 0 {
            touches.reserveCapacity(Int(count))
            for index in 0..<Int(count) {
                let point = points[index]
                guard point.state >= 3 && point.state <= 4 else { continue }
                touches.append(KeypadTouch(id: point.identifier, x: point.x, y: point.y))
            }
        }

        if touches.count < _contactCount { _lastLiftUptime = ProcessInfo.processInfo.systemUptime }
        _contactCount = touches.count

        if _allowMultiFinger && touches.count >= 3 {
            // A gesture, not typing: these fingers never type, even one by one
            // as they lift.
            _recognizer.ignoreCurrentContacts(touches.map(\.id))
            _hasContacts = true
            lock.unlock()
            publish(touched: [], points: [], typed: [])
            return false
        }

        let typed = _recognizer.update(touches: touches, timestamp: timestamp, layout: _layout)
        let touched = _recognizer.touchedKeys
        _hasContacts = _recognizer.hasContacts
        let keyHaptic = _keyHaptic
        let due = !typed.isEmpty || touches.isEmpty || timestamp - _lastPublish >= 1.0 / 60.0
        if due { _lastPublish = timestamp }
        lock.unlock()

        for key in typed { post(key) }
        if !typed.isEmpty { HapticEngine.shared.play(keyHaptic) }
        if due {
            publish(touched: touched,
                    points: touches.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) },
                    typed: typed)
        }
        return true
    }

    private func publish(touched: Set<KeypadKey>, points: [CGPoint], typed: [KeypadKey]) {
        DispatchQueue.main.async { [self] in
            guard isActive else { return }
            if touchedKeys != touched { touchedKeys = touched }
            if contactPoints != points { contactPoints = points }
            if let last = typed.last {
                lastTyped = last
                typedCount &+= typed.count
            }
        }
    }

    private func post(_ key: KeypadKey) {
        guard let source = keySource,
              let down = CGEvent(keyboardEventSource: source, virtualKey: key.keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key.keyCode, keyDown: false) else { return }
        let flags: CGEventFlags = key.isKeypadKey ? .maskNumericPad : []
        for event in [down, up] {
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticTag)
            event.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Blocking trackpad input

    private func installBlockTap() {
        guard blockTap == nil else { return }
        let types: [CGEventType] = [.mouseMoved, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                    .otherMouseDown, .otherMouseUp, .leftMouseDragged, .rightMouseDragged,
                                    .otherMouseDragged, .scrollWheel]
        var mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        // Native gestures: rotate, begin/end gesture, gesture, magnify, swipe,
        // smart magnify and pressure.
        for raw in [18, 19, 20, 29, 30, 31, 32, 34] as [UInt64] { mask |= 1 << raw }
        mask |= UInt64(NSEvent.EventTypeMask.gesture.rawValue) | UInt64(NSEvent.EventTypeMask.pressure.rawValue)

        blockTap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, _ in
                let keypad = TrackpadKeypad.shared
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if keypad.isActive, let tap = keypad.blockTap { CGEvent.tapEnable(tap: tap, enable: true) }
                    return Unmanaged.passUnretained(event)
                }
                return keypad.shouldBlock(event, type: type) ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: nil)

        guard let tap = blockTap else {
            AppLogger.debug("[Keypad] Couldn't create the input-blocking tap")
            return
        }
        blockSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), blockSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func removeBlockTap() {
        if let tap = blockTap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source = blockSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap = blockTap { CFMachPortInvalidate(tap) }
        blockTap = nil
        blockSource = nil
        trackpadSenders.removeAll()
    }

    /// Runs on the main run loop, for every pointer, scroll and gesture event
    /// while keypad mode is on.
    private func shouldBlock(_ event: CGEvent, type: CGEventType) -> Bool {
        // A button release always passes, so a press made before keypad mode
        // came on can never be left stuck down.
        if type == .leftMouseUp || type == .rightMouseUp || type == .otherMouseUp {
            lock.lock(); _physicalButtonDown = false; lock.unlock()
            return false
        }
        let marker = event.getIntegerValueField(.eventSourceUserData)
        if marker == SyntheticMouseInput.tag || marker == CursorDriver.syntheticMarker { return false }
        let fromTrackpad: Bool
        if let sender = identity.senderID(for: event) {
            fromTrackpad = isTrackpad(sender: sender)
        } else {
            // No sender to go by: hold it back only while a finger is on the trackpad.
            lock.lock(); fromTrackpad = _hasContacts; lock.unlock()
        }
        guard fromTrackpad else { return false }

        lock.lock(); defer { lock.unlock() }
        guard !_blockPhysicalClicks else { return true }
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            guard Self.isPhysicalPress(contacts: _contactCount, lastLift: _lastLiftUptime,
                                       now: ProcessInfo.processInfo.systemUptime) else { return true }
            // A real click: let it and its drag through, and make sure the
            // pressing finger doesn't also type its key when it lifts.
            _physicalButtonDown = true
            _recognizer.ignoreCurrentContacts([])
            return false
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return !_physicalButtonDown
        default:
            return true
        }
    }

    /// A trackpad button-down is a physical press when a finger is still on the
    /// surface and none has just lifted. Tap-to-click arrives as the tapping
    /// finger lifts, so a lift within `tapToClickWindow` marks it as one.
    static let tapToClickWindow: Double = 0.15
    static func isPhysicalPress(contacts: Int, lastLift: Double, now: Double) -> Bool {
        contacts > 0 && now - lastLift > tapToClickWindow
    }

    private func isTrackpad(sender: UInt64) -> Bool {
        if let known = trackpadSenders[sender] { return known }
        var result = false
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(sender))
        if service != 0 {
            defer { IOObjectRelease(service) }
            let product = IORegistryEntrySearchCFProperty(
                service, kIOServicePlane, "Product" as CFString, kCFAllocatorDefault,
                IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? String
            result = product?.localizedCaseInsensitiveContains("trackpad") == true
        }
        if trackpadSenders.count >= 32 { trackpadSenders.removeAll() }
        trackpadSenders[sender] = result
        return result
    }

    // MARK: - Esc

    private func installEscapeTap() {
        guard escapeTap == nil else { return }
        escapeTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
            callback: { _, type, event, _ in
                let keypad = TrackpadKeypad.shared
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if keypad.isActive, let tap = keypad.escapeTap { CGEvent.tapEnable(tap: tap, enable: true) }
                    return Unmanaged.passUnretained(event)
                }
                let modifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
                guard type == .keyDown,
                      event.getIntegerValueField(.keyboardEventKeycode) == 53,
                      event.flags.intersection(modifiers).isEmpty,
                      event.getIntegerValueField(.eventSourceUserData) != TrackpadKeypad.syntheticTag
                else { return Unmanaged.passUnretained(event) }
                DispatchQueue.main.async { keypad.setActive(false) }
                return nil
            },
            userInfo: nil)
        guard let tap = escapeTap else { return }
        escapeSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), escapeSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func removeEscapeTap() {
        if let tap = escapeTap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source = escapeSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap = escapeTap { CFMachPortInvalidate(tap) }
        escapeTap = nil
        escapeSource = nil
    }

    /// Backstop: macOS can take a tap away without telling anyone.
    func checkHealth() {
        guard isActive else { return }
        if let tap = blockTap, !CFMachPortIsValid(tap) { removeBlockTap(); installBlockTap() }
        if let tap = blockTap, !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
        if let tap = escapeTap, !CFMachPortIsValid(tap) { removeEscapeTap(); installEscapeTap() }
    }

    // MARK: - Overlay

    private func showOverlay() {
        if overlay == nil {
            let controller = KeypadOverlayController()
            controller.onMoved = { position in
                // Dragged to a new place: remember it (and tell Settings).
                MainActor.assumeIsolated {
                    PreferencesStore.shared.updateTrackpadKeypad { $0.overlayPosition = position }
                }
            }
            overlay = controller
        }
        overlay?.show(settings: settings)
    }

    private func hideOverlay() {
        overlay?.hide()
    }

    // MARK: - Turning off on its own

    private func observeSystemEvents() {
        guard systemObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            systemObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.setActive(false)
            })
        }
    }

    private func stopObservingSystemEvents() {
        let center = NSWorkspace.shared.notificationCenter
        systemObservers.forEach { center.removeObserver($0) }
        systemObservers.removeAll()
    }

    // MARK: - Modifier chord shortcut
    //
    // A shortcut made only of modifier keys (Right ⌘ + Right ⌥) can't be a
    // Carbon hotkey, and Carbon can't tell left from right anyway. It is
    // watched here instead, from the device-dependent flag bits.

    /// Settings is recording a new shortcut: the current one must not fire.
    private(set) var shortcutPaused = false
    private var chordMatcher: ModifierChordMatcher?

    /// Settings process → menu bar app, while its shortcut recorder listens.
    func setShortcutPaused(_ paused: Bool) {
        guard Thread.isMainThread else { DispatchQueue.main.async { self.setShortcutPaused(paused) }; return }
        if AppMode.isSettings {
            _ = AppMode.tellMenuBarApp(.setKeypadShortcutRecording(paused))
            return
        }
        shortcutPaused = paused
        if let chord = chordMatcher?.chord { chordMatcher = ModifierChordMatcher(chord: chord) }
    }

    /// From the hotkey or the chord: ignored while Settings records a shortcut.
    func shortcutPressed() {
        guard !shortcutPaused else { return }
        toggle()
    }

    private func updateModifierShortcutMonitor() {
        modifierMonitors.forEach { NSEvent.removeMonitor($0) }
        modifierMonitors.removeAll()
        chordMatcher = nil
        guard settings.enabled, let trigger = settings.trigger, case .modifiers = trigger else { return }
        chordMatcher = ModifierChordMatcher(chord: trigger.deviceMask)
        let handler: (NSEvent) -> Void = { [weak self] event in self?.handleChordEvent(event) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown], handler: handler) {
            modifierMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown], handler: { event in
            handler(event)
            return event
        }) {
            modifierMonitors.append(local)
        }
    }

    private func handleChordEvent(_ event: NSEvent) {
        guard chordMatcher != nil else { return }
        if event.type == .keyDown {
            chordMatcher?.keyDown()
            return
        }
        // The CGEvent's flags carry the left/right device bits.
        let flags = event.cgEvent?.flags.rawValue ?? UInt64(event.modifierFlags.rawValue)
        if chordMatcher?.flagsChanged(flags, time: event.timestamp) == true {
            shortcutPressed()
        }
    }
}
