import SwiftUI

struct OverlayHUDView: View {
    @ObservedObject var store: MonitorStore
    @ObservedObject var settings: OverlaySettings
    var onOpenSettings: () -> Void
    var onHideOverlay: () -> Void

    @State private var isHovered = false

    private var snap: SystemSnapshot { store.snapshot }
    private var accent: Color { settings.accentTheme.color }

    private var borderAccent: Color {
        if settings.enableHighLoadAlert {
            if snap.diagnosis.severity == .critical { return .red }
            if snap.diagnosis.severity == .warning { return .orange }
        }
        return accent
    }

    var body: some View {
        Group {
            switch settings.layoutMode {
            case .minimal:
                minimalHUD
            case .standard:
                standardHUD
            case .detailed:
                detailedHUD
            }
        }
        .scaleEffect(settings.scale)
        .padding(8)
        .onHover { hovering in
            isHovered = hovering
        }
        .fixedSize()
    }

    // MARK: - Minimal Pill (1 Line)
    private var minimalHUD: some View {
        HStack(spacing: 12) {
            if settings.showCPU {
                metricPill(label: "CPU", value: String(format: "%.1f%%", snap.totalCPU), color: cpuColor(snap.totalCPU))
            }
            if settings.showRAM {
                metricPill(label: "RAM", value: String(format: "%.0f%%", snap.memory.usedPercent), color: pressureColor)
            }
            if settings.showSwap {
                metricPill(label: "SWAP", value: formatGB(snap.memory.swapUsedBytes), color: snap.memory.swapUsedBytes > 3_221_225_472 ? .orange : .white)
            }
            if settings.showNetwork {
                metricPill(label: "↓", value: formatRate(snap.network.downloadBytesPerSec), color: accent)
                metricPill(label: "↑", value: formatRate(snap.network.uploadBytesPerSec), color: .cyan)
            }
            if settings.showThermal, let cpuTemp = snap.temperatures.cpuCelsius {
                metricPill(label: "TEMP", value: String(format: "%.0f°C", cpuTemp), color: tempColor(cpuTemp))
            }
            if settings.showBattery && snap.battery.isPresent {
                metricPill(label: "BAT", value: "\(snap.battery.percent)%", color: snap.battery.percent < 20 ? .red : .green)
            }
            if !settings.isClickThrough && isHovered {
                hudMiniControls
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(hudBackground)
    }

    // MARK: - Standard NVIDIA-Style HUD
    private var standardHUD: some View {
        VStack(alignment: .leading, spacing: 8) {
            standardHUDCoreContent
        }
        .padding(12)
        .frame(minWidth: 265)
        .background(hudBackground)
    }

    // MARK: - Detailed HUD
    private var detailedHUD: some View {
        VStack(alignment: .leading, spacing: 8) {
            standardHUDCoreContent

            if settings.showPerCore && !snap.perCore.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("CORES (\(snap.performanceCoreCount)P + \(snap.efficiencyCoreCount)E)")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)

                    HStack(spacing: 4) {
                        ForEach(snap.perCore) { core in
                            VStack(spacing: 2) {
                                GeometryReader { geo in
                                    let h = geo.size.height
                                    let fillH = h * CGFloat(min(100, max(0, core.total)) / 100.0)
                                    ZStack(alignment: .bottom) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(.white.opacity(0.12))
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(core.kind == .performance ? cpuColor(core.total) : .teal)
                                            .frame(height: fillH)
                                    }
                                }
                                .frame(width: 16, height: 26)
                                Text(core.shortLabel)
                                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(core.kind == .performance ? .white.opacity(0.8) : .teal.opacity(0.9))
                            }
                        }
                    }
                }
            }

