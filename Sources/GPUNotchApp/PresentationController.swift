import AppKit
import CoreGraphics
import GPUNotchCore
import Observation
import SwiftUI

@MainActor
final class PresentationController: NSObject, NSWindowDelegate, NSPopoverDelegate {
    private let model: DashboardModel
    private let notchStatus = NotchStatus()
    private var observationID: UUID?
    private var environmentObservers: [(NotificationCenter, any NSObjectProtocol)] = []
    private var expiryTask: Task<Void, Never>?
    private var presentationMode: PresentationMode?

    private var notchPanel: NotchPanel?
    private var pointerMonitors: [Any] = []
    private var hoverExitTask: Task<Void, Never>?
    private var hoverExitTarget: NotchPresentation?
    private var hoverSuppressedUntilExit = false
    private var notchTransitionID = UUID()
    private var statusItem: NSStatusItem?
    private var menuPopover: NSPopover?

    init(model: DashboardModel) {
        self.model = model
        super.init()
    }

    func start() {
        guard observationID == nil else { return }
        let id = UUID()
        observationID = id

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = MenuBarIcon.image
            button.target = self
            button.action = #selector(toggleMenuDashboard)
            button.setAccessibilityIdentifier("presentation.statusItem")
        }
        statusItem = item

        observeEnvironment(.default, name: NSApplication.didChangeScreenParametersNotification)
        observeEnvironment(NSWorkspace.shared.notificationCenter, name: NSWorkspace.activeSpaceDidChangeNotification)
        observeEnvironment(NSWorkspace.shared.notificationCenter, name: NSWorkspace.screensDidWakeNotification)

