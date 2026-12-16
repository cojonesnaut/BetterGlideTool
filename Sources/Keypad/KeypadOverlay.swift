import Cocoa
import SwiftUI

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Keypad drawing
//
// The keypad as it lies on the trackpad: drawn at the trackpad's own aspect
// ratio so a key on screen sits where it is under the finger. Used by the
// floating overlay and as the preview on the Keypad settings page.
// ─────────────────────────────────────────────────────────────────────────────

struct KeypadGridView: View {
    let layout: KeypadLayout
    var touchedKeys: Set<KeypadKey> = []
    var flashKey: KeypadKey? = nil
    var contactPoints: [CGPoint] = []
    /// A key picked for swapping in Settings.
    var selectedKey: KeypadKey? = nil
    /// Makes the keys clickable (the arrangement editor). nil = a picture only.
    var onTapKey: ((KeypadKey) -> Void)? = nil
    var spacing: CGFloat = 5
    var fontSize: CGFloat = 20

    var body: some View {
        GeometryReader { geo in
            let cellW = geo.size.width / CGFloat(KeypadLayout.columns)
            let cellH = geo.size.height / CGFloat(KeypadLayout.rows)
            ZStack(alignment: .topLeading) {
                ForEach(layout.cells, id: \.key) { cell in
                    clickable(cell.key)
                        .frame(width: cellW * CGFloat(cell.columnSpan) - spacing,
                               height: cellH * CGFloat(cell.rowSpan) - spacing)
                        .position(x: cellW * (CGFloat(cell.column) + CGFloat(cell.columnSpan) / 2),
                                  y: cellH * (CGFloat(cell.row) + CGFloat(cell.rowSpan) / 2))
                }
                ForEach(Array(contactPoints.enumerated()), id: \.offset) { _, point in
                    Circle()
                        .fill(Color.accentColor.opacity(0.55))
                        .frame(width: 14, height: 14)
                        .position(x: point.x * geo.size.width, y: (1 - point.y) * geo.size.height)
                }
            }
        }
    }

    @ViewBuilder
    private func clickable(_ key: KeypadKey) -> some View {
        if let onTapKey {
            Button { onTapKey(key) } label: { keyView(key).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selectedKey == key ? .isSelected : [])
        } else {
            keyView(key)
        }
    }

    private func keyView(_ key: KeypadKey) -> some View {
        let touched = touchedKeys.contains(key)
        let flashing = flashKey == key
        let selected = selectedKey == key
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return ZStack {
            shape.fill(Color.primary.opacity(key.isDigit ? 0.08 : 0.04))
            if touched || flashing || selected {
                shape.fill(Color.accentColor.opacity(flashing ? 0.45 : (selected ? 0.3 : 0.22)))
            }
            shape.stroke(touched || selected ? Color.accentColor : Color.primary.opacity(0.12),
                         lineWidth: touched || selected ? 1.5 : 1)
            Text(key.label)
                .font(.system(size: fontSize, weight: key.isDigit ? .medium : .regular, design: .rounded))
                .foregroundColor(key.isDigit ? .primary : .secondary)
        }
        .accessibilityLabel(key.label)
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Floating overlay
// ─────────────────────────────────────────────────────────────────────────────

/// What the overlay shows: the live keypad from `TrackpadKeypad`.
private struct KeypadOverlayView: View {
    @ObservedObject var keypad = TrackpadKeypad.shared
    let aspectRatio: CGFloat
    @State private var flashKey: KeypadKey?

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "circle.grid.3x3.fill")
                Text("Trackpad Keypad")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if keypad.settings.escapeTurnsOff {
                    Text("Esc to exit")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
            }
            .foregroundColor(.primary.opacity(0.85))

            KeypadGridView(layout: keypad.layout,
                           touchedKeys: keypad.touchedKeys,
                           flashKey: flashKey,
                           contactPoints: keypad.contactPoints,
                           fontSize: 19)
                .aspectRatio(aspectRatio, contentMode: .fit)
        }
        .padding(12)
        .background(
            VisualEffectBackground()
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .onChange(of: keypad.typedCount) { _ in
            flashKey = keypad.lastTyped
            let shown = keypad.typedCount
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                if keypad.typedCount == shown { flashKey = nil }
            }
        }
    }
}

