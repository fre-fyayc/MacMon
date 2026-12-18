import AppKit
import MacMonKit

/// The menu bar item's picture: pure drawing, no NSStatusItem. Every
/// style is a template bitmap the menu bar tints; numbers are cached per
/// value, the graph is drawn per change, the app glyph once.
@MainActor
enum MenuBarLabel {
    static let graphWidth: CGFloat = 32
    private static var cache: [String: NSImage] = [:]

    /// What the picture shows, as text: a new picture only when this changes.
    /// The graph counts in whole pixels, so an idle Mac keeps its picture.
    static func key(_ style: MenuBarStyle, cpu: String, memory: String, history: RingBuffer) -> String {
        switch style {
        case .numbers: "CPU \(cpu), Memory \(memory)"
        case .cpuOnly: "cpu|" + cpu
        case .graph: "graph|" + graphKey(history) + "|" + memory
        case .iconOnly: "icon"
        }
    }

    static func image(_ style: MenuBarStyle, cpu: String, memory: String, history: RingBuffer) -> NSImage {
        switch style {
        case .numbers: label(cpu: cpu, memory: memory)
        case .cpuOnly: label(cpu: cpu, memory: nil)
        case .graph: label(graph: history, memory: memory)
        case .iconOnly: appGlyph
        }
    }

