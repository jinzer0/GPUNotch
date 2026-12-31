import Foundation
import GPUNotchCore
import SwiftUI

struct DashboardServerEditor: View {
    let server: ServerConfiguration?
    let save: (ServerConfiguration) throws -> Void
    let remove: (UUID) -> Void
    let onClose: () -> Void

    @ViewState private var name: String
    @ViewState private var sshHost: String
    @ViewState private var refreshInterval: String
    @ViewState private var errorMessage: String?
    @ViewState private var confirmingRemoval = false

    init(
        server: ServerConfiguration?,
        save: @escaping (ServerConfiguration) throws -> Void,
        remove: @escaping (UUID) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.server = server
        self.save = save
        self.remove = remove
        self.onClose = onClose
        _name = State(initialValue: server?.name ?? "")
        _sshHost = State(initialValue: server?.sshHost ?? "")
        _refreshInterval = State(initialValue: (server?.refreshInterval ?? 5).formatted(Self.intervalFormat))
    }

    var body: some View {
        DashboardSubpage(title: server == nil ? "Add server" : "Edit server", onClose: onClose) {
            VStack(alignment: .leading, spacing: 16) {
                DashboardFormSection(title: "Connection") {
                    field("Name", sample: "Training server", value: $name, identifier: "dashboard.server.name")
                    field("SSH host", sample: "gpu-lab or user@hostname", value: $sshHost, identifier: "dashboard.server.sshHost")
                    Text("Use a host or alias from your SSH config.")
                        .font(.system(size: 11))
                        .foregroundStyle(DashboardPalette.secondary)
                }

                DashboardFormSection(title: "Polling") {
                    field(
                        "Refresh interval (seconds)",
                        sample: "5",
                        value: $refreshInterval,
                        identifier: "dashboard.server.refreshInterval"
                    )
                    Text("From \(Self.intervalRangeDescription).")
                        .font(.system(size: 11))
                        .foregroundStyle(DashboardPalette.secondary)
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(DashboardPalette.danger)
                        .accessibilityIdentifier("dashboard.server.validation")
                }

                if confirmingRemoval, let server {
                    removalOptions(for: server)
                } else {
                    actions
                }
            }
            .onSubmit {
                if !confirmingRemoval { saveServer() }
            }
        }
    }