private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// The floating keypad: one panel that can be dragged with a mouse (its spot is
/// saved), plus passive, click-through copies on other displays when asked.
/// None of them ever takes focus, so typing lands in the app the user was in.
/// While it would cover the focused text field, the panel steps to the mirrored
/// spot on the other half of the display, then returns.
final class KeypadOverlayController {
    /// The user dropped the panel somewhere new.
    var onMoved: ((KeypadOverlayPosition) -> Void)?

    private var primary: NSPanel?
    private var mirrors: [NSPanel] = []
    private var settings = TrackpadKeypadSettings()
    private var avoidTimer: Timer?
    private var screenObserver: NSObjectProtocol?
    private var isVisible = false
    fileprivate var isDragging = false

    /// Width of the keypad picture in points; the height follows the trackpad.
    private let width: CGFloat = 340
    /// Gap above the bottom of the visible area for the default spot.
    private static let bottomMargin: CGFloat = 40

    static var trackpadAspectRatio: CGFloat {
        var w = 0.0, h = 0.0
        if GLDTGetSurfaceDimensions(&w, &h), w > 0, h > 0 {
            return CGFloat(min(max(w / h, 1.2), 2.0))
        }
        return 1.6
    }

    func show(settings: TrackpadKeypadSettings) {
        self.settings = settings
        let primary = self.primary ?? makePanel(interactive: true)
        self.primary = primary
        primary.alphaValue = CGFloat(settings.overlayOpacity)
        if !isDragging { primary.setFrameOrigin(placement(for: primary).origin) }
        primary.orderFrontRegardless()
        rebuildMirrors()
        isVisible = true
        startWatching()
    }

    func hide() {
        isVisible = false
        primary?.orderOut(nil)
        mirrors.forEach { $0.orderOut(nil) }
        mirrors.removeAll()
        stopWatching()
    }

    // MARK: Panels

    private func makePanel(interactive: Bool) -> NSPanel {
        let aspect = Self.trackpadAspectRatio
        let height = width / aspect + 24 + 30
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width + 24, height: height),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.ignoresMouseEvents = !interactive
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: KeypadOverlayView(aspectRatio: aspect))
        if interactive {
            let drag = OverlayDragView(frame: panel.contentRect(forFrameRect: panel.frame))
            drag.controller = self
            host.frame = drag.bounds
            host.autoresizingMask = [.width, .height]
            drag.addSubview(host)
            panel.contentView = drag
        } else {
            host.frame = panel.contentRect(forFrameRect: panel.frame)
            panel.contentView = host
        }
        return panel
    }

    private func rebuildMirrors() {
        mirrors.forEach { $0.orderOut(nil) }
        mirrors.removeAll()
        guard settings.overlayAllDisplays, let primary else { return }
        let home = homeScreen()
        for screen in NSScreen.screens where screen != home {
            let mirror = makePanel(interactive: false)
            mirror.alphaValue = CGFloat(settings.overlayOpacity)
            mirror.setFrameOrigin(Self.origin(for: settings.overlayPosition, size: mirror.frame.size, in: screen.visibleFrame))
            mirror.orderFrontRegardless()
            mirrors.append(mirror)
        }
        _ = primary
    }

    // MARK: Placement

    private func screen(withID id: UInt32) -> NSScreen? {
        NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }
    }

    private static func displayID(of screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// The display the primary panel belongs on: the one it was dropped on, if
    /// it is still connected, else the one with the pointer.
    private func homeScreen() -> NSScreen? {
        if let id = settings.overlayPosition?.display, id != 0, let screen = screen(withID: id) { return screen }
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    }

    /// Origin for a saved position (nil = bottom center) inside a visible frame.
    static func origin(for position: KeypadOverlayPosition?, size: NSSize, in visible: NSRect) -> NSPoint {
        let freeX = max(visible.width - size.width, 0), freeY = max(visible.height - size.height, 0)
        let fx = position?.x ?? 0.5
        let fy = position?.y ?? (freeY > 0 ? min(bottomMargin / freeY, 1) : 0)
        return NSPoint(x: visible.minX + CGFloat(fx) * freeX, y: visible.minY + CGFloat(fy) * freeY)
    }

    /// The saved position of a frame, as fractions of the free space on its display.
    static func position(of frame: NSRect, in visible: NSRect, display: UInt32) -> KeypadOverlayPosition {
        let freeX = max(visible.width - frame.width, 1), freeY = max(visible.height - frame.height, 1)
        return KeypadOverlayPosition(x: Double(min(max((frame.minX - visible.minX) / freeX, 0), 1)),
                                     y: Double(min(max((frame.minY - visible.minY) / freeY, 0), 1)),
                                     display: display)
    }

    /// Mirrors a frame to the other vertical half of the visible area.
    static func flipped(_ frame: NSRect, in visible: NSRect) -> NSRect {
        var flipped = frame
        flipped.origin.y = visible.maxY - (frame.minY - visible.minY) - frame.height
        return flipped
    }

    /// Where the primary panel goes now: its home, or the mirrored spot while
    /// home would cover the focused text field.
    private func placement(for panel: NSPanel) -> NSRect {
        guard let screen = homeScreen() else { return panel.frame }
        let visible = screen.visibleFrame
        let home = NSRect(origin: Self.origin(for: settings.overlayPosition, size: panel.frame.size, in: visible),
                          size: panel.frame.size)
        guard let field = FocusedFieldLocator.focusedFrame(), field.intersects(home) else { return home }
        let away = Self.flipped(home, in: visible)
        return away.intersects(field) ? home : away
    }

    // MARK: Watching the focused field and the displays

    private func startWatching() {
        if avoidTimer == nil {
            avoidTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
                guard let self, self.isVisible, !self.isDragging, let primary = self.primary else { return }
                let target = self.placement(for: primary)
                if target.origin != primary.frame.origin {
                    primary.animator().setFrameOrigin(target.origin)
                }
            }
        }
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self, self.isVisible else { return }
                self.show(settings: self.settings)
            }
        }
    }

    private func stopWatching() {
        avoidTimer?.invalidate()
        avoidTimer = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
    }

    // MARK: Dragging

    fileprivate func dragEnded() {
        isDragging = false
        guard let primary else { return }
        let center = NSPoint(x: primary.frame.midX, y: primary.frame.midY)
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(center, $0.frame, false) }) ?? primary.screen else { return }
        let position = Self.position(of: primary.frame, in: screen.visibleFrame, display: Self.displayID(of: screen))
        settings.overlayPosition = position
        primary.setFrameOrigin(Self.origin(for: position, size: primary.frame.size, in: screen.visibleFrame))
        rebuildMirrors()
        onMoved?(position)
    }
}

