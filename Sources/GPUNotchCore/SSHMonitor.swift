import Darwin
import Foundation

public protocol ServerSampling: Sendable {
    func sample(_ server: ServerConfiguration) async throws -> ServerSnapshot
    func disconnect(_ server: ServerConfiguration) async
    func shutdown() async
}

public extension ServerSampling {
    func disconnect(_ server: ServerConfiguration) async {}
    func shutdown() async {}
}

public enum SSHMonitorError: LocalizedError, Equatable {
    case invalidDestination
    case sampleInProgress
    case stopped
    case socketDirectoryUnavailable
    case launchFailed(String)
    case timeout(String)
    case outputLimitExceeded(String)
    case commandFailed(command: String, status: Int32, detail: String)
    case noControlSocket

    public var errorDescription: String? {
        switch self {
        case .invalidDestination: "Enter an SSH alias, hostname, or user@host."
        case .sampleInProgress: "A sample for this server is already running."
        case .stopped: "SSH monitoring has stopped."
        case .socketDirectoryUnavailable: "Could not create a private OpenSSH socket directory."
        case .launchFailed(let detail): "Could not launch OpenSSH. \(detail)"
        case .timeout(let command): "\(command) timed out."
        case .outputLimitExceeded(let command): "\(command) exceeded the monitoring output limit."
        case .commandFailed(let command, let status, let detail):
            detail.isEmpty ? "\(command) failed (exit \(status))." : "\(command) failed (exit \(status)). \(detail)"
        case .noControlSocket: "OpenSSH did not create its control socket."
        }
    }
}