    private func field(_ title: String, sample: String, value: Binding<String>, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DashboardPalette.secondary)
                .accessibilityHidden(true)
            TextField(title, text: value, prompt: Text(sample))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier)
        }
    }

    private var actions: some View {
        HStack(spacing: 7) {
            if server != nil {
                Button("Remove server") { confirmingRemoval = true }
                    .buttonStyle(DashboardActionStyle(tint: DashboardPalette.danger))
                    .accessibilityIdentifier("dashboard.server.remove")
            }
            Spacer()
            Button("Cancel", action: onClose)
                .buttonStyle(DashboardActionStyle())
                .accessibilityIdentifier("dashboard.server.cancel")
            Button("Save server", action: saveServer)
                .buttonStyle(DashboardActionStyle(prominent: true))
                .accessibilityIdentifier("dashboard.server.save")
        }
    }

    private func removalOptions(for server: ServerConfiguration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Stop monitoring \(server.name)?")
                .font(.system(size: 12, weight: .semibold))
            HStack(spacing: 7) {
                Spacer()
                Button("Keep server") { confirmingRemoval = false }
                    .buttonStyle(DashboardActionStyle())
                    .accessibilityIdentifier("dashboard.server.keep")
                Button("Remove server", role: .destructive) {
                    remove(server.id)
                    onClose()
                }
                .buttonStyle(DashboardActionStyle(tint: DashboardPalette.danger))
                .accessibilityIdentifier("dashboard.server.confirmRemoval")
            }
        }
        .padding(10)
        .background(DashboardPalette.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }

    private func saveServer() {
        let trimmed = refreshInterval.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
        guard let interval = Double(normalized), DashboardModel.refreshRange.contains(interval)
        else {
            errorMessage = "Enter a refresh interval from \(Self.intervalRangeDescription)."
            return
        }
        do {
            try save(ServerConfiguration(
                id: server?.id ?? UUID(),
                name: name,
                sshHost: sshHost,
                refreshInterval: interval
            ))
            onClose()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static let intervalFormat = FloatingPointFormatStyle<Double>.number
        .grouping(.never)
        .precision(.fractionLength(0...12))

    private static var intervalRangeDescription: String {
        let range = DashboardModel.refreshRange
        return "\(range.lowerBound.formatted()) to \(range.upperBound.formatted()) seconds"
    }
}

struct DashboardPreferences: View {
    let model: DashboardModel
    let onClose: () -> Void

    @ViewState private var requestingNotifications = false

    var body: some View {
        DashboardSubpage(title: "Preferences", onClose: onClose) {
            VStack(alignment: .leading, spacing: 18) {
                DashboardFormSection(title: "Presentation") {
                    Picker("Presentation", selection: preference(\.presentation)) {
                        Text("Automatic").tag(PresentationMode.automatic)
                        Text("Menu Bar").tag(PresentationMode.menuBar)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityLabel("Presentation")
                    .accessibilityIdentifier("dashboard.preferences.presentation")
                    Text(presentationHint)
                        .font(.system(size: 11))
                        .foregroundStyle(DashboardPalette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                DashboardFormSection(title: "Notifications") {
                    notificationToggle("GPU becomes idle", keyPath: \.notifyOnIdle, identifier: "dashboard.preferences.notifyIdle")
                    notificationToggle("GPU process exits", keyPath: \.notifyOnProcessExit, identifier: "dashboard.preferences.notifyExit")
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Process owner")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DashboardPalette.secondary)
                            .accessibilityHidden(true)
                        TextField("Process owner", text: preference(\.userFilter), prompt: Text("All users"))
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Process owner")
                            .accessibilityIdentifier("dashboard.preferences.processOwner")
                        Text("Applies to process exit alerts. Enter the exact remote username, or leave empty for all users.")
                            .font(.system(size: 11))
                            .foregroundStyle(DashboardPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    DashboardDivider()
                    notificationAccess
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
    }

    private var presentationHint: String {
        if model.preferences.presentation == .menuBar {
            return "Show GPU status in the menu bar."
        }
        return "Use the notch when available and the menu bar on other displays."
    }

    private func notificationToggle(
        _ title: String,
        keyPath: WritableKeyPath<AppPreferences, Bool>,
        identifier: String
    ) -> some View {
        HStack {
            Text(title)
                .accessibilityHidden(true)
            Spacer()
            Toggle(title, isOn: preference(keyPath))
                .labelsHidden()
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier)
        }
    }

    private var notificationAccess: some View {
        HStack(alignment: .center, spacing: 8) {
            Label(notificationStatus, systemImage: "bell")
                .font(.system(size: 11))
                .foregroundStyle(DashboardPalette.secondary)
                .accessibilityIdentifier("dashboard.preferences.notificationStatus")
            if model.notificationAuthorization == .notDetermined {
                Spacer(minLength: 0)
                Button("Enable notifications") {
                    requestingNotifications = true
                    Task {
                        await model.requestNotificationPermission()
                        requestingNotifications = false
                    }
                }
                .buttonStyle(DashboardActionStyle(tint: DashboardPalette.accent))
                .disabled(requestingNotifications)
                .accessibilityIdentifier("dashboard.preferences.enableNotifications")
            }
        }
    }

    private var notificationStatus: String {
        switch model.notificationAuthorization {
        case .unknown: "Checking notification permission…"
        case .notDetermined: "Permission required"
        case .denied: "Enable GPUNotch in System Settings → Notifications."
        case .granted: "Notifications allowed"
        case .unavailable: "Notification permission unavailable"
        }
    }

    private func preference<Value>(_ keyPath: WritableKeyPath<AppPreferences, Value>) -> Binding<Value> {
        Binding {
            model.preferences[keyPath: keyPath]
        } set: { value in
            var updated = model.preferences
            updated[keyPath: keyPath] = value
            model.updatePreferences(updated)
        }
    }
}
