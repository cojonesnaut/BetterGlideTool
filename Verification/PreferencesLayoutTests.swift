import Cocoa
import SwiftUI

/// Guards against a page making the Preferences window's content taller than
/// the window. With `.contentMinSize` resizability, a page whose ideal height
/// is too large pushes the whole window — sidebar included — up under the
/// title bar. In 3.2.0 the Edge Controls header sat outside its scroll view
/// and did exactly that (fitting height 1,552 pt against 572 pt elsewhere).
///
/// Every page must ask for no more height than the Tuning page, which has the
/// same picker-over-scroll-view layout, at both the minimum and a typical size.
@MainActor
func verifyPreferencesLayout() {
    // `.prohibited`: the measuring windows are never shown, and the test process
    // must never get a Dock tile. `.accessory` left an "exec" tile behind per run.
    NSApplication.shared.setActivationPolicy(.prohibited)
    let navigator = PreferencesNavigator.shared
    let originalTab = navigator.tab
    let originalPage = UserDefaults.standard.string(forKey: "edgeControlsPage")
    let originalKeypadPage = UserDefaults.standard.string(forKey: "keypadPage")
    defer {
        if let originalKeypadPage { UserDefaults.standard.set(originalKeypadPage, forKey: "keypadPage") }
        else { UserDefaults.standard.removeObject(forKey: "keypadPage") }
        navigator.tab = originalTab
        if let originalPage { UserDefaults.standard.set(originalPage, forKey: "edgeControlsPage") }
        else { UserDefaults.standard.removeObject(forKey: "edgeControlsPage") }
    }

    func fittingHeight(_ tab: PrefsTab, page: String? = nil, size: NSSize) -> CGFloat {
        navigator.tab = tab
        if let page { UserDefaults.standard.set(page, forKey: tab == .keypad ? "keypadPage" : "edgeControlsPage") }
        let controller = NSHostingController(rootView: PreferencesWindow()
            .environmentObject(PreferencesStore.shared)
            .environmentObject(EngineBridge.shared)
            .environment(\.preferencesManagesActivationPolicy, false))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.contentViewController = controller
        window.setContentSize(size)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        let height = controller.view.fittingSize.height
        window.contentViewController = nil
        return height
    }

    let edgePages = ["Edges", "Corners", "While Sliding", "Feedback"]
    for size in [NSSize(width: 760, height: 520), NSSize(width: 1467, height: 941)] {
        let reference = fittingHeight(.tuning, size: size)
        for tab in [PrefsTab.gestures, .keypad, .inputMonitoring, .keyboard, .general, .permissions, .configuration, .about] {
            let height = fittingHeight(tab, size: size)
            precondition(height <= reference + 1,
                         "\(tab) asks for \(height) pt at \(size), more than Tuning's \(reference) pt")
        }
        for page in edgePages {
            let height = fittingHeight(.edgeControls, page: page, size: size)
            precondition(height <= reference + 1,
                         "Edge Controls › \(page) asks for \(height) pt at \(size), more than Tuning's \(reference) pt — "
                         + "something outside its scroll view is stretching the window")
        }
    }
    // Keypad's categories only show while the feature is on. Switch it on in
    // the store alone (the scratch config run.sh points at), then restore it.
    precondition(ProcessInfo.processInfo.environment["BETTERGLIDETOOL_CONFIG_PATH"] == GlideConfigStore.shared.configURL.path,
                 "the layout checks change a setting, so they must run against the scratch config")
    let store = PreferencesStore.shared
    let keypadWasEnabled = store.trackpadKeypad.enabled
    store.updateTrackpadKeypad { $0.enabled = true }
    defer { store.updateTrackpadKeypad { $0.enabled = keypadWasEnabled } }
    for size in [NSSize(width: 760, height: 520), NSSize(width: 1467, height: 941)] {
        let reference = fittingHeight(.tuning, size: size)
        for page in ["General", "Layout", "Haptics"] {
            let height = fittingHeight(.keypad, page: page, size: size)
            precondition(height <= reference + 1,
                         "Keypad › \(page) asks for \(height) pt at \(size), more than Tuning's \(reference) pt")
        }
    }
    print("PASS: every Preferences page, and every Edge Controls and Keypad category, fits the window like Tuning at 760×520 and 1467×941")
}
