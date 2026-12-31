import Foundation
import GPUNotchCore
import Testing

struct MonitorEventsTests {
    @Test
    func idleNotificationIsEmittedOnlyWhenADeviceBecomesIdle() {
        var detector = MonitorEventDetector()
        let idle = gpu(utilization: 5)
        let active = gpu(utilization: 5.1)

        #expect(detector.observe(snapshot(1, [idle])).isEmpty)
        #expect(detector.observe(snapshot(2, [active])).isEmpty)
        #expect(detector.observe(snapshot(3, [idle])) == [.gpuBecameIdle(id: "GPU-a", index: 0, name: "A100")])
        #expect(detector.observe(snapshot(4, [idle])).isEmpty)
    }

    @Test
    func lowUtilizationWithAComputeProcessIsStillActive() {
        var detector = MonitorEventDetector()
        let process = job()
        let occupied = gpu(utilization: 0, processes: [process])
        let idle = gpu(utilization: 0)

        #expect(occupied.isIdle(processDataAvailable: true) == false)
        #expect(detector.observe(snapshot(1, [occupied], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(2, [occupied], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(3, [idle], liveness: exited)) == [
            .gpuBecameIdle(id: "GPU-a", index: 0, name: "A100"),
            .processEnded(pid: 42, user: "alice", name: "python"),
        ])
    }

    @Test
    func missingUtilizationBreaksIdleContinuityButRetainsProcessEvidence() {
        var detector = MonitorEventDetector()
        let active = gpu(utilization: 80, processes: [job()])
        let unknown = gpu(utilization: nil)
        let idle = gpu(utilization: 0)

        #expect(unknown.isIdle(processDataAvailable: true) == nil)
        #expect(gpu(utilization: 101).isIdle(processDataAvailable: true) == nil)
        #expect(detector.observe(snapshot(1, [active], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(2, [unknown], liveness: exited)) == [.processEnded(pid: 42, user: "alice", name: "python")])
        #expect(detector.observe(snapshot(3, [idle])).isEmpty)
    }

    @Test
    func unavailableProcessDataBreaksContinuityForBothEvents() {
        var detector = MonitorEventDetector()
        let active = gpu(utilization: 80, processes: [job()])
        let idle = gpu(utilization: 0)

        #expect(idle.isIdle(processDataAvailable: false) == nil)
        #expect(detector.observe(snapshot(1, [active], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(2, [idle], processDataAvailable: false, liveness: exited)).isEmpty)
        #expect(detector.observe(snapshot(3, [idle], liveness: exited)).isEmpty)
        #expect(detector.observe(snapshot(4, [active], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(5, [idle], liveness: exited)) == [
            .gpuBecameIdle(id: "GPU-a", index: 0, name: "A100"),
            .processEnded(pid: 42, user: "alice", name: "python"),
        ])
    }

    @Test
    func anIndexReusedByADifferentDeviceCannotConfirmAnIdleTransition() {
        var detector = MonitorEventDetector()
        let active = gpu(utilization: 80, processes: [job()])
        let replacement = gpu(id: "GPU-b", utilization: 0)
        let originalIdle = gpu(utilization: 0)

        #expect(detector.observe(snapshot(1, [active], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(2, [replacement], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(3, [originalIdle], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(4, [active], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(5, [gpu(index: 3, utilization: 0)], liveness: exited)) == [
            .gpuBecameIdle(id: "GPU-a", index: 3, name: "A100"),
            .processEnded(pid: 42, user: "alice", name: "python"),
        ])
    }

    @Test
    func livenessCanConfirmAnExitWhenTheGPUDisappears() {
        var detector = MonitorEventDetector()
        let occupied = gpu(utilization: 80, processes: [job()])
        let replacement = gpu(id: "GPU-b", utilization: 0)

        #expect(detector.observe(snapshot(1, [occupied], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(2, [replacement], liveness: exited)) == [
            .processEnded(pid: 42, user: "alice", name: "python"),
        ])
    }

    @Test
    func aProcessOnMultipleDevicesEndsOnlyOnce() {
        var detector = MonitorEventDetector()
        let gpuA = gpu(utilization: 80)
        let gpuB = gpu(id: "GPU-b", index: 1, utilization: 80)
        let occupiedA = gpu(utilization: 80, processes: [job()])
        let occupiedB = gpu(id: "GPU-b", index: 1, utilization: 80, processes: [job()])

        #expect(detector.observe(snapshot(1, [occupiedA, occupiedB], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(2, [occupiedA, occupiedB], liveness: exited)) == [.processEnded(pid: 42, user: "alice", name: "python")])
        #expect(detector.observe(snapshot(3, [gpuA, gpuB], liveness: exited)).isEmpty)
    }

    @Test
    func aProcessCanMoveDevicesAndReleaseItsGPUWithoutEnding() {
        var detector = MonitorEventDetector()
        let gpuA = gpu(utilization: 80)
        let gpuB = gpu(id: "GPU-b", index: 1, utilization: 80)
        let occupiedA = gpu(utilization: 80, processes: [job()])
        let occupiedB = gpu(id: "GPU-b", index: 1, utilization: 80, processes: [job()])

        #expect(detector.observe(snapshot(1, [occupiedA, gpuB], liveness: running(elapsed: 60))).isEmpty)
        #expect(detector.observe(snapshot(2, [gpuA, occupiedB], liveness: running(elapsed: 61))).isEmpty)
        #expect(detector.observe(snapshot(3, [gpuA, gpuB], liveness: running(elapsed: 62))).isEmpty)
        #expect(detector.observe(snapshot(4, [gpuA, gpuB], liveness: exited)) == [.processEnded(pid: 42, user: "alice", name: "python")])
    }

    @Test(arguments: [
        [Int: ProcessLiveness](),
        [42: .running(user: "bob", elapsedSeconds: 65)],
        [42: .running(user: "alice", elapsedSeconds: 1)],
        [42: .running(user: "alice", elapsedSeconds: 61)],
    ])
    func unknownOrReusedPIDBreaksProcessContinuity(liveness: [Int: ProcessLiveness]) {
        var detector = MonitorEventDetector()
        let occupied = gpu(utilization: 80, processes: [job()])
        let unoccupied = gpu(utilization: 80)

        #expect(detector.observe(snapshot(1, [occupied], liveness: running(elapsed: 60))).isEmpty)
        #expect(detector.observe(snapshot(6, [unoccupied], liveness: liveness)).isEmpty)
        #expect(detector.observe(snapshot(7, [unoccupied], liveness: exited)).isEmpty)
    }

    @Test
    func staleSamplesAndExplicitResetsRequireAFreshBaseline() {
        var detector = MonitorEventDetector()
        let active = gpu(utilization: 80, processes: [job()])
        let idle = gpu(utilization: 0)

        #expect(detector.observe(snapshot(2, [active], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(2, [idle], liveness: exited)).isEmpty)
        #expect(detector.observe(snapshot(1, [active], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(3, [idle], liveness: exited)).isEmpty)
        #expect(detector.observe(snapshot(4, [active], liveness: running())).isEmpty)
        detector.reset()
        #expect(detector.observe(snapshot(5, [idle], liveness: exited)).isEmpty)
        #expect(detector.observe(snapshot(6, [active], liveness: running())).isEmpty)
        #expect(detector.observe(snapshot(7, [idle], liveness: exited)) == [
            .gpuBecameIdle(id: "GPU-a", index: 0, name: "A100"),
            .processEnded(pid: 42, user: "alice", name: "python"),
        ])
    }

    private func snapshot(
        _ time: TimeInterval,
        _ gpus: [GPUReading],
        processDataAvailable: Bool = true,
        liveness: [Int: ProcessLiveness] = [:]
    ) -> ServerSnapshot {
        ServerSnapshot(
            sampledAt: Date(timeIntervalSince1970: time),
            gpus: gpus,
            processDataAvailable: processDataAvailable,
            processLiveness: liveness
        )
    }

    private func gpu(id: String = "GPU-a", index: Int = 0, utilization: Double?, processes: [GPUProcess] = []) -> GPUReading {
        GPUReading(
            id: id,
            index: index,
            name: "A100",
            utilizationPercent: utilization,
            memoryUsedMiB: nil,
            memoryTotalMiB: nil,
            temperatureCelsius: nil,
            powerWatts: nil,
            processes: processes
        )
    }

    private func job() -> GPUProcess {
        GPUProcess(pid: 42, user: "alice", name: "python", memoryUsedMiB: nil)
    }

    private func running(elapsed: Int? = nil) -> [Int: ProcessLiveness] {
        [42: .running(user: "alice", elapsedSeconds: elapsed)]
    }

    private var exited: [Int: ProcessLiveness] {
        [42: .exited]
    }
}
