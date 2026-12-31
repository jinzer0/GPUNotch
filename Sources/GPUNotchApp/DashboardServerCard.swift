import GPUNotchCore
import SwiftUI

struct DashboardServerCard: View {
    let server: DashboardServerState
    let refresh: () -> Void
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if case .offline(let message) = server.status {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(DashboardPalette.danger)
                    .lineLimit(4)
                    .help(message)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }
            if let snapshot = server.runtime?.snapshot {
                if snapshot.gpus.isEmpty {
                    DashboardDivider()
                    Text("No NVIDIA GPUs reported")
                        .font(.system(size: 12))
                        .foregroundStyle(DashboardPalette.secondary)
                        .padding(12)
                } else {
                    ForEach(snapshot.gpus) { gpu in
                        DashboardDivider()
                        DashboardGPUCard(gpu: gpu, processesAvailable: snapshot.processDataAvailable, live: isOnline)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 12)
                .fill(DashboardPalette.surface)
                .strokeBorder(DashboardPalette.border, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(server.configuration.name)
        .accessibilityIdentifier("dashboard.server.\(server.id.uuidString)")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "server.rack")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(DashboardPalette.secondary)
                .frame(width: 28, height: 28)
                .background(DashboardPalette.control, in: RoundedRectangle(cornerRadius: 7))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(server.configuration.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .help(server.configuration.name)
                    .accessibilityAddTraits(.isHeader)
                Text(server.configuration.sshHost)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DashboardPalette.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(server.configuration.sshHost)
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 3) {
                DashboardStatusLabel(title: server.status.title, color: server.status.color)
                if let date = server.runtime?.snapshot?.sampledAt {
                    Text("Sample \(date.formatted(date: .omitted, time: .standard))")
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(DashboardPalette.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .help(date.formatted(date: .abbreviated, time: .standard))
                }
            }

            HStack(spacing: 1) {
                DashboardIconButton(label: "Refresh \(server.configuration.name)", symbol: "arrow.clockwise", action: refresh)
                    .accessibilityIdentifier("dashboard.server.refresh")
                DashboardIconButton(label: "Edit \(server.configuration.name)", symbol: "pencil", action: edit)
                    .accessibilityIdentifier("dashboard.server.edit")
            }
        }
        .padding(12)
    }

    private var isOnline: Bool {
        if case .online = server.status { return true }
        return false
    }
}

private struct DashboardStatusLabel: View {
    let title: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

private struct DashboardGPUCard: View {
    let gpu: GPUReading
    let processesAvailable: Bool
    let live: Bool

    @ViewState private var showsProcesses = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            gpuTitle
            HStack(alignment: .top, spacing: 9) {
                DashboardMetric(
                    title: "Utilization",
                    value: gpu.utilizationPercent.map { "\($0.formatted(.number.precision(.fractionLength(0))))%" },
                    progress: gpu.utilizationPercent.map { $0 / 100 },
                    showsTrack: true,
                    color: live ? DashboardPalette.accent : DashboardPalette.secondary
                )
                DashboardMetric(
                    title: "VRAM",
                    value: memoryDescription,
                    progress: memoryProgress,
                    showsTrack: true,
                    color: live ? Color(red: 0.552, green: 0.676, blue: 0.981) : DashboardPalette.secondary
                )
                DashboardMetric(
                    title: "Temp",
                    value: gpu.temperatureCelsius.map { "\($0.formatted(.number.precision(.fractionLength(0)))) °C" }
                )
                DashboardMetric(
                    title: "Power",
                    value: gpu.powerWatts.map { "\($0.formatted(.number.precision(.fractionLength(0)))) W" }
                )
            }

            processContents
        }
        .padding(12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("GPU \(gpu.index), \(gpu.name)")
    }

