import AppKit
import MacMonKit
import SwiftUI

/// What the menu bar item shows next to the gauge (S-015, S-016).
enum MenuBarStyle: String, CaseIterable {
    case numbers, cpuOnly, graph, iconOnly
}

/// The menu bar item: the Mac's total CPU and memory, as percentages (S-006).
///
/// Plain AppKit, not MenuBarExtra: macOS redraws a status item into a bitmap
/// for every menu bar on every change (about 12 ms per change on two
/// displays), and a SwiftUI label cost about 3 % CPU. Here the image changes
/// only when a rounded percentage does, at most every 5 s (Monitor), and
/// each label is one cached bitmap, the cheapest thing to redraw.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    static let shared = StatusItemController()

    private var item: NSStatusItem?
    private var menu = NSMenu()
    private weak var monitor: Monitor?
    /// The menu bar panel (S-013). Its SwiftUI view exists only while it is
    /// open, so nothing in it observes the data while it is closed.
    private let popover = NSPopover()
    /// What the item says, for VoiceOver and the self-test.
    private(set) var shownText = ""
    private var openMain: (() -> Void)?
    private var openSettings: (() -> Void)?
    private var labels: [String: NSImage] = [:]

    func install(monitor: Monitor, openMain: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.monitor = monitor
        self.openMain = openMain
        self.openSettings = openSettings
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.imagePosition = .imageOnly
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        menu.addItem(withTitle: "Open MacMon", action: #selector(openMainWindow), keyEquivalent: "o").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit MacMon", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        self.item = item
    }

    // MARK: Panel and menu

    var panelShown: Bool { popover.isShown }

    /// A click opens or closes the panel; a right-click or Control-click shows the menu.
    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            guard let item else { return }
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        } else {
            togglePanel()
        }
    }

    func togglePanel() {
        if popover.isShown { popover.performClose(nil) } else { showPanel() }
    }

    func showPanel() {
        guard let button = item?.button, let monitor, !popover.isShown else { return }
        let panel = MenuBarPanel(
            openMain: { [weak self] in self?.popover.performClose(nil); self?.openMainWindow() },
            openSettings: { [weak self] in self?.popover.performClose(nil); self?.showSettings() })
            .environment(monitor)
            .themed()
        let host = NSHostingController(rootView: panel)
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        monitor.panelOpen = true
        // Plain activate() is only a request since macOS 14, and the app in
        // front often keeps the keyboard: Escape then went to that app.
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        panelWindow?.makeKey()
        watchForDismiss()
    }

    // macOS may refuse to activate MacMon (another app keeps focus). Then a
    // transient popover never hears about clicks outside it or Escape, and
    // stays open. So MacMon closes it itself:
    // - a click in another app (a global monitor; mouse clicks need no permission),
    // - Escape, or a click outside the panel within MacMon,
    // - MacMon losing focus.
    private var eventMonitors: [Any] = []
    private var resignToken: NSObjectProtocol?

    private func watchForDismiss() {
        stopWatchingForDismiss()
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { _ in
            MainActor.assumeIsolated {
                guard !StatusItemController.shared.ignoresOutsideClicks else { return }
                StatusItemController.shared.closePanel(because: "a click in another app")
            }
        }) {
            eventMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown], handler: { event in
            nonisolated(unsafe) let event = event
            let keep = MainActor.assumeIsolated { StatusItemController.shared.keepsEvent(event) }
            return keep ? event : nil
        }) {
            eventMonitors.append(local)
        }
        resignToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                guard !StatusItemController.shared.ignoresOutsideClicks else { return }
                StatusItemController.shared.closePanel(because: "MacMon lost focus")
            }
        }
    }

    private func stopWatchingForDismiss() {
        eventMonitors.forEach(NSEvent.removeMonitor)
        eventMonitors.removeAll()
        if let resignToken { NotificationCenter.default.removeObserver(resignToken) }
        resignToken = nil
    }

    /// Escape closes the panel (and is used up). A click in one of MacMon's
    /// normal windows, like the main window, closes it too.
    private func keepsEvent(_ event: NSEvent) -> Bool {
        guard popover.isShown else { return true }
        if event.type == .keyDown {
            guard event.keyCode == 53 else { return true }
            closePanel(because: "Escape")
            return false
        }
        if let window = event.window, window !== panelWindow, window.level == .normal {
            closePanel(because: "a click in a MacMon window")
        }
        return true
    }

    /// The self-test sets this, so the person's own clicks on the Mac don't
    /// close the panel in the middle of a check.
    var ignoresOutsideClicks = false

    /// Why the panel last closed itself; the self-test prints it.
    private(set) var lastCloseReason = ""

    func closePanel(because reason: String = "asked") {
        guard popover.isShown else { return }
        lastCloseReason = reason
        popover.performClose(nil)
    }

    /// Snapshot mode: light or dark. Otherwise the panel follows the menu bar.
    var panelAppearance: NSAppearance? {
        get { popover.appearance }
        set { popover.appearance = newValue }
    }

    /// The panel's window, for snapshot mode.
    var panelWindow: NSWindow? { popover.contentViewController?.view.window }

    func popoverDidClose(_ notification: Notification) {
        stopWatchingForDismiss()
        monitor?.panelOpen = false
        popover.contentViewController = nil
    }

    // MARK: The label

    /// S-015: numbers, or a small CPU graph of the last 30 readings (2.5 minutes).
    var style: MenuBarStyle = MenuBarStyle(rawValue: UserDefaults.standard.string(forKey: "menuBarStyle") ?? "") ?? .numbers {
        didSet {
            guard style != oldValue else { return }
            UserDefaults.standard.set(style.rawValue, forKey: "menuBarStyle")
            redraw()
        }
    }

    static let graphWidth: CGFloat = 32
    /// The item's width; the self-test checks a style change applies at once.
    var itemWidth: CGFloat { item?.length ?? 0 }
    /// Kept in both styles, so switching to the graph shows history at once.
    private var history = RingBuffer(capacity: 30)
    private var lastCPU: Double?
    private var lastMemory: Double?
    /// What the current image shows; a new image only when this changes.
    private var shownKey = ""

    func show(cpu: Double?, memory: Double?) {
        if let cpu { history.append(cpu) }
        lastCPU = cpu
        lastMemory = memory
        redraw()
    }

    private func redraw() {
        let cpuText = Self.percent(lastCPU)
        let memoryText = lastMemory.map { Self.percent($0 * 100) } ?? "–"
        let text = "CPU \(cpuText), Memory \(memoryText)"
        let key = switch style {
        case .numbers: text
        case .cpuOnly: "cpu|" + cpuText
        case .graph: "graph|" + graphKey() + "|" + memoryText
        case .iconOnly: "icon"
        }
        guard let item, let button = item.button else { return }
        if text != shownText {
            shownText = text
            button.setAccessibilityLabel("MacMon, \(text)")
        }
        guard key != shownKey else { return }
        shownKey = key
        let image = switch style {
        case .numbers: label(cpu: cpuText, memory: memoryText)
        case .cpuOnly: label(cpu: cpuText, memory: nil)
        case .graph: label(graph: history, memory: memoryText)
        case .iconOnly: Self.appGlyph
        }
        // A fixed width per style: the menu bar never has to lay its items out again.
        let width = ceil(image.size.width) + 8
        if item.length != width { item.length = width }
        button.image = image
    }

    private static func percent(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))%" } ?? "–"
    }

    /// The graph as whole pixels: an idle Mac draws the same picture, and
    /// the menu bar isn't redrawn for it.
    private func graphKey() -> String {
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

    /// Snapshot mode: the label as it looks on a light or dark menu bar.
    func snapshot(_ style: MenuBarStyle, dark: Bool) -> Data? {
        var ring = RingBuffer(capacity: 30)
        SeedData.cpuHistory.forEach { ring.append($0) }
        let template = switch style {
        case .numbers: label(cpu: "61%", memory: "44%")
        case .cpuOnly: label(cpu: "61%", memory: nil)
        case .graph: label(graph: ring, memory: "44%")
        case .iconOnly: Self.appGlyph
        }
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
    private func label(cpu: String?, memory: String?) -> NSImage {
        let key = (cpu ?? "-") + "|" + (memory ?? "-")
        if let cached = labels[key] { return cached }
        if labels.count > 400 { labels.removeAll() }
        let m = Metrics.shared
        let image = render(cpuWidth: cpu == nil ? 0 : m.numberWidth, memory: memory) { x in
            if let cpu { self.drawNumber(cpu, rightEdge: x + m.numberWidth) }
        }
        labels[key] = image
        return image
    }

    /// Gauge, CPU graph, memory chip, memory. Drawn per change, not cached:
    /// the graph rarely repeats.
    private func label(graph: RingBuffer, memory: String) -> NSImage {
        let m = Metrics.shared
        return render(cpuWidth: Self.graphWidth, memory: memory) { x in
            Self.drawGraph(graph, in: NSRect(x: x, y: 1, width: Self.graphWidth, height: m.height - 2))
        }
    }

    /// `cpuWidth` 0 draws the gauge alone; `memory` nil leaves out the memory part.
    private func render(cpuWidth: CGFloat, memory: String?, cpu drawCPU: (CGFloat) -> Void) -> NSImage {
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
    private func drawNumber(_ text: String, rightEdge: CGFloat) {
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

    @objc private func openMainWindow() { openMain?() }

    @objc private func showSettings() {
        NSApp.activate()
        openSettings?()
    }
}