        observeModel(id: id)
    }

    func stop() {
        observationID = nil
        presentationMode = nil
        expiryTask?.cancel()
        expiryTask = nil

        for (center, observer) in environmentObservers {
            center.removeObserver(observer)
        }
        environmentObservers.removeAll()

        removeNotchPanel()
        menuPopover?.delegate = nil
        menuPopover?.close()
        menuPopover = nil
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil
    }

    private func observeEnvironment(_ center: NotificationCenter, name: Notification.Name) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.observationID != nil else { return }
                self.removeNotchPanel()
                self.menuPopover?.close()
                self.updateNotchVisibility()
                self.applySummary(self.currentSummary())
            }
        }
        environmentObservers.append((center, observer))
    }

    private func observeModel(id: UUID) {
        guard observationID == id else { return }

        let (mode, update) = withObservationTracking {
            (model.preferences.presentation, currentSummary())
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeModel(id: id) }
        }

        applySummary(update)
        if presentationMode != mode {
            presentationMode = mode
            updateNotchVisibility()
        }
    }

    private func applySummary(_ update: SummaryUpdate) {
        if notchStatus.summary != update.summary {
            notchStatus.summary = update.summary
        }
        if let button = statusItem?.button, button.toolTip != update.summary.accessibilityLabel {
            button.toolTip = update.summary.accessibilityLabel
            button.setAccessibilityLabel(update.summary.accessibilityLabel)
        }

        expiryTask?.cancel()
        expiryTask = nil
        if let deadline = update.nextExpiry {
            expiryTask = Task { [weak self] in
                do {
                    try await Task.sleep(for: .seconds(max(0.001, deadline.timeIntervalSinceNow)))
                } catch {
                    return
                }
                guard !Task.isCancelled, let self else { return }
                self.expiryTask = nil
                self.applySummary(self.currentSummary())
            }
        }
    }

    private func currentSummary(now: Date = .now) -> SummaryUpdate {
        let servers = model.servers
        let runtime = model.runtime
        guard !servers.isEmpty else {
            return SummaryUpdate(summary: CompactSummary(title: "Add a server"))
        }

        var connectingServers = 0
        var reportingServers = 0
        var staleServers = 0
        var gpuCount = 0
        var knownCount = 0
        var idleCount = 0
        var nextExpiry: Date?

        for server in servers {
            switch runtime[server.id]?.status ?? .connecting {
            case .connecting:
                connectingServers += 1
            case .offline:
                break
            case .online:
                guard let snapshot = runtime[server.id]?.snapshot,
                      let expiry = model.snapshotFreshnessDeadline(for: server), now < expiry else {
                    staleServers += 1
                    continue
                }
                reportingServers += 1
                nextExpiry = min(nextExpiry ?? expiry, expiry)
                gpuCount += snapshot.gpus.count
                for gpu in snapshot.gpus {
                    guard let idle = gpu.isIdle(processDataAvailable: snapshot.processDataAvailable) else { continue }
                    knownCount += 1
                    if idle { idleCount += 1 }
                }
            }
        }

        let detail = reportingServers > 0 && reportingServers < servers.count
            ? "\(reportingServers) of \(servers.count) servers reporting"
            : nil
        let summary: CompactSummary
        if gpuCount > 0 {
            if knownCount == 0 {
                summary = CompactSummary(title: "Availability unknown", detail: detail, tone: .warning)
            } else if knownCount < gpuCount {
                summary = CompactSummary(title: "\(idleCount) idle · \(gpuCount - knownCount) unknown", detail: detail, tone: .warning)
            } else {
                summary = CompactSummary(title: "\(idleCount)/\(gpuCount) GPUs idle", detail: detail, tone: idleCount > 0 ? .available : .neutral)
            }
        } else if reportingServers > 0 {
            summary = CompactSummary(title: "No GPUs reported", detail: detail)
        } else if staleServers > 0 {
            summary = CompactSummary(title: "GPU readings stale", tone: .warning)
        } else if connectingServers > 0 {
            summary = CompactSummary(title: "Connecting…")
        } else {
            summary = CompactSummary(title: "Servers offline", tone: .warning)
        }
        return SummaryUpdate(summary: summary, nextExpiry: nextExpiry)
    }

    private var notchPlacement: NotchPlacement? {
        guard observationID != nil, presentationMode != .menuBar else { return nil }

        for screen in NSScreen.screens {
            guard let identifier = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                continue
            }
            if let placement = NotchPlacement(
                screenFrame: screen.frame,
                visibleFrame: screen.visibleFrame,
                isBuiltIn: CGDisplayIsBuiltin(identifier.uint32Value) != 0,
                safeAreaTopInset: screen.safeAreaInsets.top,
                auxiliaryTopLeftArea: screen.auxiliaryTopLeftArea,
                auxiliaryTopRightArea: screen.auxiliaryTopRightArea
            ) {
                return placement
            }
        }
        return nil
    }

    private func updateNotchVisibility() {
        guard menuPopover == nil, let placement = notchPlacement else {
            removeNotchPanel()
            return
        }
        guard notchPanel == nil else { return }

        let panel = NotchPanel(layout: placement.layout)
        panel.delegate = self
        panel.setAccessibilityLabel("GPUNotch summary")
        let host = NSHostingView(rootView: NotchSurfaceView(
            layout: placement.layout,
            status: notchStatus,
            model: model,
            onOpen: { [weak self] in self?.setNotchPresentation(.expanded, focus: true) },
            onDismiss: { [weak self] in self?.dismissNotchDashboard() }
        ))
        host.sizingOptions = []
        panel.contentView = host
        notchPanel = panel
        startTrackingNotchPointer()
        updateNotchPointer(at: NSEvent.mouseLocation)
    }

    private func startTrackingNotchPointer() {
        let update: @Sendable (NSEvent) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateNotchPointer(at: NSEvent.mouseLocation)
            }
        }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: update) {
            pointerMonitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .mouseEntered, .mouseExited], handler: { event in
            update(event)
            return event
        }) {
            pointerMonitors.append(monitor)
        }
    }

    private func updateNotchPointer(at point: CGPoint) {
        guard let panel = notchPanel else { return }
        let overMenuBar = point.y >= panel.layout.dashboardContentFrame.maxY
        if panel.ignoresMouseEvents != overMenuBar {
            panel.ignoresMouseEvents = overMenuBar
        }
        if !panel.layout.isPointerOnNotch(point) { hoverSuppressedUntilExit = false }
        if notchStatus.isExpanded && panel.isKeyWindow {
            cancelHoverExit()
            return
        }

        let target = panel.layout.hoverPresentation(
            at: point,
            retainingDashboard: notchStatus.isExpanded,
            suppressingExpansion: hoverSuppressedUntilExit
        )
        if target == notchStatus.presentation {
            cancelHoverExit()
        } else if target == .expanded || notchStatus.presentation == .hidden {
            setNotchPresentation(target)
        } else {
            scheduleHoverExit(to: target, panel: panel)
        }
    }

    private func scheduleHoverExit(to target: NotchPresentation, panel: NotchPanel) {
        hoverExitTarget = target
        guard hoverExitTask == nil else { return }
        hoverExitTask = Task { [weak self, weak panel] in
            do {
                try await Task.sleep(for: .milliseconds(120))
            } catch {
                return
            }
            guard let self, let panel, self.notchPanel === panel, let target = self.hoverExitTarget else { return }
            self.hoverExitTask = nil
            self.hoverExitTarget = nil
            if !panel.isKeyWindow { self.setNotchPresentation(target) }
        }
    }

    private func cancelHoverExit() {
        hoverExitTask?.cancel()
        hoverExitTask = nil
        hoverExitTarget = nil
    }

    private func dismissNotchDashboard() {
        guard let panel = notchPanel else { return }
        let point = NSEvent.mouseLocation
        hoverSuppressedUntilExit = panel.layout.isPointerOnNotch(point)
        setNotchPresentation(panel.layout.hoverPresentation(at: point, retainingDashboard: false, suppressingExpansion: true))
    }

    private func setNotchPresentation(_ presentation: NotchPresentation, focus: Bool = false) {
        guard let panel = notchPanel else { return }
        let expanded = presentation == .expanded
        guard notchStatus.presentation != presentation else {
            if expanded && focus { panel.makeKeyAndOrderFront(nil) }
            return
        }

        cancelHoverExit()
        let transitionID = UUID()
        notchTransitionID = transitionID
        notchStatus.presentation = presentation
        panel.acceptsKeyboard = expanded
        panel.setAccessibilityLabel(expanded ? "GPUNotch dashboard" : "GPUNotch summary")
        if presentation != .hidden && !panel.isVisible {
            panel.setFrame(panel.layout.frame(for: .hidden), display: false)
            panel.orderFrontRegardless()
        }
        if expanded && focus { panel.makeKeyAndOrderFront(nil) }

        let frame = panel.layout.frame(for: presentation)
        let finish: @MainActor @Sendable () -> Void = { [weak self, weak panel] in
            guard let self, let panel, self.notchPanel === panel, self.notchTransitionID == transitionID else { return }
            if presentation == .hidden {
                panel.orderOut(nil)
            } else if presentation == .compact && panel.isKeyWindow {
                panel.orderOut(nil)
                panel.orderFrontRegardless()
            }
        }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.setFrame(frame, display: true)
            finish()
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = expanded ? 0.20 : 0.16
                panel.animator().setFrame(frame, display: true)
            } completionHandler: {
                Task { @MainActor in finish() }
            }
        }
    }

    private func removeNotchPanel() {
        for monitor in pointerMonitors { NSEvent.removeMonitor(monitor) }
        pointerMonitors.removeAll()
        cancelHoverExit()
        hoverSuppressedUntilExit = false
        let panel = notchPanel
        notchPanel = nil
        notchStatus.presentation = .hidden
        panel?.delegate = nil
        panel?.close()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let panel = notification.object as? NotchPanel,
              panel === notchPanel, notchStatus.isExpanded, panel.attachedSheet == nil else { return }
        dismissNotchDashboard()
    }

    @objc private func toggleMenuDashboard() {
        if let menuPopover {
            menuPopover.performClose(nil)
            return
        }
        guard let button = statusItem?.button, let window = button.window else { return }

        removeNotchPanel()

        let dismiss: () -> Void = { [weak self] in self?.menuPopover?.performClose(nil) }
        let host = NSHostingController(rootView: DashboardView(model: model, onDismiss: dismiss)
            .onExitCommand(perform: dismiss))
        host.sizingOptions = []

        let popover = NSPopover()
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        popover.contentViewController = host

        var size = NotchLayout.dashboardSize
        if let visible = window.screen?.visibleFrame {
            size.width = min(size.width, max(1, visible.width - 32))
            size.height = min(size.height, max(1, visible.height - 32))
        }
        popover.contentSize = size
        menuPopover = popover

        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        if !popover.isShown {
            menuPopover = nil
            updateNotchVisibility()
        }
    }

    func popoverDidShow(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover, popover === menuPopover else { return }
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        guard let dismissed = notification.object as? NSPopover, dismissed === menuPopover else { return }
        menuPopover = nil
        updateNotchVisibility()
    }
}