public actor SSHMonitor: ServerSampling {
    private struct Operation {
        let destination: String
        let task: Task<ServerSnapshot, Error>
    }

    private struct PIDTracking {
        let destination: String
        var visible: Set<Int> = []
    }

    private static let gpuQuery = "LC_ALL=C nvidia-smi --query-gpu=index,uuid,name,utilization.gpu,memory.used,memory.total,temperature.gpu,power.draw --format=csv,noheader,nounits"
    private static let processQuery = "LC_ALL=C nvidia-smi --query-compute-apps=gpu_uuid,pid,process_name,used_gpu_memory --format=csv,noheader,nounits"
    private static let unavailableProcessStatuses: Set<Int32> = [2, 3, 4, 13]
    private static let psBatchSize = 512
    private static let pidLimit = 4096

    private let run: @Sendable (SSHInvocation) async throws -> SSHCommandOutput
    private var connections: [UUID: SSHConnection] = [:]
    private var operations: [UUID: Operation] = [:]
    private var trackedPIDs: [UUID: PIDTracking] = [:]
    private var stopped = false

    public init() {
        run = SSHSubprocess.run
    }

    init(run: @escaping @Sendable (SSHInvocation) async throws -> SSHCommandOutput) {
        self.run = run
    }

    public static func isValidDestination(_ destination: String) -> Bool {
        normalizedDestination(destination) != nil
    }

    public func sample(_ server: ServerConfiguration) async throws -> ServerSnapshot {
        try Task.checkCancellation()
        guard !stopped else { throw SSHMonitorError.stopped }
        guard let destination = Self.normalizedDestination(server.sshHost) else {
            throw SSHMonitorError.invalidDestination
        }
        let id = server.id
        guard operations[id] == nil else { throw SSHMonitorError.sampleInProgress }
        if trackedPIDs[id]?.destination != destination {
            trackedPIDs.removeValue(forKey: id)
        }

        let task = Task { try await collect(id: id, destination: destination, interval: server.refreshInterval) }
        operations[id] = Operation(destination: destination, task: task)
        defer { operations.removeValue(forKey: id) }
        return try await withTaskCancellationHandler {
            let result = try await task.value
            try Task.checkCancellation()
            return result
        } onCancel: {
            task.cancel()
        }
    }

    public func disconnect(_ server: ServerConfiguration) async {
        guard let destination = Self.normalizedDestination(server.sshHost) else { return }
        let id = server.id
        let operation = operations[id].flatMap { $0.destination == destination ? $0 : nil }
        operation?.task.cancel()

        if trackedPIDs[id]?.destination == destination {
            trackedPIDs.removeValue(forKey: id)
        }
        let connection = connections[id].flatMap { $0.destination == destination ? $0 : nil }
        if connection != nil { connections.removeValue(forKey: id) }
        _ = await operation?.task.result
        if let connection { await close(connection) }
    }

    public func shutdown() async {
        guard !stopped else { return }
        stopped = true
        trackedPIDs.removeAll()
        let tasks = operations.values.map(\.task)
        let connections = Array(connections.values)
        self.connections.removeAll()
        for task in tasks { task.cancel() }
        for task in tasks { _ = await task.result }
        await withTaskGroup(of: Void.self) { group in
            for connection in connections {
                group.addTask { await self.close(connection) }
            }
        }
    }

    private func collect(id: UUID, destination: String, interval: Double) async throws -> ServerSnapshot {
        let connection = try await connect(id: id, destination: destination, interval: interval)
        let gpuResult = try await execute(.gpu, command: Self.gpuQuery, on: connection, id: id)
        try gpuResult.requireSuccess(.gpu)
        let sampledAt = Date()

        let processResult = try await execute(.processes, command: Self.processQuery, on: connection, id: id)
        let processCSV: String?
        let currentPIDs: [Int]
        if Self.unavailableProcessStatuses.contains(processResult.status) {
            processCSV = nil
            currentPIDs = []
        } else {
            try processResult.requireSuccess(.processes)
            do {
                currentPIDs = try NVIDIAOutputParser.processIDs(in: processResult.stdout)
                processCSV = processResult.stdout
            } catch NVIDIAOutputParser.ParseError.malformedProcessOutput {
                processCSV = nil
                currentPIDs = []
            }
        }

        var tracking = trackedPIDs[id].flatMap { $0.destination == destination ? $0 : nil }
            ?? PIDTracking(destination: destination)
        let currentSet = Set(currentPIDs)
        let untracked = currentSet.subtracting(tracking.visible).sorted()
        let ids = tracking.visible.sorted() + untracked.prefix(Self.pidLimit - tracking.visible.count)
        var observed: [Int: ProcessLiveness] = [:]
        var processMetadata: [Int: NVIDIAOutputParser.ProcessMetadata] = [:]
        for start in stride(from: 0, to: ids.count, by: Self.psBatchSize) {
            let end = min(start + Self.psBatchSize, ids.count)
            let batch = ids[start..<end]
            let list = batch.map(String.init).joined(separator: ",")
            let command = "LC_ALL=C ps -p \(list) -o pid= -o user:64= -o etimes="
            let result = try await execute(.users, command: command, on: connection, id: id)
            // procps reports an empty selection with status 1 and no output.
            let emptySelection = result.status == 1 && result.stdout.isEmpty && result.stderr.isEmpty
            guard emptySelection || result.status == 0 else { continue }

            let expected = Set(batch)
            let users = NVIDIAOutputParser.parseProcessMetadata(result.stdout)
            for (pid, metadata) in users.byPID where expected.contains(pid) {
                processMetadata[pid] = metadata
                if let user = metadata.user {
                    observed[pid] = .running(user: user, elapsedSeconds: metadata.elapsedSeconds)
                }
            }
            if users.isComplete && result.stderr.isEmpty && expected.isSuperset(of: users.byPID.keys) {
                for pid in batch where tracking.visible.contains(pid) && users.byPID[pid] == nil {
                    observed[pid] = .exited
                }
            }
        }

        let parsed = try NVIDIAOutputParser.parse(
            gpus: gpuResult.stdout,
            processes: processCSV,
            processMetadataByPID: processMetadata,
            sampledAt: sampledAt
        )
        for (pid, observation) in observed {
            switch observation {
            case .running where currentSet.contains(pid): tracking.visible.insert(pid)
            case .exited: tracking.visible.remove(pid)
            case .running: break
            }
        }
        try Task.checkCancellation()
        trackedPIDs[id] = tracking
        return ServerSnapshot(
            sampledAt: parsed.sampledAt,
            gpus: parsed.gpus,
            processDataAvailable: parsed.processDataAvailable,
            processLiveness: observed
        )
    }

    private func connect(id: UUID, destination: String, interval: Double) async throws -> SSHConnection {
        try Task.checkCancellation()
        if let existing = connections[id] {
            if existing.destination == destination && existing.hasSocket { return existing }
            connections.removeValue(forKey: id)
            await close(existing)
            try Task.checkCancellation()
        }
        let inactivityLimit = interval.isFinite ? Int(max(60, min(360, interval.rounded(.up) + 30))) : 60
        let connection = try SSHConnection(destination: destination, inactivityLimit: inactivityLimit)
        connections[id] = connection
        do {
            let result = try await run(SSHInvocation(kind: .connect, connection: connection))
            try result.requireSuccess(.connect)
            guard connection.hasSocket else { throw SSHMonitorError.noControlSocket }
            try Task.checkCancellation()
            return connection
        } catch {
            if connections[id] === connection {
                connections.removeValue(forKey: id)
                await close(connection)
            }
            throw error
        }
    }

    private func execute(
        _ kind: SSHInvocation.Kind, command: String, on connection: SSHConnection, id: UUID
    ) async throws -> SSHCommandOutput {
        try Task.checkCancellation()
        let result = try await run(SSHInvocation(kind: kind, connection: connection, command: command))
        // NVIDIA also returns 255 for internal errors. Check the master before treating it as transport loss.
        if result.status == 255 {
            let check = try await run(SSHInvocation(kind: .check, connection: connection))
            if check.status != 0 {
                if connections[id] === connection {
                    connections.removeValue(forKey: id)
                    await close(connection)
                }
                throw SSHMonitorError.commandFailed(command: "SSH connection", status: result.status, detail: result.detail)
            }
            try result.requireSuccess(kind)
        }
        return result
    }

    private func close(_ connection: SSHConnection) async {
        guard connection.hasSocket else { return }
        let run = self.run
        let invocation = SSHInvocation(kind: .close, connection: connection)
        _ = await Task.detached { try? await run(invocation) }.value
    }

    private static func normalizedDestination(_ input: String) -> String? {
        let components = input.split(separator: "@", omittingEmptySubsequences: false)
        guard (1...2).contains(components.count), let host = components.last, !host.isEmpty else { return nil }
        let user = components.count == 2 ? components.first : nil
        if let user, !isSafeName(user) { return nil }

        if isSafeName(host) { return input }
        let address = host.hasPrefix("[") && host.hasSuffix("]") ? host.dropFirst().dropLast() : host
        let scoped = address.split(separator: "%", omittingEmptySubsequences: false)
        guard (1...2).contains(scoped.count),
              scoped.count == 1 || isSafeName(scoped[1])
        else { return nil }
        var binaryAddress = in6_addr()
        guard inet_pton(AF_INET6, String(scoped[0]), &binaryAddress) == 1 else { return nil }
        return user.map { "\($0)@\(address)" } ?? String(address)
    }

    private static func isSafeName(_ value: Substring) -> Bool {
        guard !value.isEmpty, value.first != "-" else { return false }
        return value.utf8.allSatisfy { byte in
            switch byte {
            case 45, 46, 48...57, 65...90, 95, 97...122: true
            default: false
            }
        }
    }
}

