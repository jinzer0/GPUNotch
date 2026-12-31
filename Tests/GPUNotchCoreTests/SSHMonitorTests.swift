import Foundation
import Testing
@testable import GPUNotchCore

@Suite
struct SSHMonitorTests {
    @Test
    func validatesDestinations() {
        for valid in ["render-01", "gpu.example.net", "alice@gpu_01", "192.0.2.10", "2001:db8::1", "alice@[fe80::1%en0]"] {
            #expect(SSHMonitor.isValidDestination(valid))
        }
        for invalid in ["", "-oProxyCommand=bad", "a@-host", "@host", "a@", "a@b@c", "ssh://host",
                        "host:2222", "host;true", "host $(id)", "host\nname", "host/other", "host%unsafe",
                        "fe80::1%", "alice@[::1", "fe80::1%en0;id", "host\0name"] {
            #expect(!SSHMonitor.isValidDestination(invalid))
        }
    }

    @Test
    func reusesPrivateControlSocketAndClosesItOnDisconnect() async throws {
        let stub = SSHStub(results: [
            .processes: [SSHCommandOutput(status: 0, stdout: Self.computeProcess)],
            .users: [SSHCommandOutput(status: 0, stdout: "42 alice 7\n")],
        ])
        let monitor = SSHMonitor(run: stub.run)
        let server = ServerConfiguration(name: "GPU", sshHost: "alice@[2001:db8::1]")

        let first = try await monitor.sample(server)
        let second = try await monitor.sample(server)
        let events = await stub.events
        #expect(first.gpus.first?.processes.first?.user == "alice")
        #expect(first.processLiveness == [42: .running(user: "alice", elapsedSeconds: 7)])
        #expect(second.gpus.first?.processes.isEmpty == true)
        #expect(events.map(\.kind) == [.connect, .gpu, .processes, .users, .gpu, .processes, .users])
        let socket = try #require(events.first?.socketPath)
        let directory = URL(filePath: socket).deletingLastPathComponent().path
        let attributes = try FileManager.default.attributesOfItem(atPath: directory)
        #expect(attributes[.posixPermissions] as? Int == 0o700)
        #expect(socket.utf8.count < 60)
        #expect(events.allSatisfy { $0.socketPath == socket })
        #expect(events[0].arguments.contains("BatchMode=yes"))
        #expect(events[0].arguments.contains("StrictHostKeyChecking=yes"))
        #expect(events[0].arguments.suffix(2) == ["--", "alice@2001:db8::1"])
        #expect(events.first { $0.kind == .users }?.command == "LC_ALL=C ps -p 42 -o pid= -o user:64= -o etimes=")
        #expect(events[1].arguments.contains("ProxyCommand=/usr/bin/false"))

        await monitor.disconnect(server)
        let closed = await stub.events.last
        #expect(closed?.kind == .close)
        #expect(closed?.socketPath == socket)
        #expect(!FileManager.default.fileExists(atPath: directory))

        _ = try await monitor.sample(server)
        let reopened = await stub.events.suffix(3)
        #expect(reopened.map(\.kind) == [.connect, .gpu, .processes])
        #expect(reopened.first?.socketPath != socket)
        await monitor.shutdown()
    }

    @Test
    func onlyConfirmsExitAfterACompleteLookupForAPreviouslyVisiblePID() async throws {
        let stub = SSHStub(results: [
            .processes: [SSHCommandOutput(status: 0, stdout: Self.computeProcess)],
            .users: [
                SSHCommandOutput(status: 0, stdout: "42 alice 7\n"),
                SSHCommandOutput(status: 0, stdout: "42 alice 8\n"),
                SSHCommandOutput(status: 1, stderr: "ps: permission denied"),
                SSHCommandOutput(status: 0, stdout: "unknown output"),
                SSHCommandOutput(status: 0, stdout: "43 bob 9\n"),
                SSHCommandOutput(status: 1),
            ],
        ])
        let monitor = SSHMonitor(run: stub.run)
        let server = ServerConfiguration(name: "GPU", sshHost: "render")

        let attached = try await monitor.sample(server)
        let detached = try await monitor.sample(server)
        let failedLookup = try await monitor.sample(server)
        let malformed = try await monitor.sample(server)
        let wrongPID = try await monitor.sample(server)
        let exited = try await monitor.sample(server)
        let next = try await monitor.sample(server)
        #expect(attached.processLiveness[42] == .running(user: "alice", elapsedSeconds: 7))
        #expect(detached.gpus.first?.processes.isEmpty == true)
        #expect(detached.processLiveness[42] == .running(user: "alice", elapsedSeconds: 8))
        #expect(failedLookup.processLiveness.isEmpty)
        #expect(malformed.processLiveness.isEmpty)
        #expect(wrongPID.processLiveness.isEmpty)
        #expect(exited.processLiveness == [42: .exited])
        #expect(next.processLiveness.isEmpty)
        let lookups = await stub.events.filter { $0.kind == .users }
        #expect(lookups.count == 6)
        #expect(lookups.allSatisfy { $0.command?.contains("ps -p 42 ") == true })
        await monitor.shutdown()
    }

