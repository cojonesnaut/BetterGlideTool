import AppKit

/// A monochrome template lets the menu bar provide light/dark/selected tinting.
/// Constructed once, with resolution-independent drawing for Retina screens.
enum MenuBarIcon {
    static let image: NSImage = {
        // Keep the outline's visible bounds 14pt tall, matching neighboring
        // menu-bar symbols. The 20 × 18pt canvas preserves native placement.
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            guard let hand = NSImage(systemSymbolName: "hand.draw", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)),
                  let mask = NSImage(systemSymbolName: "hand.draw.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)) else { return false }
            let trackpad = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 3, width: 17, height: 12.2), xRadius: 2.2, yRadius: 2.2)
            NSColor.black.setStroke()
            trackpad.lineWidth = 1.8
            trackpad.stroke()
            let width: CGFloat = 14.5
            // SF Symbols include internal bottom padding. Compensate for it so
            // the visible hand, rather than its image rectangle, is centered.
            let rect = NSRect(x: 3.5, y: -0.125, width: width, height: width * hand.size.height / hand.size.width)
            // Knock out the trackpad behind the hand without a fixed-color fill.
            mask.draw(in: rect.insetBy(dx: -0.55, dy: -0.55), from: .zero,
                      operation: .destinationOut, fraction: 1)
            hand.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [.black]))?.draw(in: rect)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "BetterGlideTool"
        return image
    }()

    /// Shown while Trackpad Keypad mode is on: a green keypad with a hand
    /// tapping its middle key. Built like `image`: a wide outline centred on
    /// the canvas with the hand's fingertip at its centre, a little larger so
    /// the mode is easy to spot. Deliberately not a template, so it stays green
    /// on light and dark menu bars.
    static let keypadImage: NSImage = {
        let canvas = NSSize(width: 22, height: 20)
        let image = NSImage(size: canvas, flipped: false) { _ in
            let green = NSColor.systemGreen
            let hand = NSImage(systemSymbolName: "hand.tap.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .bold))
            // In hand.tap.fill the fingertip's ripple is centred 29% in from
            // the left and 29% down from the top of the image; its visible
            // bottom is 9% up from the image's bottom.
            let handWidth: CGFloat = 11.6
            let handHeight = handWidth * (hand.map { $0.size.height / $0.size.width } ?? 1.14)
            let tip = CGPoint(x: 0.29, y: 0.71), handFloor: CGFloat = 0.09
            let line: CGFloat = 1.6
            let bodySize = NSSize(width: 18.4, height: 12.6)
            // Centre the visible whole (outline top to hand bottom) vertically.
            let top = bodySize.height / 2 + line / 2
            let bottom = (tip.y - handFloor) * handHeight
            let center = NSPoint(x: canvas.width / 2, y: canvas.height / 2 + (bottom - top) / 2)
            let body = NSRect(x: center.x - bodySize.width / 2, y: center.y - bodySize.height / 2,
                              width: bodySize.width, height: bodySize.height)
            let outline = NSBezierPath(roundedRect: body, xRadius: 2.6, yRadius: 2.6)
            green.setStroke()
            outline.lineWidth = line
            outline.stroke()
            // Keys: 3 × 3, symmetrical about the centre; the hand taps the
            // middle one. The middle column and the keys under the hand are left out (rows count up
            // from the bottom), so it reads cleanly at menu bar size.
            let key = NSSize(width: 2.8, height: 2.0), gap = NSSize(width: 2.6, height: 1.15)
            let grid = NSSize(width: 3 * key.width + 2 * gap.width, height: 3 * key.height + 2 * gap.height)
            let covered: [(Int, Int)] = [(1, 0), (2, 0), (1, 1), (1, 2)]
            green.setFill()
            for row in 0..<3 {
                for column in 0..<3 where !covered.contains(where: { $0 == (column, row) }) {
                    let rect = NSRect(x: center.x - grid.width / 2 + CGFloat(column) * (key.width + gap.width),
                                      y: center.y - grid.height / 2 + CGFloat(row) * (key.height + gap.height),
                                      width: key.width, height: key.height)
                    NSBezierPath(roundedRect: rect, xRadius: 0.6, yRadius: 0.6).fill()
                }
            }
            guard let hand else { return true }
            let handRect = NSRect(x: center.x - tip.x * handWidth, y: center.y - tip.y * handHeight,
                                  width: handWidth, height: handHeight)
            // Cut the hand's silhouette out of the keypad so the two read
            // apart without a fixed background colour, then draw it.
            hand.draw(in: handRect.insetBy(dx: -1.0, dy: -1.0), from: .zero, operation: .destinationOut, fraction: 1)
            hand.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [green]))?.draw(in: handRect)
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = "BetterGlideTool — Trackpad Keypad on"
        return image
    }()
}