final class SSHConnection: Sendable {
    let destination: String
    let directory: String
    let inactivityLimit: Int

    var socketPath: String { directory + "/s" }
    var connectLog: String { directory + "/connect.log" }
    var hasSocket: Bool { FileManager.default.fileExists(atPath: socketPath) }

    init(destination: String, inactivityLimit: Int) throws {
        self.destination = destination
        self.inactivityLimit = inactivityLimit
        // Keep the full pathname short enough for OpenSSH's temporary socket suffix.
        var template = Array("/tmp/gpunotch.XXXXXX".utf8CString)
        directory = try template.withUnsafeMutableBufferPointer { buffer in
            guard let baseAddress = buffer.baseAddress, mkdtemp(baseAddress) != nil else {
                throw SSHMonitorError.socketDirectoryUnavailable
            }
            return String(cString: baseAddress)
        }
    }

    deinit {
        try? FileManager.default.removeItem(atPath: directory)
    }
}

struct SSHInvocation: Sendable {
    enum Kind: String, Sendable {
        case connect = "SSH connection"
        case check = "SSH connection check"
        case close = "SSH disconnect"
        case gpu = "NVIDIA GPU query"
        case processes = "NVIDIA compute process query"
        case users = "Process owner lookup"

        var timeout: Duration {
            switch self {
            case .connect: .seconds(12)
            case .check, .close: .seconds(2)
            case .gpu, .processes: .seconds(8)
            case .users: .seconds(4)
            }
        }
    }