    /// Snapshot mode: the label as it looks on a light or dark menu bar,
    /// with fixed values.
    static func preview(_ style: MenuBarStyle, dark: Bool) -> Data? {
        var ring = RingBuffer(capacity: 30)
        SeedData.cpuHistory.forEach { ring.append($0) }
        let template = image(style, cpu: "61%", memory: "44%", history: ring)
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


    static func percent(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))%" } ?? "–"
    }

    /// The graph as whole pixels: an idle Mac draws the same picture, and
    /// the menu bar isn't redrawn for it.
    private static func graphKey(_ history: RingBuffer) -> String {
        let levels = Double(Self.graphPixels)
        var key = String.UnicodeScalarView()
        for i in 0..<history.count {
            let level = Int((min(100, max(0, history[i])) / 100 * levels).rounded())
            key.append(Unicode.Scalar(UInt8(65 + level)))
        }
        return String(key)
    }

    /// Graph height in pixels at 2x.
    private static var graphPixels: Int { Int(Metrics.shared.height - 2) * 2 }

    /// "Icon only" (S-016, S-018): the app icon's three load bars as a
    /// template image, drawn by hand like the icon (no SF Symbol). Never changes.
    static let appGlyph: NSImage = {
        let size = NSSize(width: 20, height: Metrics.shared.height)
        let image = NSImage(size: size, flipped: false) { _ in
            let bar: CGFloat = 3, gap: CGFloat = 2
            let top = (size.height + 3 * bar + 2 * gap) / 2
            for (i, filled) in [0.82, 0.56, 0.32].enumerated() {
                let y = top - CGFloat(i + 1) * bar - CGFloat(i) * gap
                let track = NSRect(x: 1, y: y, width: size.width - 2, height: bar)
                NSColor.black.withAlphaComponent(0.35).setFill()
                NSBezierPath(roundedRect: track, xRadius: bar / 2, yRadius: bar / 2).fill()
                NSColor.black.setFill()
                let fill = NSRect(x: 1, y: y, width: (size.width - 2) * filled, height: bar)
                NSBezierPath(roundedRect: fill, xRadius: bar / 2, yRadius: bar / 2).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }()

    /// Fonts, symbols, and sizes for the label, measured once.
    private struct Metrics {
        @MainActor static let shared = Metrics()
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let gauge: NSImage?
        let chip: NSImage?
        let iconWidth: CGFloat
        let numberWidth: CGFloat
        let height: CGFloat
        let iconGap: CGFloat = 3
        let partGap: CGFloat = 8

        init() {
            let config = NSImage.SymbolConfiguration(pointSize: NSFont.systemFontSize - 1, weight: .regular)
            func symbol(_ name: String) -> NSImage? {
                NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
            }
            gauge = symbol("gauge.with.dots.needle.33percent")
            chip = symbol("memorychip")
            iconWidth = ceil(max(gauge?.size.width ?? 0, chip?.size.width ?? 0))
            // Each number gets the width of "100%", so the item never changes width.
            numberWidth = ceil(NSAttributedString(string: "100%", attributes: [.font: font]).size().width)
            height = ceil(max(gauge?.size.height ?? 0, chip?.size.height ?? 0,
                              NSAttributedString(string: "0", attributes: [.font: font]).size().height))
        }
    }

    /// Gauge, CPU, memory chip, memory (each part optional): rendered once
    /// into a 2x bitmap and kept.
    private static func label(cpu: String?, memory: String?) -> NSImage {
        let key = (cpu ?? "-") + "|" + (memory ?? "-")
        if let cached = cache[key] { return cached }
        if cache.count > 400 { cache.removeAll() }
        let m = Metrics.shared
        let image = render(cpuWidth: cpu == nil ? 0 : m.numberWidth, memory: memory) { x in
            if let cpu { drawNumber(cpu, rightEdge: x + m.numberWidth) }
        }
        cache[key] = image
        return image
    }

    /// Gauge, CPU graph, memory chip, memory. Drawn per change, not cached:
    /// the graph rarely repeats.
    private static func label(graph: RingBuffer, memory: String) -> NSImage {
        let m = Metrics.shared
        return render(cpuWidth: Self.graphWidth, memory: memory) { x in
            Self.drawGraph(graph, in: NSRect(x: x, y: 1, width: Self.graphWidth, height: m.height - 2))
        }
    }

    /// `cpuWidth` 0 draws the gauge alone; `memory` nil leaves out the memory part.
    private static func render(cpuWidth: CGFloat, memory: String?, cpu drawCPU: (CGFloat) -> Void) -> NSImage {
        let m = Metrics.shared
        let cpuPart = m.iconWidth + (cpuWidth > 0 ? m.iconGap + cpuWidth : 0)
        let memoryPart = m.iconWidth + m.iconGap + m.numberWidth
        let size = NSSize(width: cpuPart + (memory == nil ? 0 : m.partGap + memoryPart), height: m.height)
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
        func icon(_ image: NSImage?, at x: CGFloat) {
            guard let image else { return }
            let s = image.size
            image.draw(in: NSRect(x: x + (m.iconWidth - s.width) / 2, y: (m.height - s.height) / 2,
                                  width: s.width, height: s.height))
        }
        icon(m.gauge, at: 0)
        drawCPU(m.iconWidth + m.iconGap)
        if let memory {
            let memoryX = cpuPart + m.partGap
            icon(m.chip, at: memoryX)
            drawNumber(memory, rightEdge: memoryX + memoryPart)
        }
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        image.isTemplate = true
        return image
    }

    /// Right-aligned, so the digits don't jump as the value changes.
    private static func drawNumber(_ text: String, rightEdge: CGFloat) {
        let m = Metrics.shared
        let string = NSAttributedString(string: text, attributes: [.font: m.font, .foregroundColor: NSColor.black])
        let t = string.size()
        string.draw(at: NSPoint(x: rightEdge - t.width, y: (m.height - t.height) / 2))
    }

    /// A filled line graph from 0 to 100 %, newest on the right, over a faint baseline.
    private static func drawGraph(_ values: RingBuffer, in rect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: 1).fill()
        guard values.count > 1 else { return }
        let step = rect.width / CGFloat(values.capacity - 1)
        let startX = rect.maxX - CGFloat(values.count - 1) * step
        func point(_ i: Int) -> NSPoint {
            NSPoint(x: startX + CGFloat(i) * step,
                    y: rect.minY + rect.height * CGFloat(min(100, max(0, values[i])) / 100))
        }
        let line = NSBezierPath()
        line.move(to: point(0))
        for i in 1..<values.count { line.line(to: point(i)) }
        let area = line.copy() as! NSBezierPath
        area.line(to: NSPoint(x: rect.maxX, y: rect.minY))
        area.line(to: NSPoint(x: startX, y: rect.minY))
        area.close()
        NSColor.black.withAlphaComponent(0.35).setFill()
        area.fill()
        NSColor.black.setStroke()
        line.lineWidth = 1.5
        line.lineJoinStyle = .round
        line.lineCapStyle = .round
        line.stroke()
    }
}
