import Foundation

public enum MonitorEvent: Equatable, Sendable {
    case gpuBecameIdle(id: String, index: Int, name: String)
    case processEnded(pid: Int, user: String?, name: String)
}

extension GPUReading {
    /// A GPU is idle when its utilization is low and it has no listed compute processes.
    /// Returns nil if either measurement is unavailable.
    public func isIdle(processDataAvailable: Bool, thresholdPercent: Double = 5) -> Bool? {
        guard processDataAvailable,
              let utilizationPercent,
              (0...100).contains(utilizationPercent),
              (0...100).contains(thresholdPercent) else {
            return nil
        }
        return utilizationPercent <= thresholdPercent && processes.isEmpty
    }
}

/// Compares consecutive samples from one server. Reset it after an interruption in polling.
public struct MonitorEventDetector: Sendable {
    private struct ProcessAge: Sendable {
        let seconds: Int
        let sampledAt: Date

        func isConsistent(with other: Self) -> Bool {
            let timePassed = other.sampledAt.timeIntervalSince(sampledAt)
            let ageIncrease = Double(other.seconds) - Double(seconds)
            // procps reports whole seconds and the GPU sample is timed separately.
            return ageIncrease >= 0 && abs(ageIncrease - timePassed) <= 2
        }
    }

    private struct TrackedProcess: Sendable {
        let user: String
        var name: String
        var age: ProcessAge?
    }

    private let idleThresholdPercent: Double
    private var lastSampledAt: Date?
    private var previousSnapshot: ServerSnapshot?
    private var trackedProcesses: [Int: TrackedProcess] = [:]

    public init(idleThresholdPercent: Double = 5) {
        self.idleThresholdPercent = idleThresholdPercent
    }

    public mutating func reset() {
        lastSampledAt = nil
        previousSnapshot = nil
        trackedProcesses.removeAll()
    }

    public mutating func observe(_ snapshot: ServerSnapshot) -> [MonitorEvent] {
        if let lastSampledAt, snapshot.sampledAt <= lastSampledAt {
            previousSnapshot = nil
            trackedProcesses.removeAll()
            return []
        }

        let previous = previousSnapshot
        lastSampledAt = snapshot.sampledAt
        previousSnapshot = snapshot

        guard snapshot.processDataAvailable else {
            trackedProcesses.removeAll()
            return []
        }

        var events: [MonitorEvent] = []
        if let previous, previous.processDataAvailable {
            events = idleTransitions(from: previous, to: snapshot)
        }
        events.append(contentsOf: processTransitions(in: snapshot))
        return events
    }

    private func idleTransitions(from previous: ServerSnapshot, to snapshot: ServerSnapshot) -> [MonitorEvent] {
        let previousGPUs = Dictionary(previous.gpus.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var gpuIDs = Set<String>()
        var events: [MonitorEvent] = []
        for gpu in snapshot.gpus {
            guard gpuIDs.insert(gpu.id).inserted,
                  let previousGPU = previousGPUs[gpu.id],
                  previousGPU.isIdle(processDataAvailable: true, thresholdPercent: idleThresholdPercent) == false,
                  gpu.isIdle(processDataAvailable: true, thresholdPercent: idleThresholdPercent) == true else {
                continue
            }
            events.append(.gpuBecameIdle(id: gpu.id, index: gpu.index, name: gpu.name))
        }
        return events
    }

    private mutating func processTransitions(in snapshot: ServerSnapshot) -> [MonitorEvent] {
        let gpuProcesses = Dictionary(
            snapshot.gpus.flatMap { $0.processes.map { ($0.pid, $0.name) } },
            uniquingKeysWith: { first, _ in first }
        )
        var running: [Int: TrackedProcess] = [:]
        var events: [MonitorEvent] = []

        for (pid, liveness) in snapshot.processLiveness.sorted(by: { $0.key < $1.key }) {
            switch liveness {
            case .running(let user, let elapsedSeconds):
                let age = elapsedSeconds.map { ProcessAge(seconds: $0, sampledAt: snapshot.sampledAt) }
                if var process = trackedProcesses[pid] {
                    guard process.user == user else { continue }
                    if let previousAge = process.age, let age, !previousAge.isConsistent(with: age) {
                        continue
                    }
                    process.age = age ?? process.age
                    process.name = gpuProcesses[pid] ?? process.name
                    running[pid] = process
                } else if let name = gpuProcesses[pid] {
                    running[pid] = TrackedProcess(user: user, name: name, age: age)
                }
            case .exited:
                if let process = trackedProcesses[pid] {
                    events.append(.processEnded(pid: pid, user: process.user, name: process.name))
                }
            }
        }
        // Only a verified running process carries forward, including when it leaves the GPU list.
        trackedProcesses = running
        return events
    }
}
