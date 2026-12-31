import Foundation
import GPUNotchCore
import Observation
import UserNotifications

enum PresentationMode: String, Codable, CaseIterable, Identifiable {
    case automatic
    case menuBar

    var id: Self { self }
}

struct AppPreferences: Codable, Equatable {
    var presentation: PresentationMode = .automatic
    var notifyOnIdle = false
    var notifyOnProcessExit = false
    var userFilter = ""
}

enum NotificationAuthorization: Equatable, Sendable {
    case unknown
    case notDetermined
    case denied
    case granted
    case unavailable
}

enum ServerStatus: Equatable {
    case connecting
    case online
    case offline(String)
}

struct ServerRuntime {
    var snapshot: ServerSnapshot?
    var status: ServerStatus = .connecting
}

@MainActor
@Observable
final class DashboardModel {
    static let refreshRange: ClosedRange<Double> = 2...300

    private(set) var servers: [ServerConfiguration]
    private(set) var runtime: [UUID: ServerRuntime]
    private(set) var preferences: AppPreferences
    private(set) var notificationAuthorization: NotificationAuthorization = .unknown

    @ObservationIgnored private let sampler: any ServerSampling
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let notifications: any NotificationDelivering
    @ObservationIgnored private var operations: [UUID: PollingOperation] = [:]
    @ObservationIgnored private var detectors: [UUID: MonitorEventDetector] = [:]
    @ObservationIgnored private var started = false
    @ObservationIgnored private var shutdownTask: Task<Void, Never>?

    init(
        sampler: any ServerSampling = SSHMonitor(),
        defaults: UserDefaults = .standard,
        notifications: (any NotificationDelivering)? = nil
    ) {
        self.sampler = sampler
        self.defaults = defaults
        self.notifications = notifications ?? SystemNotificationDelivery()

        let savedServers = Self.load([ServerConfiguration].self, key: StorageKey.servers, from: defaults) ?? []
        var seenIDs: Set<UUID> = []
        let uniqueServers = savedServers.filter { seenIDs.insert($0.id).inserted }
        servers = uniqueServers
        runtime = Dictionary(uniqueKeysWithValues: uniqueServers.map { ($0.id, ServerRuntime()) })
        preferences = Self.load(AppPreferences.self, key: StorageKey.preferences, from: defaults) ?? AppPreferences()
    }

    func start() {
        guard !started, shutdownTask == nil else { return }
        started = true
        for server in servers {
            startPolling(server)
        }
        Task { [weak self] in await self?.refreshNotificationAuthorization() }
    }

    func shutdown() async {
        if let shutdownTask {
            await shutdownTask.value
            return
        }

        let pending = Array(operations.values)
        operations.removeAll()
        for operation in pending {
            operation.cancelPolling()
        }
        let task = Task { [sampler] in
            for operation in pending {
                await operation.task.value
            }
            await sampler.shutdown()
        }
        shutdownTask = task
        await task.value
    }

    func saveServer(_ server: ServerConfiguration) throws {
        var server = server
        server.name = server.name.trimmingCharacters(in: .whitespacesAndNewlines)
        server.sshHost = server.sshHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !server.name.isEmpty else { throw ConfigurationError.emptyName }
        guard SSHMonitor.isValidDestination(server.sshHost) else { throw ConfigurationError.invalidDestination }
        guard Self.refreshRange.contains(server.refreshInterval) else { throw ConfigurationError.invalidInterval }

        var updated = servers
        let previous: ServerConfiguration?
        if let index = updated.firstIndex(where: { $0.id == server.id }) {
            previous = updated[index]
            updated[index] = server
        } else {
            previous = nil
            updated.append(server)
        }
        defaults.set(try JSONEncoder().encode(updated), forKey: StorageKey.servers)
        servers = updated

        let destinationChanged = previous?.sshHost != server.sshHost
        if destinationChanged {
            runtime[server.id] = ServerRuntime()
            detectors.removeValue(forKey: server.id)
        }
        if started, shutdownTask == nil, destinationChanged || previous?.refreshInterval != server.refreshInterval {
            detectors.removeValue(forKey: server.id)
            startPolling(server, disconnecting: destinationChanged ? previous : nil)
        }
    }