@MainActor
private final class NotchPanel: NSPanel {
    let layout: NotchLayout
    var acceptsKeyboard = false

    init(layout: NotchLayout) {
        self.layout = layout
        super.init(
            contentRect: layout.frame(for: .hidden),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        acceptsMouseMovedEvents = true
        level = layout.cameraHeight > 0 ? .statusBar : .floating
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenNone]
    }

    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        // The surface includes the camera band. The controls start below the menu bar.
        frameRect
    }
}

private struct SummaryUpdate {
    let summary: CompactSummary
    var nextExpiry: Date?
}

private struct CompactSummary: Equatable {
    enum Tone {
        case neutral, available, warning

        var color: Color {
            switch self {
            case .neutral: DashboardPalette.secondary
            case .available: DashboardPalette.accent
            case .warning: DashboardPalette.warning
            }
        }
    }

    let title: String
    var detail: String?
    var tone = Tone.neutral

    var accessibilityLabel: String {
        if let detail { return "GPUNotch, \(title). \(detail)." }
        return "GPUNotch, \(title)."
    }
}

@MainActor
@Observable
private final class NotchStatus {
    var summary = CompactSummary(title: "Add a server")
    var presentation = NotchPresentation.hidden
    var isExpanded: Bool { presentation == .expanded }
}

