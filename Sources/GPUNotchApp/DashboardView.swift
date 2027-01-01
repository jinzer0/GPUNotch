import AppKit
import GPUNotchCore
import SwiftUI

struct DashboardView: View {
    private enum Page {
        case dashboard
        case server(ServerConfiguration?)
        case preferences
    }

    let model: DashboardModel
    let background: Color
    let onDismiss: () -> Void
    @ViewState private var page = Page.dashboard

    init(model: DashboardModel, background: Color = DashboardPalette.background, onDismiss: @escaping () -> Void = {}) {
        self.model = model
        self.background = background
        self.onDismiss = onDismiss
    }

    var body: some View {
        VStack(spacing: 0) {
            switch page {
            case .dashboard:
                dashboard
            case .server(let server):
                DashboardServerEditor(
                    server: server,
                    save: model.saveServer,
                    remove: model.removeServer,
                    onClose: showDashboard
                )
                .id(server?.id)
            case .preferences:
                DashboardPreferences(model: model, onClose: showDashboard)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(DashboardPalette.primary)
        .background(background)
        .environment(\.colorScheme, .dark)
        .tint(DashboardPalette.accent)
    }

    private var dashboard: some View {
        VStack(spacing: 0) {
            header
            DashboardDivider()

            if model.servers.isEmpty {
                ScrollView {
                    emptyState
                }
                .frame(maxHeight: .infinity)
            } else {
                TimelineView(.periodic(from: .now, by: 2)) { context in
                    ScrollView {
                        serverList(at: context.date)
                    }
                    .scrollIndicators(.automatic)
                }
                .frame(maxHeight: .infinity)
            }

            DashboardDivider()
            footer
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            DashboardEmblem(size: 34, symbolSize: 17)
                .accessibilityHidden(true)
            Text("GPUNotch")
                .font(.system(size: 19, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            DashboardIconButton(label: "Refresh all servers", symbol: "arrow.clockwise") {
                model.refreshAll()
            }
            .accessibilityIdentifier("dashboard.refreshAll")
            .disabled(model.servers.isEmpty)
            DashboardIconButton(label: "Preferences", symbol: "gearshape") {
                page = .preferences
            }
            .accessibilityIdentifier("dashboard.preferences")
            DashboardIconButton(label: "Close dashboard", symbol: "xmark") {
                onDismiss()
            }
            .accessibilityIdentifier("dashboard.close")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
    }

    private var emptyState: some View {
        VStack(spacing: 0) {
            DashboardEmblem(size: 70, symbolSize: 29)
                .padding(.bottom, 19)
                .accessibilityHidden(true)
            Text("Connect a GPU server")
                .font(.system(size: 21, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Add an SSH host to monitor its NVIDIA GPUs and running processes.")
                .font(.system(size: 13))
                .foregroundStyle(DashboardPalette.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .frame(maxWidth: 250)
                .padding(.top, 8)
                .padding(.bottom, 20)
            Button {
                page = .server(nil)
            } label: {
                Label("Add server", systemImage: "plus")
            }
            .buttonStyle(DashboardActionStyle(prominent: true))
            .accessibilityIdentifier("dashboard.addServer")
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.vertical, 58)
    }

    private func serverList(at date: Date) -> some View {
        let servers = model.servers.map {
            DashboardServerState(
                configuration: $0,
                runtime: model.runtime[$0.id],
                stale: model.isSnapshotStale(for: $0, now: date)
            )
        }

        return LazyVStack(spacing: 12) {
            DashboardSummary(servers: servers)
            HStack {
                Text("Servers")
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    page = .server(nil)
                } label: {
                    Label("Add server", systemImage: "plus")
                }
                .buttonStyle(DashboardActionStyle())
                .accessibilityIdentifier("dashboard.addServer")
            }
            .padding(.top, 3)

            ForEach(servers) { server in
                DashboardServerCard(
                    server: server,
                    refresh: { model.refreshServer(id: server.id) },
                    edit: { page = .server(server.configuration) }
                )
            }
        }
        .padding(16)
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("Quit GPUNotch", systemImage: "power")
            }
            .buttonStyle(DashboardActionStyle())
            .accessibilityIdentifier("dashboard.quit")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func showDashboard() {
        page = .dashboard
    }
}

struct DashboardServerState: Identifiable {
    let configuration: ServerConfiguration
    let runtime: ServerRuntime?
    let stale: Bool

    var id: UUID { configuration.id }

    var status: Status {
        switch runtime?.status {
        case .connecting, nil: .connecting
        case .online: stale ? .stale : .online
        case .offline(let message): .offline(message)
        }
    }

    enum Status {
        case connecting
        case online
        case stale
        case offline(String)

        var title: String {
            switch self {
            case .connecting: "Connecting"
            case .online: "Online"
            case .stale: "Stale"
            case .offline: "Offline"
            }
        }

        var color: Color {
            switch self {
            case .connecting: DashboardPalette.secondary
            case .online: DashboardPalette.accent
            case .stale: DashboardPalette.warning
            case .offline: DashboardPalette.danger
            }
        }
    }
}

private struct DashboardSummary: View {
    let servers: [DashboardServerState]

    var body: some View {
        let online = servers.filter {
            if case .online = $0.status { return true }
            return false
        }
        let idleStates = online.compactMap { $0.runtime?.snapshot }.flatMap { snapshot in
            snapshot.gpus.map { $0.isIdle(processDataAvailable: snapshot.processDataAvailable) }
        }
        let availableStates = idleStates.compactMap { $0 }
        let idleCount = availableStates.filter { $0 }.count
        let unknownCount = idleStates.count - availableStates.count

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 13) {
                metric(
                    "Idle GPUs",
                    value: availableStates.isEmpty ? "—" : String(idleCount),
                    symbol: "circle.dotted",
                    tint: DashboardPalette.accent
                )
                summaryDivider
                metric(
                    "Busy GPUs",
                    value: availableStates.isEmpty ? "—" : String(availableStates.count - idleCount),
                    symbol: "bolt",
                    tint: DashboardPalette.primary
                )
                summaryDivider
                metric(
                    "Servers online",
                    value: "\(online.count)/\(servers.count)",
                    symbol: "server.rack",
                    tint: DashboardPalette.primary
                )
            }

            if unknownCount > 0 {
                Text("\(unknownCount) GPU status unknown")
                    .font(.system(size: 11))
                    .foregroundStyle(DashboardPalette.secondary)
            }
        }
        .padding(13)
        .background {
            RoundedRectangle(cornerRadius: 13)
                .fill(
                    LinearGradient(
                        colors: [DashboardPalette.summary, DashboardPalette.surface],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .strokeBorder(DashboardPalette.border, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Live summary")
    }

    private var summaryDivider: some View {
        Rectangle()
            .fill(DashboardPalette.border)
            .frame(width: 1, height: 32)
            .accessibilityHidden(true)
    }

    private func metric(_ title: String, value: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
            Label(title, systemImage: symbol)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(DashboardPalette.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value == "—" ? "Unavailable" : value)
    }
}
