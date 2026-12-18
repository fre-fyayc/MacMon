import AppKit
import SwiftUI

/// The menu bar item: the Mac's total CPU and memory, as percentages (S-006).
///
/// Plain AppKit, not MenuBarExtra: macOS redraws a status item into a bitmap
/// for every menu bar on every change (about 12 ms per change on two
/// displays), and a SwiftUI label cost about 3 % CPU. Here the image changes
/// only when a rounded percentage does, at most every 5 s (Monitor), and
/// each label is one cached bitmap, the cheapest thing to redraw.
@MainActor
final class StatusItemController: NSObject {
    static let shared = StatusItemController()

    private var item: NSStatusItem?
    /// What the item says, for VoiceOver and the self-test.
    private(set) var shownText = ""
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

    /// Changes the image only when a rounded value changes.
    func show(cpu: Double?, memory: Double?) {
        let cpuText = cpu.map { "\(Int($0.rounded()))%" } ?? "–"
        let memoryText = memory.map { "\(Int(($0 * 100).rounded()))%" } ?? "–"
        let text = "CPU \(cpuText), Memory \(memoryText)"
        guard text != shownText, let item, let button = item.button else { return }
        shownText = text
        let image = label(cpu: cpuText, memory: memoryText)
        // A fixed width: the menu bar never has to lay its items out again.
        let width = ceil(image.size.width) + 8
        if item.length != width { item.length = width }
        button.image = image
        button.setAccessibilityLabel("MacMon, \(text)")
    }

    /// Snapshot mode: the label as it looks on a light or dark menu bar.
    func snapshot(cpu: String, memory: String, dark: Bool) -> Data? {
        let template = label(cpu: cpu, memory: memory)
        let pad: CGFloat = 8
        let size = NSSize(width: template.size.width + pad * 2, height: template.size.height + pad * 2)
        let image = NSImage(size: size, flipped: false) { rect in
            (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
            rect.fill()
            let tinted = NSImage(size: template.size, flipped: false) { r in
                template.draw(in: r)
                (dark ? NSColor.white : NSColor.black).set()
                r.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: NSRect(origin: NSPoint(x: pad, y: pad), size: template.size))
            return true
        }
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    /// Gauge, CPU, memory chip, memory: rendered once into a 2x bitmap and kept.
    private func label(cpu: String, memory: String) -> NSImage {
        let key = cpu + "|" + memory
        if let cached = labels[key] { return cached }
        if labels.count > 400 { labels.removeAll() }

        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let config = NSImage.SymbolConfiguration(pointSize: NSFont.systemFontSize - 1, weight: .regular)
        func symbol(_ name: String) -> NSImage? {
            NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        }
        let parts: [(NSImage?, String)] = [(symbol("gauge.with.dots.needle.33percent"), cpu),
                                           (symbol("memorychip"), memory)]
        // Each number gets the width of "100%", so the item never changes width.
        let numberWidth = ceil(NSAttributedString(string: "100%", attributes: [.font: font]).size().width)
        let iconGap: CGFloat = 3, partGap: CGFloat = 8
        let iconWidth = parts.map { ceil($0.0?.size.width ?? 0) }.max() ?? 0
        let height = ceil(max(parts.map { $0.0?.size.height ?? 0 }.max() ?? 0,
                              NSAttributedString(string: "0", attributes: [.font: font]).size().height))
        let partWidth = iconWidth + iconGap + numberWidth
        let size = NSSize(width: partWidth * 2 + partGap, height: height)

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
        for (index, part) in parts.enumerated() {
            let x = CGFloat(index) * (partWidth + partGap)
            if let icon = part.0 {
                let s = icon.size
                icon.draw(in: NSRect(x: x + (iconWidth - s.width) / 2, y: (height - s.height) / 2,
                                     width: s.width, height: s.height))
            }
            let string = NSAttributedString(string: part.1, attributes: [.font: font, .foregroundColor: NSColor.black])
            let t = string.size()
            // Right-aligned, so the digits don't jump as the value changes.
            string.draw(at: NSPoint(x: x + partWidth - t.width, y: (height - t.height) / 2))
        }
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        image.isTemplate = true
        labels[key] = image
        return image
    }

    @objc private func openMainWindow() { openMain?() }

    @objc private func showSettings() {
        NSApp.activate()
        openSettings?()
    }
}
