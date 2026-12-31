import AppKit
import CoreGraphics
import GPUNotchCore
import Observation
import SwiftUI

@MainActor
final class PresentationController: NSObject, NSWindowDelegate, NSPopoverDelegate {
    private static let compactSize = CGSize(width: 192, height: 29)
    private static let dashboardSize = CGSize(width: 420, height: 520)

    private let model: DashboardModel
    private let compactStatus = CompactStatus()
    private var observationID: UUID?
    private var environmentObservers: [(NotificationCenter, any NSObjectProtocol)] = []
    private var expiryTask: Task<Void, Never>?
    private var presentationMode: PresentationMode?

    private var compactPanel: NotchPanel?
    private var dashboardPanel: NotchPanel?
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
            button.image = NSImage(systemSymbolName: "cpu", accessibilityDescription: "GPUNotch")
            button.image?.isTemplate = true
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

        closeNotchDashboard()
        compactPanel?.close()
        compactPanel = nil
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
                self.closeNotchDashboard()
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
        if compactStatus.summary != update.summary {
            compactStatus.summary = update.summary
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
        guard let placement = notchPlacement else {
            closeNotchDashboard()
            compactPanel?.close()
            compactPanel = nil
            return
        }

        guard menuPopover == nil, dashboardPanel == nil else {
            compactPanel?.orderOut(nil)
            return
        }

        let frame = placement.frame(for: Self.compactSize)
        let panel: NotchPanel
        if let compactPanel {
            panel = compactPanel
            if panel.frame != frame { panel.setFrame(frame, display: true) }
        } else {
            panel = NotchPanel(frame: frame, acceptsKeyboard: false)
            panel.setAccessibilityLabel("GPUNotch summary")
            let host = NSHostingView(rootView: CompactNotchView(status: compactStatus) { [weak self] in
                self?.openNotchDashboard()
            })
            host.sizingOptions = []
            panel.contentView = host
            compactPanel = panel
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func openNotchDashboard() {
        guard menuPopover == nil, dashboardPanel == nil, let placement = notchPlacement else { return }

        let frame = placement.frame(for: Self.dashboardSize)
        let panel = NotchPanel(frame: frame, acceptsKeyboard: true)
        panel.delegate = self
        panel.setAccessibilityLabel("GPUNotch dashboard")

        let dismiss: () -> Void = { [weak self] in self?.dismissNotchDashboard() }
        let host = NSHostingView(rootView: DashboardView(model: model, onDismiss: dismiss)
            .onExitCommand(perform: dismiss)
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 18, bottomTrailingRadius: 18)))
        host.sizingOptions = []
        panel.contentView = host

        dashboardPanel = panel
        compactPanel?.orderOut(nil)
        panel.makeKeyAndOrderFront(nil)
    }

    private func closeNotchDashboard() {
        guard let panel = dashboardPanel else { return }
        dashboardPanel = nil
        panel.delegate = nil
        panel.close()
    }

    private func dismissNotchDashboard() {
        closeNotchDashboard()
        updateNotchVisibility()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let panel = notification.object as? NotchPanel,
              panel === dashboardPanel, panel.attachedSheet == nil else { return }
        dismissNotchDashboard()
    }

    @objc private func toggleMenuDashboard() {
        if let menuPopover {
            menuPopover.performClose(nil)
            return
        }
        guard let button = statusItem?.button, let window = button.window else { return }

        closeNotchDashboard()
        compactPanel?.orderOut(nil)

        let dismiss: () -> Void = { [weak self] in self?.menuPopover?.performClose(nil) }
        let host = NSHostingController(rootView: DashboardView(model: model, onDismiss: dismiss)
            .onExitCommand(perform: dismiss))
        host.sizingOptions = []

        let popover = NSPopover()
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        popover.contentViewController = host

        var size = Self.dashboardSize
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
    private let acceptsKeyboard: Bool

    init(frame: CGRect, acceptsKeyboard: Bool) {
        self.acceptsKeyboard = acceptsKeyboard
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenNone]
    }

    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }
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
private final class CompactStatus {
    var summary = CompactSummary(title: "Add a server")
}

private struct CompactNotchView: View {
    let status: CompactStatus
    var onOpen: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                Image(systemName: "cpu")
                    .foregroundStyle(status.summary.tone.color)
                Text(status.summary.title)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(DashboardPalette.secondary)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(DashboardPalette.primary)
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(hovering ? DashboardPalette.control : .black)
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(status.summary.accessibilityLabel)
        .accessibilityHint("Opens the dashboard")
        .accessibilityIdentifier("presentation.compact")
        .help(status.summary.accessibilityLabel)
    }
}
