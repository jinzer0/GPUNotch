import Foundation
@testable import GPUNotchApp
import GPUNotchCore
import Testing

@MainActor
struct DashboardModelTests {
    @Test
    func serverConfigurationAndPreferencesRestoreFromDefaults() throws {
        let suiteName = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let notifications = RecordingNotifications()
        let sampler = ScriptedSampler([:])
        let model = DashboardModel(sampler: sampler, defaults: defaults, notifications: notifications)
        let server = ServerConfiguration(name: "  Lab  ", sshHost: " lab-gpu ", refreshInterval: 10)
        try model.saveServer(server)
        model.updatePreferences(AppPreferences(presentation: .menuBar, notifyOnIdle: true, userFilter: " alice "))

        #expect(throws: (any Error).self) {
            try model.saveServer(ServerConfiguration(name: "Invalid", sshHost: "-oProxyCommand=foo"))
        }
        #expect(throws: (any Error).self) {
            try model.saveServer(ServerConfiguration(name: "Invalid", sshHost: "lab-gpu", refreshInterval: .infinity))
        }

        let restored = DashboardModel(sampler: sampler, defaults: defaults, notifications: notifications)
        #expect(restored.servers == [ServerConfiguration(id: server.id, name: "Lab", sshHost: "lab-gpu", refreshInterval: 10)])
        #expect(restored.runtime[server.id]?.status == .connecting)
        #expect(restored.runtime[server.id]?.snapshot == nil)
        #expect(restored.preferences == AppPreferences(presentation: .menuBar, notifyOnIdle: true, userFilter: "alice"))

        restored.removeServer(id: server.id)
        let reloaded = DashboardModel(sampler: sampler, defaults: defaults, notifications: notifications)
        #expect(reloaded.servers.isEmpty)
        #expect(reloaded.runtime.isEmpty)
    }

    @Test
    func pollingRetainsDataThroughFailuresAndSuppressesAlertsUntilFreshTransitions() async throws {
        let suiteName = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let server = ServerConfiguration(name: "Lab", sshHost: "lab-gpu")
        let time = Date.now.addingTimeInterval(-5)
        let processes = [
            GPUProcess(pid: 15, user: "alice", name: "python", memoryUsedMiB: nil),
            GPUProcess(pid: 16, user: "bob", name: "julia", memoryUsedMiB: nil),
        ]
        let running: [Int: ProcessLiveness] = [
            15: .running(user: "alice", elapsedSeconds: 200),
            16: .running(user: "bob", elapsedSeconds: 100),
        ]
        let exited: [Int: ProcessLiveness] = [15: .exited, 16: .exited]
        let first = snapshot(time, utilization: 90, processes: processes, liveness: running)
        let recovered = snapshot(time.addingTimeInterval(1), liveness: exited)
        let busyAgain = snapshot(time.addingTimeInterval(2), utilization: 90, processes: processes, liveness: running)
        let idleAgain = snapshot(time.addingTimeInterval(3), liveness: exited)
        let sampler = ScriptedSampler([
            server.id: [.success(first), .failure(.offline), .success(recovered), .success(busyAgain), .success(idleAgain), .success(first)],
        ])
        let notifications = RecordingNotifications()
        let model = DashboardModel(sampler: sampler, defaults: defaults, notifications: notifications)
        try model.saveServer(server)
        model.updatePreferences(AppPreferences(notifyOnIdle: true, notifyOnProcessExit: true, userFilter: "alice"))
        await model.refreshNotificationAuthorization()
        model.start()

        #expect(await eventually { model.runtime[server.id]?.snapshot == first })
        #expect(notifications.messages.isEmpty)

        model.refreshServer(id: server.id)
        #expect(await eventually { model.runtime[server.id]?.status == .offline("Connection failed") })
        #expect(model.runtime[server.id]?.snapshot == first)
        #expect(notifications.messages.isEmpty)
        #expect(model.isSnapshotStale(for: server, now: time.addingTimeInterval(16)))

        model.refreshServer(id: server.id)
        #expect(await eventually { model.runtime[server.id]?.snapshot == recovered })
        #expect(model.runtime[server.id]?.status == .online)
        #expect(notifications.messages.isEmpty)

        model.refreshServer(id: server.id)
        #expect(await eventually { model.runtime[server.id]?.snapshot == busyAgain })
        model.refreshServer(id: server.id)
        #expect(await eventually { model.runtime[server.id]?.snapshot == idleAgain })
        #expect(notifications.messages == [
            .init(title: "Lab · GPU 0 is idle", body: "A100"),
            .init(title: "Lab · GPU process ended", body: "python (PID 15) · alice"),
        ])

        model.refreshServer(id: server.id)
        #expect(await eventually {
            if case .offline = model.runtime[server.id]?.status { return true }
            return false
        })
        #expect(model.runtime[server.id]?.snapshot == idleAgain)
        #expect(notifications.messages.count == 2)
        await model.shutdown()
    }

    @Test
    func connectionReplacementDiscardsOldResultsWithoutBlockingOtherServers() async throws {
        let suiteName = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var edited = ServerConfiguration(name: "Editable", sshHost: "original")
        let other = ServerConfiguration(name: "Other", sshHost: "other")
        let time = Date.now.addingTimeInterval(-3)
        let obsolete = snapshot(time, utilization: 99)
        let otherSnapshot = snapshot(time.addingTimeInterval(1))
        let replacement = snapshot(time.addingTimeInterval(2), utilization: 30)
        let sampler = GatedSampler(obsolete: obsolete, other: otherSnapshot, replacement: replacement)
        let model = DashboardModel(sampler: sampler, defaults: defaults, notifications: RecordingNotifications())
        try model.saveServer(edited)
        try model.saveServer(other)
        model.start()

        #expect(await eventually { await sampler.isWaiting })
        #expect(await eventually { model.runtime[other.id]?.snapshot == otherSnapshot })
        #expect(model.runtime[edited.id]?.snapshot == nil)
        edited.sshHost = "replacement"
        try model.saveServer(edited)
        await sampler.releaseOriginal()

        #expect(await eventually { model.runtime[edited.id]?.snapshot == replacement })
        #expect(await sampler.disconnectedHosts == ["original"])
        model.removeServer(id: edited.id)
        #expect(model.runtime[edited.id] == nil)
        await model.shutdown()
        #expect(await sampler.disconnectedHosts == ["original", "replacement"])
    }

    private func eventually(_ condition: @MainActor () async -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while ContinuousClock.now < deadline {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return await condition()
    }

    private func snapshot(
        _ time: Date,
        utilization: Double = 0,
        processes: [GPUProcess] = [],
        liveness: [Int: ProcessLiveness] = [:]
    ) -> ServerSnapshot {
        let gpu = GPUReading(id: "GPU-0", index: 0, name: "A100", utilizationPercent: utilization,
                             memoryUsedMiB: nil, memoryTotalMiB: nil, temperatureCelsius: nil,
                             powerWatts: nil, processes: processes)
        return ServerSnapshot(sampledAt: time, gpus: [gpu], processLiveness: liveness)
    }
}

