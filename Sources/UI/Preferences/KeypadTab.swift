import SwiftUI

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - KeypadTab
//
// Trackpad ▸ Keypad: turns the trackpad into a numeric keypad on demand.
// Laid out like Edge Controls: categories along the top, then cards.
// ─────────────────────────────────────────────────────────────────────────────

struct KeypadTab: View {
    @EnvironmentObject var store: PreferencesStore
    @ObservedObject private var keypad = TrackpadKeypad.shared

    /// Categories along the top, as on Edge Controls.
    enum Page: String, CaseIterable, Identifiable {
        case layout = "Layout", general = "General", haptics = "Haptics"
        var id: String { rawValue }
    }
    @AppStorage("keypadPage") private var page: Page = .layout
    /// The first key picked for a swap.
    @State private var selectedKey: KeypadKey?

    private var settings: TrackpadKeypadSettings { store.trackpadKeypad }

    var body: some View {
        // Only the category picker sits outside the scroll view, as on Edge
        // Controls; anything taller up here can stretch the whole window.
        VStack(spacing: 0) {
            if settings.enabled {
                GlassSegmentedPicker("Keypad category", selection: $page,
                                     options: Page.allCases.map { ($0, L($0.rawValue)) }, fillsWidth: true)
                .padding(.horizontal)
                .padding(.vertical, 10)
                Divider()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    headerCard

                    if settings.enabled {
                        switch page {
                        case .layout:
                            turnOnCard
                            layoutCard
                        case .general:
                            whileOnCard
                            overlayCard
                        case .haptics:
                            hapticsCard
                        }

                        HStack {
                            Spacer()
                            Button("Reset Keypad to Defaults") {
                                withAnimation { store.resetTrackpadKeypad() }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding()
            }
        }
        .animation(.easeInOut(duration: 0.2), value: settings.enabled)
        .liveStatus()   // whether keypad mode is on comes from the menu bar app
    }

    // MARK: - Header

    private var headerCard: some View {
        EdgeCard {
            HStack(alignment: .top, spacing: 12) {
                EdgeIconTile(systemName: "circle.grid.3x3.fill", tint: keypad.isActive ? .green : .primary)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Trackpad Keypad")
                        .font(.headline)
                    Text("Turn the trackpad into a numeric keypad. Tap a key with one finger to type it; the pointer stays put until you turn the keypad off.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(3)
                }
                Spacer(minLength: 12)
                Toggle("", isOn: binding(\.enabled))
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
            .padding(14)
        }
    }

    // MARK: - Layout

    private var turnOnCard: some View {
        EdgeSection(title: L("Turning It On"), icon: "power") {
            VStack(spacing: 0) {
                EdgeRow(icon: keypad.isActive ? "circle.grid.3x3.fill" : "circle.grid.3x3",
                        title: L("Keypad Mode"),
                        subtitle: keypad.isActive
                            ? L("On. Tap keys on the trackpad; press Esc or the shortcut to stop.")
                            : L("Off. The trackpad works normally."),
                        isActive: keypad.isActive) {
                    Button(keypad.isActive ? L("Turn Off") : L("Preview Overlay")) {
                        keypad.setActive(!keypad.isActive)
                    }
                    .buttonStyle(.bordered)
                }
                EdgeRowDivider()
                EdgeRow(icon: "keyboard", title: L("Shortcut"),
                        subtitle: L("Turns keypad mode on or off. Modifier keys alone, such as Right ⌘ + Right ⌥, work when pressed together and released with nothing else typed; left and right keys are told apart.")) {
                    KeypadShortcutRecorder(trigger: Binding(
                        get: { settings.trigger },
                        set: { value in store.updateTrackpadKeypad { $0.trigger = value } }
                    ))
                }
                EdgeRowDivider()
                EdgeFootnote("You can also use the menu bar menu, or assign **Turn Trackpad Keypad On/Off** to a gesture or keyboard shortcut on the Gestures page.")
            }
        }
    }

    // MARK: - General

    private var whileOnCard: some View {
        EdgeSection(title: L("While the Keypad Is On"), icon: "slider.horizontal.3") {
            VStack(spacing: 0) {
                EdgeToggleRow(title: L("Show Keypad on Screen"),
                              subtitle: L("A picture of the keypad near the bottom of the screen, with the keys under your fingers lit."),
                              isOn: binding(\.showOverlay))
                EdgeRowDivider()
                EdgeToggleRow(title: L("Esc Turns the Keypad Off"),
                              subtitle: L("Pressing Esc on the keyboard turns keypad mode off instead of reaching the app."),
                              isOn: binding(\.escapeTurnsOff))
                EdgeRowDivider()
                EdgeToggleRow(title: L("Keep Three-Finger Gestures"),
                              subtitle: L("Gestures with three or more fingers keep working, so a gesture can turn the keypad back off."),
                              isOn: binding(\.allowMultiFingerGestures))
                EdgeRowDivider()
                EdgeToggleRow(title: L("Block Physical Clicks"),
                              subtitle: settings.blockPhysicalClicks
                                ? L("Pressing the trackpad down, and click-dragging, do nothing while the keypad is on. Tap to click is always off.")
                                : L("Pressing the trackpad down clicks and click-drags as usual; that press doesn't type. Tap to click stays off."),
                              isOn: binding(\.blockPhysicalClicks))
                EdgeRowDivider()
                EdgeFootnote("Only the trackpad types. Its pointer, clicks and scrolling are paused while the keypad is on; a Magic Mouse or any other mouse keeps working as usual.")
            }
        }
    }

    private var overlayCard: some View {
        EdgeSection(title: L("On-Screen Keypad"), icon: "rectangle.on.rectangle") {
            VStack(spacing: 0) {
                EdgeRow(icon: "arrow.up.and.down.and.arrow.left.and.right", title: L("Position"),
                        subtitle: settings.overlayPosition == nil
                            ? L("Bottom center. Drag the keypad with a mouse to move it; it remembers where you leave it.")
                            : L("Where you left it. Drag the keypad with a mouse to move it again."),
                        isHighlighted: false) {
                    Button(L("Reset to Bottom Center")) {
                        store.updateTrackpadKeypad { $0.overlayPosition = nil }
                    }
                    .buttonStyle(.bordered)
                    .disabled(settings.overlayPosition == nil)
                }
                EdgeFootnote("While it would cover the text field you're typing in, the keypad moves to the other half of the screen, then comes back.")
                EdgeRowDivider()
                EdgeSliderRow(title: L("Opacity"),
                              subtitle: L("How solid the on-screen keypad looks."),
                              value: binding(\.overlayOpacity),
                              range: TrackpadKeypadSettings.overlayOpacityRange,
                              step: 0.05,
                              readout: "\(Int((settings.overlayOpacity * 100).rounded()))%")
                EdgeRowDivider()
                EdgeToggleRow(title: L("Show on All Displays"),
                              subtitle: L("A copy of the keypad on every connected display. Only the main one can be dragged."),
                              isOn: binding(\.overlayAllDisplays))
            }
            .disabled(!settings.showOverlay)
            .opacity(settings.showOverlay ? 1 : 0.5)
        }
    }

    private var layoutCard: some View {
        let layout = settings.currentLayout
        return EdgeSection(title: L("Layout"), icon: "square.grid.3x3") {
            VStack(alignment: .leading, spacing: 12) {
                GlassSegmentedPicker("Digits", selection: Binding(
                    get: { settings.layout },
                    set: { style in
                        selectedKey = nil
                        store.updateTrackpadKeypad { $0.layout = style }
                    }
                ), options: [(KeypadLayoutStyle.phone, L("Phone")), (.calculator, L("Calculator"))], fillsWidth: true)

                Text("Select two keys to swap them. Slots keep their size, and Phone and Calculator each remember their own arrangement.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                KeypadGridView(layout: layout,
                               touchedKeys: keypad.isActive ? keypad.touchedKeys : [],
                               selectedKey: selectedKey,
                               onTapKey: { key in tapped(key, in: layout) },
                               spacing: 6,
                               fontSize: 19)
                    .aspectRatio(KeypadOverlayController.trackpadAspectRatio, contentMode: .fit)
                    .frame(maxWidth: 440)
                    .frame(maxWidth: .infinity)

                Text("⌫ deletes and ↵ is Enter. Digits and operators are sent as numeric-keypad keys. The keypad fills the whole trackpad.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
        }
    }

    /// First click picks a key, a second swaps the two; the same key again lets go.
    private func tapped(_ key: KeypadKey, in layout: KeypadLayout) {
        guard let first = selectedKey else { selectedKey = key; return }
        selectedKey = nil
        guard first != key else { return }
        let swapped = layout.swapping(first, key)
        store.updateTrackpadKeypad { $0.arrangements[layout.style] = swapped }
    }

    // MARK: - Haptics

    private var hapticsCard: some View {
        EdgeSection(title: L("Haptics"), icon: "waveform") {
            VStack(spacing: 0) {
                EdgeRow(icon: "hand.tap", title: L("Key Taps"),
                        subtitle: L("The tick on the trackpad for each key typed.")) {
                    Picker("Key Taps", selection: binding(\.keyHaptic)) {
                        ForEach(EdgeHapticLevel.allCases) { level in
                            Text(level.displayName).tag(level)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 130)
                }
                EdgeRowDivider()
                EdgeToggleRow(title: L("Turning On and Off"),
                              subtitle: L("A rising buzz when keypad mode turns on, a falling one when it turns off."),
                              isOn: binding(\.toggleHaptic))
                EdgeRowDivider()
                EdgeFootnote("Haptics need a Force Touch trackpad, and follow **General → Haptic Feedback**.")
            }
        }
    }

    // MARK: - Helpers

    private func binding<Value>(_ keyPath: WritableKeyPath<TrackpadKeypadSettings, Value>) -> Binding<Value> {
        Binding(
            get: { store.trackpadKeypad[keyPath: keyPath] },
            set: { value in store.updateTrackpadKeypad { $0[keyPath: keyPath] = value } }
        )
    }
}