    private var gpuTitle: some View {
        HStack(spacing: 7) {
            Text("GPU \(gpu.index)")
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(DashboardPalette.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .background(DashboardPalette.control, in: RoundedRectangle(cornerRadius: 4))
                .fixedSize(horizontal: true, vertical: false)
            Text(gpu.name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .help(gpu.name)
            Spacer(minLength: 2)
            if live, let idle = gpu.isIdle(processDataAvailable: processesAvailable) {
                DashboardStatusLabel(
                    title: idle ? "Idle" : "Busy",
                    color: idle ? DashboardPalette.accent : DashboardPalette.warning
                )
            }
        }
    }

    @ViewBuilder
    private var processContents: some View {
        if !processesAvailable {
            Label("Process data unavailable", systemImage: "person.crop.circle.badge.questionmark")
                .font(.system(size: 10))
                .foregroundStyle(DashboardPalette.secondary)
        } else if !gpu.processes.isEmpty {
            let processCount = gpu.processes.count
            let processLabel = processCount == 1 ? "1 process" : "\(processCount) processes"
            Button {
                showsProcesses.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "person.2")
                    Text(processLabel)
                    Spacer(minLength: 8)
                    Image(systemName: showsProcesses ? "chevron.up" : "chevron.down")
                }
            }
            .buttonStyle(DashboardActionStyle())
            .background(DashboardPalette.control.opacity(0.62), in: RoundedRectangle(cornerRadius: 7))
            .accessibilityIdentifier("dashboard.gpu.processes")
            .accessibilityLabel(processLabel)
            .accessibilityValue(showsProcesses ? "Expanded" : "Collapsed")

            if showsProcesses {
                VStack(spacing: 7) {
                    ForEach(gpu.processes) { process in
                        DashboardProcessRow(process: process)
                    }
                }
                .padding(.horizontal, 5)
            }
        }
    }

    private var memoryDescription: String? {
        switch (gpu.memoryUsedMiB, gpu.memoryTotalMiB) {
        case let (.some(used), .some(total)):
            let unit = total >= 1_024 ? "GiB" : "MiB"
            let divisor = total >= 1_024 ? 1_024.0 : 1
            let precision: ClosedRange<Int> = total >= 1_024 ? 0...1 : 0...0
            let format = FloatingPointFormatStyle<Double>.number.grouping(.never).precision(.fractionLength(precision))
            return "\((used / divisor).formatted(format))/\((total / divisor).formatted(format)) \(unit)"
        case let (.some(used), nil):
            return DashboardMemory.format(used)
        case let (nil, .some(total)):
            return "\(DashboardMemory.format(total)) total"
        case (nil, nil):
            return nil
        }
    }

    private var memoryProgress: Double? {
        guard let used = gpu.memoryUsedMiB, let total = gpu.memoryTotalMiB, total > 0 else { return nil }
        return used / total
    }
}

private struct DashboardMetric: View {
    let title: String
    let value: String?
    var progress: Double?
    var showsTrack = false
    var color = DashboardPalette.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(DashboardPalette.secondary)
            Text(value ?? "—")
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if showsTrack {
                GeometryReader { geometry in
                    Capsule()
                        .fill(DashboardPalette.control)
                        .overlay(alignment: .leading) {
                            if let progress, progress.isFinite, progress > 0 {
                                Capsule()
                                    .fill(color)
                                    .frame(width: geometry.size.width * min(progress, 1))
                            }
                        }
                }
                .frame(height: 3)
                .padding(.top, 2)
                .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title == "Temp" ? "Temperature" : title)
        .accessibilityValue(value ?? "Unavailable")
    }
}

private struct DashboardProcessRow: View {
    let process: GPUProcess

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(process.name)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(process.name)
                Text("\(process.user ?? "Unknown user")  ·  PID \(String(process.pid))")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(DashboardPalette.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let memory = process.memoryUsedMiB {
                Text(DashboardMemory.format(memory))
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(DashboardPalette.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private enum DashboardMemory {
    static func format(_ memory: Double) -> String {
        if memory >= 1_024 {
            return "\((memory / 1_024).formatted(.number.precision(.fractionLength(0...1)))) GiB"
        }
        return "\(memory.formatted(.number.precision(.fractionLength(0)))) MiB"
    }
}