    func removeServer(id: UUID) {
        guard let server = servers.first(where: { $0.id == id }) else { return }
        let updated = servers.filter { $0.id != id }
        guard let encoded = try? JSONEncoder().encode(updated) else { return }
        defaults.set(encoded, forKey: StorageKey.servers)
        servers = updated
        runtime.removeValue(forKey: id)
        detectors.removeValue(forKey: id)

        guard let previous = operations[id] else { return }
        previous.cancelPolling()
        let generation = UUID()
        let task = Task { [weak self, sampler] in
            await previous.task.value
            await sampler.disconnect(server)
            if self?.operations[id]?.generation == generation {
                self?.operations.removeValue(forKey: id)
            }
        }
        operations[id] = PollingOperation(generation: generation, task: task, isPolling: false)
    }

    func refreshServer(id: UUID) {
        guard started, shutdownTask == nil, let server = servers.first(where: { $0.id == id }) else { return }
        startPolling(server)
    }

    func refreshAll() {
        guard started, shutdownTask == nil else { return }
        for server in servers {
            startPolling(server)
        }
    }

    func refreshAfterWake() {
        detectors.removeAll()
        refreshAll()
    }

    func isSnapshotStale(for server: ServerConfiguration, now: Date = .now) -> Bool {
        guard let snapshot = runtime[server.id]?.snapshot else { return false }
        return Self.isStale(snapshot, now: now, interval: Self.pollingInterval(for: server))
    }

    func snapshotFreshnessDeadline(for server: ServerConfiguration) -> Date? {
        guard let snapshot = runtime[server.id]?.snapshot else { return nil }
        let maximumAge = Self.maximumSampleAge(for: Self.pollingInterval(for: server))
        return snapshot.sampledAt.addingTimeInterval(maximumAge)
    }

    func updatePreferences(_ preferences: AppPreferences) {
        var preferences = preferences
        preferences.userFilter = preferences.userFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let encoded = try? JSONEncoder().encode(preferences) else { return }
        defaults.set(encoded, forKey: StorageKey.preferences)
        self.preferences = preferences
    }

    func refreshNotificationAuthorization() async {
        notificationAuthorization = await notifications.authorization()
    }

    func requestNotificationPermission() async {
        notificationAuthorization = await notifications.requestPermission()
    }

    private func startPolling(_ server: ServerConfiguration, disconnecting olderConfiguration: ServerConfiguration? = nil) {
        let previous = operations[server.id]
        previous?.cancelPolling()
        if runtime[server.id]?.status != .online {
            runtime[server.id]?.status = .connecting
        }

        let generation = UUID()
        let interval = Self.pollingInterval(for: server)
        let task = Task { [weak self, sampler] in
            await previous?.task.value
            if let olderConfiguration {
                // A replacement may be cancelled while waiting for the previous poll to finish.
                await Task { await sampler.disconnect(olderConfiguration) }.value
            }

            var delay = interval
            while !Task.isCancelled, self != nil {
                let succeeded: Bool
                do {
                    let snapshot = try await sampler.sample(server)
                    guard !Task.isCancelled,
                          let accepted = self?.record(snapshot, for: server.id, generation: generation, interval: interval) else {
                        return
                    }
                    succeeded = accepted
                } catch {
                    guard !Task.isCancelled, let self else { return }
                    self.recordFailure(error.localizedDescription, for: server.id, generation: generation)
                    succeeded = false
                }

                delay = succeeded ? interval : min(delay * 2, max(interval, 60))
                do {
                    try await Task.sleep(for: .seconds(delay))
                } catch {
                    return
                }
            }
        }
        operations[server.id] = PollingOperation(generation: generation, task: task, isPolling: true)
    }

    private func record(_ snapshot: ServerSnapshot, for id: UUID, generation: UUID, interval: Double) -> Bool? {
        guard operations[id]?.generation == generation, let current = runtime[id] else { return nil }
        let now = Date()
        let previousIsStale = current.snapshot.map { Self.isStale($0, now: now, interval: interval) } ?? false
        let isNewer = current.snapshot.map { $0.sampledAt < snapshot.sampledAt } ?? true
        guard !Self.isStale(snapshot, now: now, interval: interval), previousIsStale || isNewer else {
            recordFailure("The SSH sample timestamp is stale.", for: id, generation: generation)
            return false
        }

        runtime[id] = ServerRuntime(snapshot: snapshot, status: .online)
        var detector = detectors[id] ?? MonitorEventDetector()
        if previousIsStale {
            detector.reset()
        }
        let events = detector.observe(snapshot)
        detectors[id] = detector

        if notificationAuthorization == .granted, let server = servers.first(where: { $0.id == id }) {
            deliver(events, serverName: server.name)
        }
        return true
    }