private struct NotchSurfaceView: View {
    let layout: NotchLayout
    let status: NotchStatus
    let model: DashboardModel
    let onOpen: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let heightDelta = max(1, layout.expandedFrame.height - layout.compactFrame.height)
            let expansion = min(1, max(0, Double(size.height - layout.compactFrame.height) / Double(heightDelta)))
            let cornerRadius = CGFloat(10 + 10 * expansion)

            ZStack(alignment: .top) {
                if status.isExpanded {
                    let dashboardSize = layout.dashboardContentFrame.size
                    DashboardView(model: model, background: .black, onDismiss: onDismiss)
                        .frame(width: dashboardSize.width, height: dashboardSize.height)
                        .padding(.top, layout.bridgeHeight)
                        .opacity(min(1, max(0, (expansion - 0.8) * 5)))
                        .allowsHitTesting(expansion > 0.95)
                }
                CompactNotchView(status: status, onOpen: onOpen)
                    .frame(width: size.width, height: NotchLayout.compactHeight)
                    .padding(.top, layout.bridgeHeight)
                    .opacity(max(0, 1 - expansion * 4))
                    .allowsHitTesting(status.presentation == .compact && expansion < 0.1)
                    .accessibilityHidden(status.presentation != .compact)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .background(.black)
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: cornerRadius, bottomTrailingRadius: cornerRadius))
        }
        .onExitCommand(perform: onDismiss)
    }
}

private struct CompactNotchView: View {
    let status: NotchStatus
    var onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 7) {
                NotchedChipSymbol(size: 16)
                    .foregroundStyle(status.summary.tone.color)
                Text(status.summary.title)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(DashboardPalette.primary)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(status.summary.accessibilityLabel)
        .accessibilityHint("Opens the dashboard")
        .accessibilityIdentifier("presentation.compact")
        .help(status.summary.accessibilityLabel)
    }
}
