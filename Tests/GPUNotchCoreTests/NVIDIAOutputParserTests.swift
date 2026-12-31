import Foundation
@testable import GPUNotchCore
import Testing

struct NVIDIAOutputParserTests {
    private let validGPU = "0, GPU-a, NVIDIA A100, 75, 1024, 40960, 48, 129.5"

    @Test
    func parsesReadingsAndJoinsProcessesByGPUUUID() throws {
        let sampledAt = Date(timeIntervalSince1970: 100)
        let gpuOutput = validGPU + "\r\n1, GPU-b, \"NVIDIA, \"\"Test\"\"\", N/A, [Not Supported], 24576, -4, [N/A]\r\n"
        let processOutput = "GPU-b, 83, \"trainer, \"\"v2\"\"\" , N/A\r\nGPU-a, 27, /usr/bin/python, 512\r\n"
        let snapshot = try NVIDIAOutputParser.parse(
            gpus: gpuOutput,
            processes: processOutput,
            users: "  27 alice 120\n  83 bob\n",
            sampledAt: sampledAt
        )

        #expect(snapshot.sampledAt == sampledAt)
        #expect(snapshot.processDataAvailable)
        #expect(snapshot.gpus == [
            GPUReading(
                id: "GPU-a", index: 0, name: "NVIDIA A100", utilizationPercent: 75,
                memoryUsedMiB: 1024, memoryTotalMiB: 40960, temperatureCelsius: 48, powerWatts: 129.5,
                processes: [GPUProcess(pid: 27, user: "alice", name: "/usr/bin/python", memoryUsedMiB: 512, elapsedSeconds: 120)]
            ),
            GPUReading(
                id: "GPU-b", index: 1, name: "NVIDIA, \"Test\"", utilizationPercent: nil,
                memoryUsedMiB: nil, memoryTotalMiB: 24576, temperatureCelsius: -4, powerWatts: nil,
                processes: [GPUProcess(pid: 83, user: "bob", name: "trainer, \"v2\"", memoryUsedMiB: nil)]
            ),
        ])
    }

    @Test(arguments: ["", "\r\n  \n", "No running processes found\r\n"])
    func successfulEmptyProcessOutputRemainsAvailable(_ output: String) throws {
        let snapshot = try NVIDIAOutputParser.parse(gpus: validGPU, processes: output, users: "")

        #expect(snapshot.processDataAvailable)
        #expect(snapshot.gpus.first?.processes.isEmpty == true)
        #expect(try NVIDIAOutputParser.processIDs(in: output).isEmpty)
    }

    @Test
    func distinguishesUnavailableProcessOutputFromMissingPSMetadata() throws {
        let unavailable = try NVIDIAOutputParser.parse(gpus: validGPU, processes: nil, users: "")
        let available = try NVIDIAOutputParser.parse(
            gpus: validGPU,
            processes: "GPU-a, 31, trainer, 128\nGPU-a, 32, encoder, 256",
            users: "32 ? 0"
        )

        #expect(!unavailable.processDataAvailable)
        #expect(unavailable.gpus.first?.processes.isEmpty == true)
        #expect(available.processDataAvailable)
        #expect(available.gpus.first?.processes == [
            GPUProcess(pid: 31, user: nil, name: "trainer", memoryUsedMiB: 128),
            GPUProcess(pid: 32, user: nil, name: "encoder", memoryUsedMiB: 256, elapsedSeconds: 0),
        ])
    }

    @Test
    func incompletePSMetadataRetainsValidRows() {
        let metadata = NVIDIAOutputParser.parseProcessMetadata("""
            28 alice 28
            invalid ps output
            30 bob -
            31 ? 0
            32 carol invalid
            33 alice 20
            33 bob 0
            """)

        #expect(!metadata.isComplete)
        #expect(metadata.byPID.count == 4)
        #expect(metadata.byPID[28]?.user == "alice")
        #expect(metadata.byPID[28]?.elapsedSeconds == 28)
        #expect(metadata.byPID[30]?.elapsedSeconds == nil)
        #expect(metadata.byPID[31]?.user == nil)
        #expect(metadata.byPID[31]?.elapsedSeconds == 0)
        #expect(metadata.byPID[32]?.user == "carol")
        #expect(metadata.byPID[32]?.elapsedSeconds == nil)
        #expect(metadata.byPID[33] == nil)
    }

    @Test
    func processIDsAreUniqueAndAnUnmatchedGPUIndicatesIncompleteData() throws {
        let output = "GPU-a, 43, trainer, 128\nGPU-b, 32, encoder, 256\nGPU-b, 43, trainer, 128\nGPU-a, 43, trainer, 128"
        let snapshot = try NVIDIAOutputParser.parse(gpus: validGPU, processes: output, users: "")

        #expect(try NVIDIAOutputParser.processIDs(in: output) == [32, 43])
        #expect(!snapshot.processDataAvailable)
        #expect(snapshot.gpus.first?.processes.map(\.pid) == [43])
    }

    @Test
    func malformedReadingsCannotLookLikeIdleGPUsOrExitedProcesses() {
        #expect(throws: NVIDIAOutputParser.ParseError.emptyGPUOutput) {
            try NVIDIAOutputParser.parse(gpus: "\n\n", processes: "", users: "")
        }
        #expect(throws: NVIDIAOutputParser.ParseError.malformedGPUOutput(row: 3)) {
            try NVIDIAOutputParser.parse(gpus: validGPU + "\n\n1, GPU-b, NVIDIA A100, 0, 0, 40960, 45, NaN", processes: "", users: "")
        }
        #expect(throws: NVIDIAOutputParser.ParseError.malformedProcessOutput(row: 2)) {
            try NVIDIAOutputParser.parse(gpus: validGPU, processes: "GPU-a, 42, trainer, 128\nFailed to query GPU processes", users: "")
        }
        #expect(throws: NVIDIAOutputParser.ParseError.malformedProcessOutput(row: 2)) {
            try NVIDIAOutputParser.processIDs(in: "GPU-a, 42, trainer, 128\nGPU-a, 43, \"unterminated, 256")
        }
    }
}