    let kind: Kind
    let connection: SSHConnection
    var command: String? = nil

    var arguments: [String] {
        var args = ["-nT", "-S", connection.socketPath, "-o", "BatchMode=yes"]
        if kind == .connect {
            args += [
                "-MNf",
                "-o", "ControlPersist=\(connection.inactivityLimit)",
                "-o", "ConnectionAttempts=1",
                "-o", "ConnectTimeout=8",
                "-o", "StrictHostKeyChecking=yes",
                "-o", "UpdateHostKeys=no",
                "-o", "ServerAliveInterval=15",
                "-o", "ServerAliveCountMax=2",
                "-o", "ClearAllForwardings=yes",
                "-o", "ForwardAgent=no",
                "-o", "ForwardX11=no",
                "-o", "PermitLocalCommand=no",
                "-o", "RemoteCommand=none",
                "-o", "Tunnel=no",
                "-o", "LogLevel=ERROR",
            ]
        } else {
            // The master has applied the user's SSH config. Force a failed proxy if its socket disappears.
            args += ["-F", "/dev/null", "-o", "ProxyCommand=/usr/bin/false"]
            if kind == .close { args += ["-O", "exit"] }
            if kind == .check { args += ["-O", "check"] }
        }
        args += ["--", connection.destination]
        if let command { args.append(command) }
        return args
    }
}

struct SSHCommandOutput: Sendable {
    let status: Int32
    var stdout = ""
    var stderr = ""

    var detail: String {
        let message = stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? stdout : stderr
        let lines = message.split(whereSeparator: \.isNewline).prefix(3).joined(separator: " ")
        return String(lines.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(350))
    }

    func requireSuccess(_ kind: SSHInvocation.Kind) throws {
        guard status == 0 else {
            throw SSHMonitorError.commandFailed(command: kind.rawValue, status: status, detail: detail)
        }
    }
}

