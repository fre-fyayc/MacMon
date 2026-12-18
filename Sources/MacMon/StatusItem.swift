import AppKit
import SwiftUI

/// The menu bar item: a gauge and the Mac's total CPU (S-006).
///
/// Plain AppKit, not MenuBarExtra: macOS redraws a status item into a bitmap
/// for every menu bar on every change, and a SwiftUI label changed on every
/// tick, which cost about 3 % CPU. Here the title changes only when the
/// rounded percentage does, and the label is one cached bitmap per value
/// (gauge and text drawn once), which is the cheapest thing to snapshot.
@MainActor
final class StatusItemController: NSObject {
    static let shared = StatusItemController()

    private var item: NSStatusItem?
    private var shown = ""
    private var openMain: (() -> Void)?
    private var openSettings: (() -> Void)?
    private var labels: [String: NSImage] = [:]

    func install(openMain: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.openMain = openMain
        self.openSettings = openSettings
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.imagePosition = .imageOnly
        let menu = NSMenu()
        menu.addItem(withTitle: "Open MacMon", action: #selector(openMainWindow), keyEquivalent: "o").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit MacMon", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        self.item = item
    }

    /// Changes the title only when the text changes.
    func show(cpu: Double?) {
        let text = cpu.map { "\(Int($0.rounded()))%" } ?? "–"
        guard text != shown, let button = item?.button else { return }
        shown = text
        let image = label(text)
        // A fixed width: the menu bar never has to lay its items out again.
        let width = ceil(image.size.width) + 8
        if item?.length != width { item?.length = width }
        button.image = image
        button.setAccessibilityLabel("MacMon, CPU \(text)")
    }

    /// Gauge plus text, rendered once into a 2x bitmap and kept.
    private func label(_ text: String) -> NSImage {
        if let cached = labels[text] { return cached }
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let config = NSImage.SymbolConfiguration(pointSize: NSFont.systemFontSize, weight: .regular)
        let symbol = NSImage(systemSymbolName: "gauge.with.dots.needle.33percent", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.black])
        let symbolSize = symbol?.size ?? .zero
        let gap: CGFloat = 4
        // Width for "100%" so the item never changes width between values.
        let textWidth = ceil(NSAttributedString(string: "100%", attributes: [.font: font]).size().width)
        let height = ceil(max(symbolSize.height, string.size().height))
        let size = NSSize(width: ceil(symbolSize.width) + gap + textWidth, height: height)
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                                         pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            return NSImage()
        }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        symbol?.draw(in: NSRect(x: 0, y: (size.height - symbolSize.height) / 2,
                                width: symbolSize.width, height: symbolSize.height))
        let textSize = string.size()
        string.draw(at: NSPoint(x: size.width - textSize.width, y: (size.height - textSize.height) / 2))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        image.isTemplate = true
        labels[text] = image
        return image
    }

    @objc private func openMainWindow() { openMain?() }

    @objc private func showSettings() {
        NSApp.activate()
        openSettings?()
    }
}
