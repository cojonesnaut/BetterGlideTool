import SwiftUI
import AppKit

/// Records the Trackpad Keypad shortcut: either a key combination (⌃⌥K) or
/// modifier keys alone, left and right told apart (Right ⌘ + Right ⌥). A
/// modifier chord is captured when every held modifier is released, so hold
/// all the keys, then let go.
struct KeypadShortcutRecorder: View {
    @Binding var trigger: KeypadTrigger?
    @StateObject private var recorder = KeypadShortcutCapture()

    var body: some View {
        HStack(spacing: 8) {
            Text(displayText)
                .font(.system(.body, design: .monospaced))
                .lineLimit(1)
                .frame(minWidth: 170, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(recorder.isRecording ? Color.accentColor.opacity(0.15) : Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(recorder.isRecording ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: 1)
                )

            Button(recorder.isRecording ? L("Stop") : L("Record")) {
                if recorder.isRecording { recorder.stop() } else { recorder.start { trigger = $0 } }
            }

            if trigger != nil && !recorder.isRecording {
                Button(L("Clear")) { trigger = nil }
            }
        }
        .onDisappear { recorder.stop() }
    }

    private var displayText: String {
        if recorder.isRecording {
            return recorder.held.isEmpty
                ? L("Press keys…")
                : KeypadTrigger.modifiers(recorder.held).displayString
        }
        return trigger?.displayString ?? L("Not set")
    }
}

/// The listening half of the recorder. A session event tap sees every key —
/// including combinations another app or the menu bar app has registered —
/// and swallows them while recording, so trying a shortcut triggers nothing.
final class KeypadShortcutCapture: ObservableObject {
    @Published private(set) var isRecording = false
    /// Modifiers currently held, for the live readout.
    @Published private(set) var held: Set<ModifierKey> = []

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var localMonitor: Any?
    private var peak: UInt64 = 0
    private var onCapture: ((KeypadTrigger) -> Void)?

    func start(onCapture: @escaping (KeypadTrigger) -> Void) {
        stop()
        self.onCapture = onCapture
        peak = 0
        held = []
        isRecording = true
        // The current shortcut must not toggle keypad mode while a new one is tried.
        TrackpadKeypad.shared.setShortcutPaused(true)

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        let me = Unmanaged.passUnretained(self).toOpaque()
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: mask,
                                callback: { _, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            let capture = Unmanaged<KeypadShortcutCapture>.fromOpaque(info).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = capture.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            capture.handle(type: type, keyCode: UInt16(event.getIntegerValueField(.keyboardEventKeycode)),
                           flags: event.flags.rawValue)
            return nil
        }, userInfo: me)

        if let tap {
            source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
        } else {
            // No tap (permission missing): still record what reaches this window.
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
                let flags = event.cgEvent?.flags.rawValue ?? UInt64(event.modifierFlags.rawValue)
                self?.handle(type: event.type == .keyDown ? .keyDown : .flagsChanged,
                             keyCode: event.keyCode, flags: flags)
                return nil
            }
        }
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        let wasRecording = isRecording
        tap = nil
        source = nil
        localMonitor = nil
        onCapture = nil
        isRecording = false
        held = []
        if wasRecording { TrackpadKeypad.shared.setShortcutPaused(false) }
    }

    private func handle(type: CGEventType, keyCode: UInt16, flags: UInt64) {
        guard isRecording else { return }
        let device = flags & ModifierKey.allDeviceMasks
        switch type {
        case .flagsChanged:
            peak |= device
            held = ModifierKey.keys(inDeviceMask: device)
            if device == 0 && peak != 0 {
                finish(.modifiers(ModifierKey.keys(inDeviceMask: peak)))
            }
        case .keyDown:
            let cg = CGEventFlags(rawValue: flags)
            let plain = !cg.contains(.maskCommand) && !cg.contains(.maskControl)
                && !cg.contains(.maskAlternate) && !cg.contains(.maskShift)
            if keyCode == 53 && plain { stop(); return }   // Esc cancels
            finish(.keys(KeyboardShortcut(keyCode: keyCode,
                                          command: cg.contains(.maskCommand), shift: cg.contains(.maskShift),
                                          control: cg.contains(.maskControl), option: cg.contains(.maskAlternate))))
        default:
            break
        }
    }

    private func finish(_ trigger: KeypadTrigger) {
        let deliver = onCapture
        stop()
        deliver?(trigger)
    }
}