    private func recordFailure(_ message: String, for id: UUID, generation: UUID) {
        guard operations[id]?.generation == generation else { return }
        runtime[id]?.status = .offline(message)
        detectors.removeValue(forKey: id)
    }

    private func deliver(_ events: [MonitorEvent], serverName: String) {
        for event in events {
            switch event {
            case let .gpuBecameIdle(_, index, name) where preferences.notifyOnIdle:
                notifications.deliver(title: "\(serverName) · GPU \(index) is idle", body: name)
            case let .processEnded(pid, user, name) where preferences.notifyOnProcessExit:
                guard preferences.userFilter.isEmpty || preferences.userFilter == user else { continue }
                let owner = user.map { " · \($0)" } ?? ""
                notifications.deliver(title: "\(serverName) · GPU process ended", body: "\(name) (PID \(pid))\(owner)")
            default:
                continue
            }
        }
    }

    private static func load<Value: Decodable>(_ type: Value.Type, key: String, from defaults: UserDefaults) -> Value? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func pollingInterval(for server: ServerConfiguration) -> Double {
        refreshRange.contains(server.refreshInterval) ? server.refreshInterval : 5
    }

    private static func isStale(_ snapshot: ServerSnapshot, now: Date, interval: Double) -> Bool {
        let age = abs(now.timeIntervalSince(snapshot.sampledAt))
        return !age.isFinite || age >= maximumSampleAge(for: interval)
    }

    private static func maximumSampleAge(for interval: Double) -> Double {
        max(interval * 3, 15)
    }

    private enum StorageKey {
        static let servers = "GPUNotch.servers"
        static let preferences = "GPUNotch.preferences"
    }

    private struct PollingOperation {
        let generation: UUID
        let task: Task<Void, Never>
        let isPolling: Bool

        func cancelPolling() {
            if isPolling { task.cancel() }
        }
    }

    private enum ConfigurationError: LocalizedError {
        case emptyName
        case invalidDestination
        case invalidInterval

        var errorDescription: String? {
            switch self {
            case .emptyName: "Enter a display name for the server."
            case .invalidDestination: "Enter a valid SSH config alias, hostname, or user@hostname."
            case .invalidInterval: "Choose a refresh interval between 2 and 300 seconds."
            }
        }
    }
}

@MainActor
protocol NotificationDelivering {
    func authorization() async -> NotificationAuthorization
    func requestPermission() async -> NotificationAuthorization
    func deliver(title: String, body: String)
}

@MainActor
private final class SystemNotificationDelivery: NotificationDelivering {
    private let center: UNUserNotificationCenter?
    private let foregroundDelegate = ForegroundNotificationDelegate()

    init() {
        let bundle = Bundle.main
        if bundle.bundleURL.pathExtension == "app", bundle.bundleIdentifier != nil {
            let center = UNUserNotificationCenter.current()
            center.delegate = foregroundDelegate
            self.center = center
        } else {
            center = nil
        }
    }

    func authorization() async -> NotificationAuthorization {
        guard let center else { return .unavailable }
        return await withCheckedContinuation { continuation in
            center.getNotificationSettings { @Sendable settings in
                let authorization: NotificationAuthorization
                switch settings.authorizationStatus {
                case .notDetermined: authorization = .notDetermined
                case .denied: authorization = .denied
                case .authorized, .provisional: authorization = .granted
                @unknown default: authorization = .unknown
                }
                continuation.resume(returning: authorization)
            }
        }
    }

    func requestPermission() async -> NotificationAuthorization {
        guard let center else { return .unavailable }
        let requestCompleted = await withCheckedContinuation { continuation in
            center.requestAuthorization(options: [.alert, .sound]) { @Sendable _, error in
                continuation.resume(returning: error == nil)
            }
        }
        guard requestCompleted else { return .unavailable }
        return await authorization()
    }

    func deliver(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        center?.add(request, withCompletionHandler: nil)
    }
}

private final class ForegroundNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}
