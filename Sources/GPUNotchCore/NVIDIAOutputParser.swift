import Foundation

public enum NVIDIAOutputParser {
    public enum ParseError: LocalizedError, Equatable, Sendable {
        case emptyGPUOutput
        case malformedGPUOutput(row: Int)
        case malformedProcessOutput(row: Int)

        public var errorDescription: String? {
            switch self {
            case .emptyGPUOutput:
                "nvidia-smi returned no GPU readings."
            case let .malformedGPUOutput(row):
                "nvidia-smi returned an invalid GPU reading on line \(row)."
            case let .malformedProcessOutput(row):
                "nvidia-smi returned an invalid GPU process on line \(row)."
            }
        }
    }

    /// Pass nil for an unavailable compute process query and an empty string for a successful empty query.
    public static func parse(
        gpus: String,
        processes: String?,
        users: String,
        sampledAt: Date = Date()
    ) throws -> ServerSnapshot {
        try parse(
            gpus: gpus,
            processes: processes,
            processMetadataByPID: parseProcessMetadata(users).byPID,
            sampledAt: sampledAt
        )
    }

    static func parse(
        gpus: String,
        processes: String?,
        processMetadataByPID: [Int: ProcessMetadata],
        sampledAt: Date = Date()
    ) throws -> ServerSnapshot {
        let gpuRows = try csvRows(gpus, error: ParseError.malformedGPUOutput(row:))
        guard !gpuRows.isEmpty else { throw ParseError.emptyGPUOutput }

        let processRows = try processes.map(parseProcesses) ?? []
        let processesByGPU = Dictionary(grouping: processRows, by: \.gpuID)
        var processDataAvailable = processes != nil
        var gpuIDs: Set<String> = []
        var gpuIndices: Set<Int> = []

        let readings = try gpuRows.map { row in
            let fields = row.fields
            let invalidRow = ParseError.malformedGPUOutput(row: row.line)
            guard fields.count == 8,
                  let index = Int(fields[0]), index >= 0,
                  !isUnavailable(fields[1]), !fields[2].isEmpty,
                  gpuIDs.insert(fields[1]).inserted,
                  gpuIndices.insert(index).inserted
            else { throw invalidRow }

            var previousProcesses: [Int: ProcessRow] = [:]
            let gpuProcesses = processesByGPU[fields[1], default: []].compactMap { process -> GPUProcess? in
                if let previous = previousProcesses.updateValue(process, forKey: process.pid) {
                    if previous != process { processDataAvailable = false }
                    return nil
                }
                let metadata = processMetadataByPID[process.pid]
                return GPUProcess(
                    pid: process.pid,
                    user: metadata?.user,
                    name: process.name,
                    memoryUsedMiB: process.memoryUsedMiB,
                    elapsedSeconds: metadata?.elapsedSeconds
                )
            }

            return try GPUReading(
                id: fields[1],
                index: index,
                name: fields[2],
                utilizationPercent: metric(fields[3], maximum: 100, error: invalidRow),
                memoryUsedMiB: metric(fields[4], error: invalidRow),
                memoryTotalMiB: metric(fields[5], error: invalidRow),
                temperatureCelsius: metric(fields[6], minimum: -.infinity, error: invalidRow),
                powerWatts: metric(fields[7], error: invalidRow),
                processes: gpuProcesses
            )
        }

        return ServerSnapshot(
            sampledAt: sampledAt,
            gpus: readings,
            processDataAvailable: processDataAvailable && gpuIDs.isSuperset(of: processesByGPU.keys)
        )
    }

    public static func processIDs(in processes: String) throws -> [Int] {
        try Set(parseProcesses(processes).map(\.pid)).sorted()
    }

    private struct ProcessRow: Equatable {
        let gpuID: String
        let pid: Int
        let name: String
        let memoryUsedMiB: Double?
    }

    struct ProcessMetadata {
        let user: String?
        let elapsedSeconds: Int?
    }

