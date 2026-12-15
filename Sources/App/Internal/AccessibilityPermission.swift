import AppKit
import ApplicationServices

/// macOS remains the authority. A previous user choice never substitutes for a
/// fresh trust check, and automatic launch prompts are shown at most once.
enum AccessibilityPermission {
    private static let requestedKey = "accessibilityPromptRequested"
    static var isGranted: Bool {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false] as CFDictionary)
    }
    static func shouldAutomaticallyRequest(granted: Bool, previouslyRequested: Bool) -> Bool {
        !granted && !previouslyRequested
    }
    static func requestAutomaticallyIfNeeded() {
        guard shouldAutomaticallyRequest(granted: isGranted, previouslyRequested: UserDefaults.standard.bool(forKey: requestedKey)) else { return }
        request()
    }
    static func request() {
        guard !isGranted else { return }
        UserDefaults.standard.set(true, forKey: requestedKey)
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    /// For every "Grant Accessibility" button: the user asked, so always ask
    /// macOS (not just the first time ever), show the app in Finder, and open
    /// the settings page.
    ///
    /// Up to macOS 27.2, asking put BetterGlideTool in the list (switched off)
    /// and macOS showed its own alert. macOS 27.3 does neither, and the page,
    /// now "System & App Protection Override", only takes apps added with its
    /// + button. The Finder window has the app selected, ready to drag into the
    /// list or to find in the + dialog.
    static func requestAndOpenSettings() {
        request()
        if !isGranted {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        }
        openSettings()
    }

    static func openSettings() {
        openPrivacySettings("Privacy_Accessibility")
    }

    /// Opens a page of System Settings › Privacy & Security, e.g.
    /// `Privacy_Accessibility` (titled "System & App Protection Override" on
    /// macOS 27.3) or `Privacy_Automation`. Tries the System Settings link
    /// first, then the older System Preferences one, which macOS still maps.
    static func openPrivacySettings(_ anchor: String) {
        let links = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(anchor)",
            "x-apple.systempreferences:com.apple.preference.security?\(anchor)",
        ]
        for link in links {
            if let url = URL(string: link), NSWorkspace.shared.open(url) { return }
        }
    }
}