enum SSHSubprocess {
    static func run(_ invocation: SSHInvocation) async throws -> SSHCommandOutput {
        let worker = Task.detached(priority: .utility) { try await perform(invocation) }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private static func perform(_ invocation: SSHInvocation) async throws -> SSHCommandOutput {
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ssh")
        process.arguments = invocation.arguments
        process.standardInput = FileHandle.nullDevice
        var environment = ProcessInfo.processInfo.environment
        environment["SSH_ASKPASS_REQUIRE"] = "never"
        environment["LC_ALL"] = "C"
        process.environment = environment

        if invocation.kind == .connect {
            return try await connect(process, invocation: invocation)
        }
        return try await capture(process, kind: invocation.kind)
    }

    private static func connect(
        _ process: Process, invocation: SSHInvocation
    ) async throws -> SSHCommandOutput {
        // The background master inherits stderr. A private file lets the initial command finish
        // without leaving the master holding the write end of a pipe.
        let path = invocation.connection.connectLog
        let descriptor = Darwin.open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw SSHMonitorError.socketDirectoryUnavailable }
        let log = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer {
            try? log.close()
            try? FileManager.default.removeItem(atPath: path)
        }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = log
        try await runProcess(process, kind: invocation.kind) {}
        let input = try FileHandle(forReadingFrom: URL(filePath: path))
        defer { try? input.close() }
        let data = try input.read(upToCount: 64 * 1024) ?? Data()
        return SSHCommandOutput(status: process.terminationStatus, stderr: String(decoding: data, as: UTF8.self))
    }

    private static func capture(_ process: Process, kind: SSHInvocation.Kind) async throws -> SSHCommandOutput {
        var stdout = try CapturePipe(limit: 2 * 1024 * 1024)
        var stderr = try CapturePipe(limit: 64 * 1024)
        process.standardOutput = stdout.pipe
        process.standardError = stderr.pipe
        defer {
            try? stdout.pipe.fileHandleForReading.close()
            try? stderr.pipe.fileHandleForReading.close()
        }
        try await runProcess(process, kind: kind) {
            try stdout.drain(kind)
            try stderr.drain(kind)
        }
        return SSHCommandOutput(
            status: process.terminationStatus,
            stdout: String(decoding: stdout.data, as: UTF8.self),
            stderr: String(decoding: stderr.data, as: UTF8.self)
        )
    }

    private static func runProcess(
        _ process: Process, kind: SSHInvocation.Kind, drain: () throws -> Void
    ) async throws {
        do {
            try process.run()
        } catch {
            throw SSHMonitorError.launchFailed(error.localizedDescription)
        }
        let clock = ContinuousClock()
        let deadline = clock.now + kind.timeout
        do {
            while process.isRunning {
                try Task.checkCancellation()
                guard clock.now < deadline else { throw SSHMonitorError.timeout(kind.rawValue) }
                try drain()
                try await Task.sleep(for: .milliseconds(20))
            }
            try Task.checkCancellation()
            try drain()
        } catch {
            if process.isRunning {
                process.terminate()
                // Give OpenSSH a brief opportunity to close its transport and proxy.
                await Task.detached {
                    try? await Task.sleep(for: .milliseconds(100))
                }.value
                if process.isRunning {
                    Darwin.kill(process.processIdentifier, SIGKILL)
                }
            }
            throw error
        }
    }

    private struct CapturePipe {
        let pipe = Pipe()
        let limit: Int
        var data = Data()
        private var buffer = [UInt8](repeating: 0, count: 8192)

        init(limit: Int) throws {
            self.limit = limit
            let descriptor = pipe.fileHandleForReading.fileDescriptor
            guard fcntl(descriptor, F_SETFL, O_NONBLOCK) != -1 else {
                throw SSHMonitorError.launchFailed("Could not configure an output pipe.")
            }
        }

        mutating func drain(_ kind: SSHInvocation.Kind) throws {
            let descriptor = pipe.fileHandleForReading.fileDescriptor
            for _ in 0..<64 {
                let count = buffer.withUnsafeMutableBytes { bytes in
                    Darwin.read(descriptor, bytes.baseAddress, bytes.count)
                }
                if count > 0 {
                    guard data.count + count <= limit else {
                        throw SSHMonitorError.outputLimitExceeded(kind.rawValue)
                    }
                    data.append(contentsOf: buffer.prefix(count))
                } else if count == 0 || errno == EAGAIN {
                    return
                } else if errno != EINTR {
                    throw SSHMonitorError.launchFailed("Could not read an output pipe.")
                }
            }
        }
    }
}