    @Test
    func neverReportsAnUnobservedProcessAsExited() async throws {
        let stub = SSHStub(results: [
            .processes: [SSHCommandOutput(status: 0, stdout: Self.computeProcess)],
            .users: [SSHCommandOutput(status: 1)],
        ])
        let monitor = SSHMonitor(run: stub.run)
        let server = ServerConfiguration(name: "GPU", sshHost: "render")
        let sample = try await monitor.sample(server)
        #expect(sample.gpus.first?.processes.first?.pid == 42)
        #expect(sample.gpus.first?.processes.first?.user == nil)
        #expect(sample.processLiveness.isEmpty)
        await monitor.shutdown()
    }

    @Test
    func distinguishesUnsupportedComputeQueryFromTransientDriverError() async throws {
        let stub = SSHStub(results: [
            .processes: [
                SSHCommandOutput(status: 3, stdout: "Not supported"),
                SSHCommandOutput(status: 9, stderr: "Driver is not loaded"),
            ],
        ])
        let monitor = SSHMonitor(run: stub.run)
        let server = ServerConfiguration(name: "GPU", sshHost: "render")

        let sample = try await monitor.sample(server)
        #expect(sample.gpus.first?.utilizationPercent == 68)
        #expect(!sample.processDataAvailable)
        await #expect(throws: SSHMonitorError.commandFailed(
            command: "NVIDIA compute process query", status: 9, detail: "Driver is not loaded"
        )) {
            try await monitor.sample(server)
        }
        await monitor.shutdown()
    }

    @Test
    func reconnectsOnTheNextRequestAfterTransportLoss() async throws {
        let stub = SSHStub(results: [
            .gpu: [SSHCommandOutput(status: 255, stderr: "Connection closed")],
            .check: [SSHCommandOutput(status: 255)],
        ])
        let monitor = SSHMonitor(run: stub.run)
        let server = ServerConfiguration(name: "GPU", sshHost: "render")

        await #expect(throws: SSHMonitorError.commandFailed(command: "SSH connection", status: 255, detail: "Connection closed")) {
            try await monitor.sample(server)
        }
        let firstEvents = await stub.events
        #expect(firstEvents.map(\.kind) == [.connect, .gpu, .check, .close])
        _ = try await monitor.sample(server)
        let nextEvents = await stub.events
        let sockets = nextEvents.filter { $0.kind == .connect }.map(\.socketPath)
        #expect(sockets.count == 2)
        #expect(Set(sockets).count == 2)
        await monitor.shutdown()
    }

    @Test
    func systemOpenSSHReturnsControlSocketDiagnostics() async throws {
        let connection = try SSHConnection(destination: "gpu.invalid", inactivityLimit: 60)
        let result = try await SSHSubprocess.run(SSHInvocation(kind: .check, connection: connection))
        #expect(result.status == 255)
        #expect(result.stdout.isEmpty)
        #expect(result.stderr.contains(connection.socketPath))
    }

    @Test
    func cancellationReachesTheRunningCommandAndLeavesTheMasterReusable() async throws {
        let stub = SSHStub(suspendFirstGPUQuery: true)
        let monitor = SSHMonitor(run: stub.run)
        let server = ServerConfiguration(name: "GPU", sshHost: "render")
        let task = Task { try await monitor.sample(server) }

        await stub.waitForGPUQuery()
        await #expect(throws: SSHMonitorError.sampleInProgress) { try await monitor.sample(server) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        _ = try await monitor.sample(server)
        let events = await stub.events
        #expect(events.map(\.kind) == [.connect, .gpu, .gpu, .processes])
        await monitor.shutdown()
        await #expect(throws: SSHMonitorError.stopped) { try await monitor.sample(server) }
    }

    private static let computeProcess = "GPU-123, 42, python, 1024\n"
}

private actor SSHStub {
    struct Event {
        let kind: SSHInvocation.Kind
        let socketPath: String
        let arguments: [String]
        let command: String?
    }

    private var results: [SSHInvocation.Kind: [SSHCommandOutput]]
    private var suspendFirstGPUQuery: Bool
    private var waitingForGPU: CheckedContinuation<Void, Never>?
    private(set) var events: [Event] = []

    init(results: [SSHInvocation.Kind: [SSHCommandOutput]] = [:], suspendFirstGPUQuery: Bool = false) {
        self.results = results
        self.suspendFirstGPUQuery = suspendFirstGPUQuery
    }

    func waitForGPUQuery() async {
        if events.contains(where: { $0.kind == .gpu }) { return }
        await withCheckedContinuation { waitingForGPU = $0 }
    }

    func run(_ invocation: SSHInvocation) async throws -> SSHCommandOutput {
        let kind = invocation.kind
        let socket = invocation.connection.socketPath
        events.append(Event(kind: kind, socketPath: socket, arguments: invocation.arguments, command: invocation.command))
        if kind == .gpu && suspendFirstGPUQuery {
            suspendFirstGPUQuery = false
            waitingForGPU?.resume()
            waitingForGPU = nil
            try await Task.sleep(for: .seconds(30))
        }

        if let output = results[kind]?.first {
            results[kind]?.removeFirst()
            return output
        }

        switch kind {
        case .connect:
            try Data().write(to: URL(filePath: socket))
            return SSHCommandOutput(status: 0)
        case .close:
            try FileManager.default.removeItem(atPath: socket)
            return SSHCommandOutput(status: 0)
        case .gpu:
            return SSHCommandOutput(status: 0, stdout: "0, GPU-123, NVIDIA A6000, 68, 1024, 49140, 62, 120.5\n")
        case .check, .processes, .users:
            return SSHCommandOutput(status: 0)
        }
    }
}
