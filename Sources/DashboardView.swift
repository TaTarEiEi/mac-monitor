import SwiftUI

enum ProcessSortMode: String, CaseIterable, Identifiable {
    case cpu = "CPU %"
    case ram = "RAM (MB/GB)"
    var id: String { rawValue }
}

struct DashboardView: View {
    @ObservedObject var store: MonitorStore
    @ObservedObject var overlaySettings: OverlaySettings

    @State private var sortMode: ProcessSortMode = .cpu
    @State private var groupByApp: Bool = true
    @State private var searchText: String = ""
    @State private var showFeedbackSheet: Bool = false
    @State private var pendingKillProcess: (pids: [Int32], name: String, force: Bool)?
    @State private var showKillConfirm = false

    private var snap: SystemSnapshot { store.snapshot }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                headerBar
                if overlaySettings.activeTab == .monitor {
                    bottleneckDoctorCard
                    topSummaryRow
                    temperatureCard
                    cpuHistoryCard
                    perCoreCard
                    memoryAndSystemRow
                    topProcessesCard
                } else if overlaySettings.activeTab == .timeline {
                    TimelineView(store: store)
                } else {
                    OverlaySettingsView(settings: overlaySettings)
                }
            }
            .padding(18)
        }
        .frame(minWidth: 780, minHeight: 720)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert(
            "ยืนยันการปิดโปรเซส",
            isPresented: $showKillConfirm,
            presenting: pendingKillProcess
        ) { target in
            Button("ยกเลิก", role: .cancel) {}
            Button(target.force ? "Force Quit (บังคับปิด)" : "Quit (ปิดปกติ)", role: .destructive) {
                store.killProcesses(pids: target.pids, force: target.force)
            }
        } message: { target in
            let countNote = target.pids.count > 1 ? " (\(target.pids.count) โปรเซสย่อย)" : " (PID \(target.pids.first ?? 0))"
            Text("ต้องการ\(target.force ? "บังคับปิด (Force Quit)" : "ปิด") \"\(target.name)\"\(countNote) ใช่หรือไม่?")
        }
        .sheet(isPresented: $showFeedbackSheet) {
            FeedbackView(store: store, settings: overlaySettings)
        }
    }

    private var headerBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "cpu.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.blue)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("MacMonitor")
                            .font(.title2.bold())
                        Text("BETA v0.9")
                            .font(.caption2.bold())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.2), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                    Text("\(snap.cpuModel) (\(snap.performanceCoreCount)P+\(snap.efficiencyCoreCount)E)  •  \(snap.osVersion)  •  Uptime \(formatUptime(snap.uptimeSeconds))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                thermalBadge

                Button(action: { showFeedbackSheet = true }) {
                    Label("Feedback", systemImage: "bubble.left.and.text.bubble.right")
                }
                .buttonStyle(.bordered)
                .help("แจ้งบั๊ก / ส่งข้อเสนอแนะถึงผู้พัฒนา")

                Button(action: { overlaySettings.isOverlayEnabled.toggle() }) {
                    Label(
                        overlaySettings.isOverlayEnabled ? "HUD ON" : "HUD OFF",
                        systemImage: overlaySettings.isOverlayEnabled ? "rectangle.inset.topright.filled" : "rectangle"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(overlaySettings.isOverlayEnabled ? .green : .gray)
                .help("เปิด/ปิด Overlay HUD (⌥R)")
            }

            HStack(spacing: 12) {
                Picker("", selection: $overlaySettings.activeTab) {
                    Text("หน้าหลัก (Monitor)").tag(DashboardTab.monitor)
                    Text("ย้อนเวลา (Timeline)").tag(DashboardTab.timeline)
                    Text("ตั้งค่า Overlay").tag(DashboardTab.overlay)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)

                Spacer()

                Picker("", selection: Binding(
                    get: { store.refreshInterval },
                    set: { store.setRefreshInterval($0) }
                )) {
                    Text("1s").tag(1.0)
                    Text("2s").tag(2.0)
                    Text("5s").tag(5.0)
                }
                .pickerStyle(.segmented)
                .frame(width: 130)

                Button(action: { store.togglePause() }) {
                    Label(store.isPaused ? "Resume" : "Pause", systemImage: store.isPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private var bottleneckDoctorCard: some View {
        let diag = snap.diagnosis
        let (icon, color): (String, Color) = {
            switch diag.severity {
            case .healthy: return ("checkmark.shield.fill", .green)
            case .warning: return ("exclamationmark.triangle.fill", .orange)
            case .critical: return ("flame.fill", .red)
            }
        }()

        return HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 22))
                .foregroundStyle(color)

            VStack(alignment: .leading, spacing: 2) {
                Text("Bottleneck Doctor: \(diag.headline)")
                    .font(.subheadline.bold())
                Text(diag.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let pid = diag.culpritPID, let name = diag.culpritName, pid > 1 {
                Button("ปิด \(name)") {
                    pendingKillProcess = (pids: [pid], name: name, force: false)
                    showKillConfirm = true
                }
                .buttonStyle(.bordered)
                .tint(color)
            }
        }
        .padding(12)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(color.opacity(0.35), lineWidth: 1)
        )
    }

    private var thermalBadge: some View {
        let tempText = snap.temperatures.cpuCelsius.map { String(format: "%.1f°C · ", $0) } ?? ""
        let (label, color): (String, Color) = {
            switch snap.thermalState {
            case .nominal: return ("ปกติ", .green)
            case .fair: return ("อุ่น", .yellow)
            case .serious: return ("ร้อน", .orange)
            case .critical: return ("ร้อนจัด", .red)
            @unknown default: return ("Unknown", .gray)
            }
        }()
        return HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text("\(tempText)\(label)")
                .font(.caption.weight(.medium).monospacedDigit())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(0.14), in: Capsule())
    }

    private var temperatureCard: some View {
        HStack(spacing: 14) {
            Label("อุณหภูมิฮาร์ดแวร์ (°C)", systemImage: "thermometer.medium")
                .font(.headline)

            Spacer()

            tempSensorPill(title: "CPU", celsius: snap.temperatures.cpuCelsius)
            tempSensorPill(title: "GPU", celsius: snap.temperatures.gpuCelsius)
            tempSensorPill(title: "SSD (NAND)", celsius: snap.temperatures.ssdCelsius)
            tempSensorPill(title: "SoC Peak", celsius: snap.temperatures.socMaxCelsius)
        }
        .padding(12)
        .background(cardBackground)
    }

    private func tempSensorPill(title: String, celsius: Double?) -> some View {
        let color: Color = {
            guard let c = celsius else { return .secondary }
            if c >= 85 { return .red }
            if c >= 70 { return .orange }
            if c >= 55 { return .yellow }
            return .green
        }()
        let text = celsius.map { String(format: "%.1f°C", $0) } ?? "N/A"

        return HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private var topSummaryRow: some View {
        HStack(spacing: 14) {
            // CPU Gauge Card
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("การใช้งาน CPU (CPU Usage)")
                        .font(.headline)
                    Spacer()
                    Text(String(format: "Load: %.2f, %.2f, %.2f", snap.loadAverage.0, snap.loadAverage.1, snap.loadAverage.2))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 20) {
                    ZStack {
                        Circle()
                            .stroke(Color.secondary.opacity(0.18), lineWidth: 12)
                        Circle()
                            .trim(from: 0, to: min(1.0, snap.totalCPU / 100.0))
                            .stroke(cpuColor(snap.totalCPU), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeInOut(duration: 0.35), value: snap.totalCPU)

                        VStack(spacing: 2) {
                            Text(String(format: "%.1f%%", snap.totalCPU))
                                .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                            Text("TOTAL CPU")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 112, height: 112)

                    VStack(alignment: .leading, spacing: 8) {
                        statRow(title: "User (แอปพลิเคชัน)", value: String(format: "%.1f%%", snap.userCPU), color: .blue)
                        statRow(title: "System (ระบบ macOS)", value: String(format: "%.1f%%", snap.systemCPU), color: .orange)
                        statRow(title: "Idle (ว่าง)", value: String(format: "%.1f%%", snap.idleCPU), color: .green)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)

            // RAM & Swap Gauge Card
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("หน่วยความจำ (RAM & Swap)")
                        .font(.headline)
                    Spacer()
                    memoryPressureBadge
                }

                HStack(spacing: 20) {
                    ZStack {
                        Circle()
                            .stroke(Color.secondary.opacity(0.18), lineWidth: 12)
                        Circle()
                            .trim(from: 0, to: min(1.0, snap.memory.usedPercent / 100.0))
                            .stroke(ramColor(snap.memory.usedPercent), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeInOut(duration: 0.35), value: snap.memory.usedPercent)

                        VStack(spacing: 2) {
                            Text(String(format: "%.0f%%", snap.memory.usedPercent))
                                .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                            Text("\(formatBytes(snap.memory.usedBytes)) / \(formatBytes(snap.memory.totalBytes))")
                                .font(.system(size: 9, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 112, height: 112)

                    VStack(alignment: .leading, spacing: 6) {
                        statRow(
                            title: "Swap Used (ยืม SSD)",
                            value: "\(formatBytes(snap.memory.swapUsedBytes)) / \(formatBytes(snap.memory.swapTotalBytes))",
                            color: snap.memory.swapUsedBytes > 3_221_225_472 ? .red : .orange
                        )
                        statRow(title: "Wired (ล็อกระบบ)", value: formatBytes(snap.memory.wiredBytes), color: .purple)
                        statRow(title: "Compressed", value: formatBytes(snap.memory.compressedBytes), color: .blue)
                        statRow(title: "Active / Free", value: "\(formatBytes(snap.memory.activeBytes)) / \(formatBytes(snap.memory.freeBytes))", color: .green)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
        }
    }

    private var memoryPressureBadge: some View {
        let color: Color = {
            switch snap.memory.pressureLevel {
            case .normal: return .green
            case .warning: return .orange
            case .critical: return .red
            }
        }()
        return Text("Pressure: \(snap.memory.pressureLevel.thaiLabel)")
            .font(.caption.bold())
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }

    private var cpuHistoryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("กราฟ CPU ย้อนหลัง (60 ตัวอย่างล่าสุด)")
                    .font(.headline)
                Spacer()
                Text(String(format: "ปัจจุบัน %.1f%%", snap.totalCPU))
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(cpuColor(snap.totalCPU))
            }

            CPUHistoryGraph(values: store.cpuHistory, tint: cpuColor(snap.totalCPU))
                .frame(height: 100)
        }
        .padding(14)
        .background(cardBackground)
    }

    private var perCoreCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("การทำงานแยกตาม Core (\(snap.efficiencyCoreCount) Efficiency + \(snap.performanceCoreCount) Performance)")
                    .font(.headline)
                Spacer()
                Text("E = ประหยัดไฟ  |  P = ประสิทธิภาพสูง")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(snap.perCore) { core in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(core.shortLabel)
                                .font(.caption.bold().monospaced())
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background((core.kind == .performance ? Color.purple : Color.teal).opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
                            Text(core.kind == .performance ? "Perf" : "Eff")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.0f%%", core.total))
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle(cpuColor(core.total))
                        }

                        GeometryReader { geo in
                            let w = geo.size.width
                            let userW = w * CGFloat(min(100, max(0, core.user)) / 100.0)
                            let sysW = w * CGFloat(min(100 - core.user, max(0, core.system)) / 100.0)

                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color.secondary.opacity(0.16))
                                HStack(spacing: 0) {
                                    Rectangle()
                                        .fill(core.kind == .performance ? Color.blue : Color.teal)
                                        .frame(width: userW)
                                    Rectangle()
                                        .fill(Color.orange)
                                        .frame(width: sysW)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                            }
                        }
                        .frame(height: 8)
                    }
                    .padding(8)
                    .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private var memoryAndSystemRow: some View {
        HStack(spacing: 14) {
            // Disk Card
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("พื้นที่จัดเก็บข้อมูล (Disk)", systemImage: "internaldrive.fill")
                        .font(.headline)
                    Spacer()
                    Text(String(format: "%.1f%% ใช้ไป", snap.disk.usedPercent))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                ProgressView(value: snap.disk.usedPercent, total: 100)
                    .tint(snap.disk.usedPercent > 85 ? .red : .blue)

                HStack {
                    Text("ใช้ไป: \(formatBytes(snap.disk.usedBytes))")
                    Spacer()
                    Text("ว่าง: \(formatBytes(snap.disk.freeBytes)) / \(formatBytes(snap.disk.totalBytes))")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

                HStack {
                    Text("Read: \(formatRate(snap.disk.readBytesPerSec))")
                        .foregroundStyle(.blue)
                    Spacer()
                    Text("Write: \(formatRate(snap.disk.writeBytesPerSec))")
                        .foregroundStyle(.orange)
                }
                .font(.caption.bold().monospacedDigit())
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)

            // Battery Card
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("พลังงาน (Battery / Power)", systemImage: snap.battery.isCharging ? "battery.100.bolt" : "battery.75")
                        .font(.headline)
                    Spacer()
                    Text(snap.battery.isPresent ? "\(snap.battery.percent)%" : "AC Power")
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(snap.battery.percent < 20 ? .red : .green)
                }

                if snap.battery.isPresent {
                    ProgressView(value: Double(snap.battery.percent), total: 100)
                        .tint(snap.battery.percent < 20 ? .red : .green)
                }

                HStack {
                    Text("แหล่ง: \(snap.battery.powerSource)")
                    Spacer()
                    Text(snap.battery.isCharging ? "กำลังชาร์จ" : (snap.isLowPowerMode ? "Low Power" : "ปกติ"))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)

            // Network Card
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("เครือข่าย (Network)", systemImage: "network")
                        .font(.headline)
                    Spacer()
                }

                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Download")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("↓ \(formatRate(snap.network.downloadBytesPerSec))")
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Upload")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("↑ \(formatRate(snap.network.uploadBytesPerSec))")
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(.cyan)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
        }
    }

    private var topProcessesCard: some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("โปรเซสที่ใช้ทรัพยากรสูงสุด")
                    .font(.headline)

                Spacer()

                TextField("ค้นหาแอป...", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)

                Toggle("รวมตามแอป", isOn: $groupByApp)
                    .toggleStyle(.checkbox)

                Picker("", selection: $sortMode) {
                    ForEach(ProcessSortMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
            }

            VStack(spacing: 6) {
                if snap.allProcesses.isEmpty {
                    Text("กำลังรอข้อมูลโปรเซส...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 8)
                } else if groupByApp {
                    let groupedAll = SystemMonitorEngine.groupProcesses(snap.allProcesses)
                    let filtered = query.isEmpty ? groupedAll : groupedAll.filter { $0.displayName.lowercased().contains(query) }
                    let sorted = filtered.sorted {
                        sortMode == .cpu ? $0.totalCPU > $1.totalCPU : $0.totalRSSBytes > $1.totalRSSBytes
                    }.prefix(10)

                    ForEach(Array(sorted)) { grp in
                        HStack(spacing: 8) {
                            Text(grp.displayName)
                                .font(.system(.subheadline, design: .default).weight(.medium))
                                .lineLimit(1)
                            if grp.processCount > 1 {
                                Text("\(grp.processCount) procs")
                                    .font(.caption2)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.secondary.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(String(format: "%.1f%%", grp.totalCPU))
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundStyle(cpuColor(grp.totalCPU))
                                .frame(width: 62, alignment: .trailing)
                            Text(formatBytes(grp.totalRSSBytes))
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle(.blue)
                                .frame(width: 68, alignment: .trailing)

                            Button("Quit") {
                                pendingKillProcess = (pids: grp.pids, name: grp.displayName, force: false)
                                showKillConfirm = true
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button("Force") {
                                pendingKillProcess = (pids: grp.pids, name: grp.displayName, force: true)
                                showKillConfirm = true
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .controlSize(.small)
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 8)
                        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    }
                } else {
                    let base = sortMode == .cpu ? snap.allProcesses : snap.allProcesses.sorted { $0.rssBytes > $1.rssBytes }
                    let filtered = query.isEmpty ? base : base.filter { $0.name.lowercased().contains(query) }
                    ForEach(Array(filtered.prefix(10))) { proc in
                        HStack(spacing: 8) {
                            Text(proc.name)
                                .font(.system(.subheadline, design: .default).weight(.medium))
                                .lineLimit(1)
                            Spacer()
                            Text("PID \(proc.id)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 72, alignment: .trailing)
                            Text(String(format: "%.1f%%", proc.cpuPercent))
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundStyle(cpuColor(proc.cpuPercent))
                                .frame(width: 62, alignment: .trailing)
                            Text(formatBytes(proc.rssBytes))
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle(.blue)
                                .frame(width: 68, alignment: .trailing)

                            Button("Quit") {
                                pendingKillProcess = (pids: [proc.id], name: proc.name, force: false)
                                showKillConfirm = true
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button("Force") {
                                pendingKillProcess = (pids: [proc.id], name: proc.name, force: true)
                                showKillConfirm = true
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .controlSize(.small)
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 8)
                        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private func statRow(title: String, value: String, color: Color) -> some View {
        HStack {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.bold().monospacedDigit())
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(Color(nsColor: .controlBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(0.07), lineWidth: 1)
            )
    }

    private func cpuColor(_ pct: Double) -> Color {
        if pct >= 80 { return .red }
        if pct >= 50 { return .orange }
        return .green
    }

    private func ramColor(_ pct: Double) -> Color {
        if pct >= 85 { return .red }
        if pct >= 65 { return .orange }
        return .blue
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 1.0 {
            return String(format: "%.1f GB", gb)
        }
        let mb = Double(bytes) / 1_048_576.0
        return String(format: "%.0f MB", mb)
    }

    private func formatRate(_ bytesPerSec: Double) -> String {
        if bytesPerSec >= 1_048_576 {
            return String(format: "%.1f MB/s", bytesPerSec / 1_048_576.0)
        }
        return String(format: "%.0f KB/s", bytesPerSec / 1024.0)
    }

    private func formatUptime(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let mins = (total % 3600) / 60
        if days > 0 { return "\(days)d \(hours)h \(mins)m" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }
}

struct CPUHistoryGraph: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let count = max(values.count, 2)

            ZStack {
                ForEach([0.25, 0.5, 0.75], id: \.self) { frac in
                    Path { p in
                        let y = h * (1.0 - frac)
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: w, y: y))
                    }
                    .stroke(Color.secondary.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }

                Path { p in
                    for (idx, val) in values.enumerated() {
                        let x = w * CGFloat(idx) / CGFloat(count - 1)
                        let clamped = min(100.0, max(0.0, val)) / 100.0
                        let y = h * (1.0 - CGFloat(clamped))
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
                .fill(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))

                Path { p in
                    for (idx, val) in values.enumerated() {
                        let x = w * CGFloat(idx) / CGFloat(count - 1)
                        let clamped = min(100.0, max(0.0, val)) / 100.0
                        let y = h * (1.0 - CGFloat(clamped))
                        if idx == 0 {
                            p.move(to: CGPoint(x: x, y: y))
                        } else {
                            p.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}