private actor ScriptedSampler: ServerSampling {
    enum SampleError: LocalizedError {
        case offline

        var errorDescription: String? { "Connection failed" }
    }

    var results: [UUID: [Result<ServerSnapshot, SampleError>]]

    init(_ results: [UUID: [Result<ServerSnapshot, SampleError>]]) {
        self.results = results
    }

    func sample(_ server: ServerConfiguration) throws -> ServerSnapshot {
        guard let script = results[server.id], let next = script.first else { throw SampleError.offline }
        results[server.id] = Array(script.dropFirst())
        return try next.get()
    }
}

private actor GatedSampler: ServerSampling {
    private let obsolete: ServerSnapshot
    private let other: ServerSnapshot
    private let replacement: ServerSnapshot
    private var originalContinuation: CheckedContinuation<ServerSnapshot, Never>?
    private var released = false
    private(set) var disconnectedHosts: [String] = []

    var isWaiting: Bool { originalContinuation != nil }

    init(obsolete: ServerSnapshot, other: ServerSnapshot, replacement: ServerSnapshot) {
        self.obsolete = obsolete
        self.other = other
        self.replacement = replacement
    }

    func sample(_ server: ServerConfiguration) async -> ServerSnapshot {
        switch server.sshHost {
        case "original" where !released:
            return await withCheckedContinuation { originalContinuation = $0 }
        case "original": return obsolete
        case "other": return other
        default: return replacement
        }
    }

    func releaseOriginal() {
        released = true
        originalContinuation?.resume(returning: obsolete)
        originalContinuation = nil
    }

    func disconnect(_ server: ServerConfiguration) {
        disconnectedHosts.append(server.sshHost)
    }
}

@MainActor
private final class RecordingNotifications: NotificationDelivering {
    struct Message: Equatable {
        let title: String
        let body: String
    }

    private(set) var messages: [Message] = []

    func authorization() async -> NotificationAuthorization { .granted }
    func requestPermission() async -> NotificationAuthorization { .granted }

    func deliver(title: String, body: String) {
        messages.append(Message(title: title, body: body))
    }
}