    private static func parseProcesses(_ output: String) throws -> [ProcessRow] {
        if output.trimmingCharacters(in: .whitespacesAndNewlines) == "No running processes found" {
            return []
        }

        return try csvRows(output, error: ParseError.malformedProcessOutput(row:)).map { row in
            let fields = row.fields
            let invalidRow = ParseError.malformedProcessOutput(row: row.line)
            guard fields.count == 4,
                  !isUnavailable(fields[0]),
                  let pid = Int(fields[1]), pid > 0
            else { throw invalidRow }

            return try ProcessRow(
                gpuID: fields[0],
                pid: pid,
                name: fields[2],
                memoryUsedMiB: metric(fields[3], error: invalidRow)
            )
        }
    }

    static func parseProcessMetadata(_ output: String) -> (byPID: [Int: ProcessMetadata], isComplete: Bool) {
        var metadata: [Int: ProcessMetadata] = [:]
        var duplicatePIDs: Set<Int> = []
        var isComplete = true
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard !fields.isEmpty else { continue }
            guard (2...3).contains(fields.count), let pid = Int(fields[0]), pid > 0 else {
                isComplete = false
                continue
            }

            let user = String(fields[1])
            var elapsedSeconds: Int?
            if fields.count == 3, fields[2] != "?", fields[2] != "-" {
                if let seconds = Int(fields[2]), seconds >= 0 {
                    elapsedSeconds = seconds
                } else {
                    isComplete = false
                }
            }
            let entry = ProcessMetadata(
                user: user == "?" || user == "-" ? nil : user,
                elapsedSeconds: elapsedSeconds
            )
            if metadata.updateValue(entry, forKey: pid) != nil {
                duplicatePIDs.insert(pid)
                isComplete = false
            }
        }
        for pid in duplicatePIDs { metadata.removeValue(forKey: pid) }
        return (metadata, isComplete)
    }

    private static func metric(
        _ field: String,
        minimum: Double = 0,
        maximum: Double = .infinity,
        error: ParseError
    ) throws -> Double? {
        if isUnavailable(field) { return nil }
        guard let value = Double(field), value.isFinite, value >= minimum, value <= maximum else { throw error }
        return value
    }

    private static func isUnavailable(_ field: String) -> Bool {
        switch field.lowercased() {
        case "", "n/a", "[n/a]", "not supported", "[not supported]", "[insufficient permissions]": true
        default: false
        }
    }

    private struct CSVRow {
        let line: Int
        let fields: [String]
    }

    private enum CSVFieldState {
        case unquoted
        case quoted
        case afterQuote
        case afterQuotePadding
    }

    private static func csvRows(_ output: String, error: (Int) -> ParseError) throws -> [CSVRow] {
        var rows: [CSVRow] = []
        var fields: [String] = []
        var field = ""
        var state = CSVFieldState.unquoted
        var line = 1
        var rowStart = line

        func finishField() {
            fields.append(state == .unquoted ? field.trimmingCharacters(in: .whitespaces) : field)
            field = ""
            state = .unquoted
        }

        func finishRow() {
            let isBlank = fields.isEmpty && state == .unquoted && field.allSatisfy(\.isWhitespace)
            finishField()
            if !isBlank { rows.append(CSVRow(line: rowStart, fields: fields)) }
            fields.removeAll(keepingCapacity: true)
        }

        for character in output {
            if character.isNewline { line += 1 }

            switch (state, character) {
            case (.quoted, "\""):
                state = .afterQuote
            case (.quoted, _):
                field.append(character)
            case (_, ","):
                finishField()
            case (_, _) where character.isNewline:
                finishRow()
                rowStart = line
            case (.unquoted, "\""):
                guard field.allSatisfy(\.isWhitespace) else { throw error(rowStart) }
                field = ""
                state = .quoted
            case (.afterQuote, "\""):
                field.append(character)
                state = .quoted
            case (.unquoted, _):
                field.append(character)
            case (.afterQuote, _) where character.isWhitespace:
                state = .afterQuotePadding
            case (.afterQuotePadding, _) where character.isWhitespace:
                break
            default:
                throw error(rowStart)
            }
        }

        guard state != .quoted else { throw error(rowStart) }
        finishRow()
        return rows
    }
}