/// Takes every click on the primary panel and turns it into a window drag,
/// without activating the app or taking keyboard focus.
private final class OverlayDragView: NSView {
    weak var controller: KeypadOverlayController?
    private var start: (mouse: NSPoint, origin: NSPoint)?

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        start = (NSEvent.mouseLocation, window.frame.origin)
        controller?.isDragging = true
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let start else { return }
        let mouse = NSEvent.mouseLocation
        window.setFrameOrigin(NSPoint(x: start.origin.x + mouse.x - start.mouse.x,
                                      y: start.origin.y + mouse.y - start.mouse.y))
    }

    override func mouseUp(with event: NSEvent) {
        NSCursor.pop()
        let moved = start.map { NSEvent.mouseLocation != $0.mouse } ?? false
        start = nil
        if moved { controller?.dragEnded() } else { controller?.isDragging = false }
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
}

/// The frame of the focused text field in any app, in Cocoa screen coordinates.
/// Only geometry is read (AXPosition and AXSize), never contents.
enum FocusedFieldLocator {
    private static let system: AXUIElement = {
        let element = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(element, 0.1)
        return element
    }()

    static func focusedFrame() -> NSRect? {
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = focused as! AXUIElement
        var positionValue: CFTypeRef?, sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let positionValue, let sizeValue,
              CFGetTypeID(positionValue) == AXValueGetTypeID(), CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size),
              size.width > 0, size.height > 0,
              // A "field" bigger than most of a screen (a whole document, say) isn't worth dodging.
              size.height < 600 else { return nil }
        return cocoaFrame(axOrigin: origin, size: size,
                          primaryScreenHeight: NSScreen.screens.first?.frame.maxY ?? 0)
    }

    /// AX uses top-left screen coordinates; Cocoa uses bottom-left of the primary display.
    static func cocoaFrame(axOrigin: CGPoint, size: CGSize, primaryScreenHeight: CGFloat) -> NSRect {
        NSRect(x: axOrigin.x, y: primaryScreenHeight - axOrigin.y - size.height, width: size.width, height: size.height)
    }
}