            if settings.showTopProcess, let top = snap.topCPUProcesses.first {
                HStack(spacing: 6) {
                    Text("TOP CPU:")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                    Text(top.name)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    Text(String(format: "%.1f%%", top.cpuPercent))
                        .font(.system(size: 10, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(cpuColor(top.cpuPercent))
                }
            }

            if settings.showTopProcess, let topMem = snap.topMemoryProcesses.first {
                HStack(spacing: 6) {
                    Text("TOP RAM:")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.cyan)
                    Text(topMem.name)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    Text(formatMBorGB(topMem.rssBytes))
                        .font(.system(size: 10, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(.cyan)
                }
            }
        }
        .padding(12)
        .frame(minWidth: 280)
        .background(hudBackground)
    }

    @ViewBuilder
    private var standardHUDCoreContent: some View {
        hudHeaderBar

        HStack(spacing: 14) {
            if settings.showCPU {
                VStack(alignment: .leading, spacing: 2) {
                    Text("CPU")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                    Text(String(format: "%.1f%%", snap.totalCPU))
                        .font(.system(size: 20, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(cpuColor(snap.totalCPU))
                    Text(String(format: "U %.0f%%  S %.0f%%", snap.userCPU, snap.systemCPU))
                        .font(.system(size: 9, design: .monospaced).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.65))
                }
            }

            if settings.showRAM {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text("RAM")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(accent)
                        Circle()
                            .fill(pressureColor)
                            .frame(width: 6, height: 6)
                    }
                    Text(String(format: "%.0f%%", snap.memory.usedPercent))
                        .font(.system(size: 20, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(.white)
                    Text("\(formatGB(snap.memory.usedBytes)) / \(formatGB(snap.memory.totalBytes))")
                        .font(.system(size: 9, design: .monospaced).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.65))
                }
            }

            if settings.showSwap {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SWAP")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                    Text(formatGB(snap.memory.swapUsedBytes))
                        .font(.system(size: 16, weight: .bold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(snap.memory.swapUsedBytes > 3_221_225_472 ? .orange : .white)
                    Text(snap.memory.pressureLevel.rawValue.uppercased())
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(pressureColor)
                }
            }

            if settings.showNetwork {
                VStack(alignment: .leading, spacing: 2) {
                    Text("NET")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                    Text("↓ \(formatRate(snap.network.downloadBytesPerSec))")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(.white)
                    Text("↑ \(formatRate(snap.network.uploadBytesPerSec))")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
        }

        if settings.showCPUGraph {
            MiniSparkline(values: Array(store.cpuHistory.suffix(30)), tint: borderAccent)
                .frame(height: 24)
        }

        if settings.showThermal || (settings.showBattery && snap.battery.isPresent) || settings.showDisk {
            HStack(spacing: 10) {
                if settings.showThermal {
                    Label(thermalDisplayText, systemImage: "thermometer.medium")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(thermalDisplayColor)
                }
                if settings.showBattery && snap.battery.isPresent {
                    Label("\(snap.battery.percent)%", systemImage: snap.battery.isCharging ? "bolt.fill" : "battery.75")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(snap.battery.percent < 20 ? .red : .white.opacity(0.85))
                }
                if settings.showDisk {
                    Label("Free \(formatGB(snap.disk.freeBytes))", systemImage: "internaldrive")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
        }

        if settings.showBottleneckBanner && snap.diagnosis.severity != .healthy {
            HStack(spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(snap.diagnosis.severity == .critical ? .red : .orange)
                Text(snap.diagnosis.headline)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background((snap.diagnosis.severity == .critical ? Color.red : Color.orange).opacity(0.22), in: RoundedRectangle(cornerRadius: 5))
        }
    }

    // MARK: - Subviews & Helpers
    private var hudHeaderBar: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(borderAccent)
                .frame(width: 6, height: 6)
            Text("MACMONITOR HUD")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.75))
            Spacer()
            if !settings.isClickThrough && isHovered {
                hudMiniControls
            } else {
                Text("⌥R")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
    }

    private var hudMiniControls: some View {
        HStack(spacing: 6) {
            Button(action: onOpenSettings) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
            .help("ตั้งค่า Overlay")

            Button(action: onHideOverlay) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
            .help("ซ่อน Overlay (⌥R)")
        }
    }

    private func metricPill(label: String, value: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(accent)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .monospaced).monospacedDigit())
                .foregroundStyle(color == accent ? .white : color)
        }
    }

    private var hudBackground: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(Color.black.opacity(settings.opacity))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(borderAccent.opacity(snap.diagnosis.severity == .critical && settings.enableHighLoadAlert ? 0.85 : 0.45), lineWidth: snap.diagnosis.severity == .critical && settings.enableHighLoadAlert ? 1.5 : 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
    }

    private var pressureColor: Color {
        switch snap.memory.pressureLevel {
        case .normal: return .green
        case .warning: return .orange
        case .critical: return .red
        }
    }

    private var thermalDisplayText: String {
        var parts: [String] = []
        if let cpu = snap.temperatures.cpuCelsius {
            parts.append(String(format: "CPU %.1f°C", cpu))
        }
        if let gpu = snap.temperatures.gpuCelsius {
            parts.append(String(format: "GPU %.0f°C", gpu))
        }
        if let ssd = snap.temperatures.ssdCelsius {
            parts.append(String(format: "SSD %.0f°C", ssd))
        }
        return parts.isEmpty ? thermalShortText : parts.joined(separator: " · ")
    }

    private var thermalDisplayColor: Color {
        if let cpu = snap.temperatures.cpuCelsius {
            return tempColor(cpu)
        }
        return thermalColor
    }

    private func tempColor(_ c: Double) -> Color {
        if c >= 85 { return .red }
        if c >= 70 { return .orange }
        if c >= 55 { return .yellow }
        return .green
    }

    private var thermalShortText: String {
        switch snap.thermalState {
        case .nominal: return "TEMP:OK"
        case .fair: return "TEMP:FAIR"
        case .serious: return "TEMP:HOT"
        case .critical: return "TEMP:CRIT"
        @unknown default: return "TEMP:?"
        }
    }

    private var thermalColor: Color {
        switch snap.thermalState {
        case .nominal: return .green
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        @unknown default: return .gray
        }
    }

    private func cpuColor(_ pct: Double) -> Color {
        if pct >= 80 { return .red }
        if pct >= 50 { return .orange }
        return .white
    }

    private func formatGB(_ bytes: UInt64) -> String {
        String(format: "%.1fG", Double(bytes) / 1_073_741_824.0)
    }

    private func formatMBorGB(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 1.0 { return String(format: "%.1f GB", gb) }
        return String(format: "%.0f MB", Double(bytes) / 1_048_576.0)
    }

    private func formatRate(_ bytesPerSec: Double) -> String {
        if bytesPerSec >= 1_048_576 {
            return String(format: "%.1fM/s", bytesPerSec / 1_048_576.0)
        }
        return String(format: "%.0fK/s", bytesPerSec / 1024.0)
    }
}

struct MiniSparkline: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let count = max(values.count, 2)

            ZStack {
                Path { p in
                    for (idx, val) in values.enumerated() {
                        let x = w * CGFloat(idx) / CGFloat(count - 1)
                        let y = h * (1.0 - CGFloat(min(100.0, max(0.0, val)) / 100.0))
                        if idx == 0 {
                            p.move(to: CGPoint(x: x, y: h))
                            p.addLine(to: CGPoint(x: x, y: y))
                        } else {
                            p.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                    p.addLine(to: CGPoint(x: w, y: h))
                    p.closeSubpath()
                }
                .fill(tint.opacity(0.22))

                Path { p in
                    for (idx, val) in values.enumerated() {
                        let x = w * CGFloat(idx) / CGFloat(count - 1)
                        let y = h * (1.0 - CGFloat(min(100.0, max(0.0, val)) / 100.0))
                        if idx == 0 {
                            p.move(to: CGPoint(x: x, y: y))
                        } else {
                            p.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 4))
        }
    }
}
