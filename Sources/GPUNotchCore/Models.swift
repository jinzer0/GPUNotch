import Foundation

public struct ServerConfiguration: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var sshHost: String
    public var refreshInterval: Double

    public init(id: UUID = UUID(), name: String, sshHost: String, refreshInterval: Double = 5) {
        self.id = id
        self.name = name
        self.sshHost = sshHost
        self.refreshInterval = refreshInterval
    }
}

public struct GPUReading: Identifiable, Equatable, Sendable {
    public let id: String
    public let index: Int
    public let name: String
    public let utilizationPercent: Double?
    public let memoryUsedMiB: Double?
    public let memoryTotalMiB: Double?
    public let temperatureCelsius: Double?
    public let powerWatts: Double?
    public let processes: [GPUProcess]

    public init(
        id: String,
        index: Int,
        name: String,
        utilizationPercent: Double?,
        memoryUsedMiB: Double?,
        memoryTotalMiB: Double?,
        temperatureCelsius: Double?,
        powerWatts: Double?,
        processes: [GPUProcess]
    ) {
        self.id = id
        self.index = index
        self.name = name
        self.utilizationPercent = utilizationPercent
        self.memoryUsedMiB = memoryUsedMiB
        self.memoryTotalMiB = memoryTotalMiB
        self.temperatureCelsius = temperatureCelsius
        self.powerWatts = powerWatts
        self.processes = processes
    }
}

public struct GPUProcess: Identifiable, Equatable, Sendable {
    public var id: Int { pid }
    public let pid: Int
    public let user: String?
    public let name: String
    public let memoryUsedMiB: Double?
    public let elapsedSeconds: Int?

    public init(
        pid: Int,
        user: String?,
        name: String,
        memoryUsedMiB: Double?,
        elapsedSeconds: Int? = nil
    ) {
        self.pid = pid
        self.user = user
        self.name = name
        self.memoryUsedMiB = memoryUsedMiB
        self.elapsedSeconds = elapsedSeconds
    }
}

public enum ProcessLiveness: Equatable, Sendable {
    case running(user: String, elapsedSeconds: Int?)
    case exited
}

public struct ServerSnapshot: Equatable, Sendable {
    public let sampledAt: Date
    public let gpus: [GPUReading]
    /// Whether the compute process list was collected completely.
    public let processDataAvailable: Bool
    /// An absent PID has unknown liveness.
    public let processLiveness: [Int: ProcessLiveness]

    public init(
        sampledAt: Date = Date(),
        gpus: [GPUReading],
        processDataAvailable: Bool = true,
        processLiveness: [Int: ProcessLiveness] = [:]
    ) {
        self.sampledAt = sampledAt
        self.gpus = gpus
        self.processDataAvailable = processDataAvailable
        self.processLiveness = processLiveness
    }
}
