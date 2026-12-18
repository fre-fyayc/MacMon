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
        let cpuText = MenuBarLabel.percent(lastCPU)
        let memoryText = lastMemory.map { MenuBarLabel.percent($0 * 100) } ?? "–"
        let text = "CPU \(cpuText), Memory \(memoryText)"
        guard let item, let button = item.button else { return }
        if text != shownText {
            shownText = text
            button.setAccessibilityLabel("MacMon, \(text)")
        }
        let key = MenuBarLabel.key(style, cpu: cpuText, memory: memoryText, history: history)
        guard key != shownKey else { return }
        shownKey = key
        let image = MenuBarLabel.image(style, cpu: cpuText, memory: memoryText, history: history)
        // A fixed width per style: the menu bar never has to lay its items out again.
        let width = ceil(image.size.width) + 8
        if item.length != width { item.length = width }
        button.image = image
    }

    @objc private func openMainWindow() { openMain?() }

    @objc private func showSettings() {
        NSApp.activate()
        openSettings?()
    }
}
