import Foundation
import AppKit
import Combine

struct TimelineSample: Identifiable {
    let id = UUID()
    let timestamp: Date
    let totalCPU: Double
    let systemCPU: Double
    let ramPercent: Double
    let swapGB: Double
    let topCPUName: String
    let topCPUPct: Double
    let topRAMName: String
    let topRAMMB: Double
    let isSpike: Bool
    let spikeReason: String?
}

@MainActor
final class MonitorStore: ObservableObject {
    @Published var snapshot: SystemSnapshot
    @Published var cpuHistory: [Double] = Array(repeating: 0, count: 60)
    @Published var timeline: [TimelineSample] = []
    @Published var refreshInterval: TimeInterval = 1.0
    @Published var isPaused: Bool = false
    @Published var isScreenShareOrMeetingActive: Bool = false

    private let engine = SystemMonitorEngine()
    private var timer: Timer?
    private var tickCount: Int = 0
    private let maxTimelineSamples = 900 // ~15-30 min rolling log

    private let meetingBundleIDs: Set<String> = [
        "us.zoom.xos",
        "com.microsoft.teams",
        "com.microsoft.teams2",
        "com.apple.screencaptureui",
        "com.obsproject.obs-studio",
        "com.cisco.webexmeetingsapp"
    ]

    init() {
        let initial = engine.sample(includeProcesses: true)
        self.snapshot = initial
        appendTimeline(from: initial)
        startTimer()
    }

    var recentSpikes: [TimelineSample] {
        timeline.filter { $0.isSpike }.reversed()
    }

    func setRefreshInterval(_ interval: TimeInterval) {
        refreshInterval = interval
        startTimer()
    }

    func togglePause() {
        isPaused.toggle()
    }

    func refreshNow() {
        sampleOnce(forceProcesses: true)
    }

    func killProcess(pid: Int32, force: Bool) -> Bool {
        let ok = SystemMonitorEngine.terminateProcess(pid: pid, force: force)
        if ok {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.refreshNow()
            }
        }
        return ok
    }

    func killProcesses(pids: [Int32], force: Bool) {
        var anyOK = false
        for pid in pids {
            if SystemMonitorEngine.terminateProcess(pid: pid, force: force) {
                anyOK = true
            }
        }
        if anyOK {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.refreshNow()
            }
        }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onTick()
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func onTick() {
        guard !isPaused else { return }
        tickCount += 1
        let includeProcs = (refreshInterval >= 2.0) || (tickCount % 2 == 0)
        sampleOnce(forceProcesses: includeProcs)

        if tickCount % 3 == 0 {
            checkMeetingOrScreenShare()
        }
    }

    private func checkMeetingOrScreenShare() {
        let running = NSWorkspace.shared.runningApplications
        let detected = running.contains { app in
            guard let bid = app.bundleIdentifier else { return false }
            return meetingBundleIDs.contains(bid)
        }
        if detected != isScreenShareOrMeetingActive {
            isScreenShareOrMeetingActive = detected
        }
    }

    private func sampleOnce(forceProcesses: Bool) {
        let existingCPU = snapshot.topCPUProcesses
        let existingMem = snapshot.topMemoryProcesses
        let existingAll = snapshot.allProcesses
        var next = engine.sample(includeProcesses: forceProcesses)

        if !forceProcesses && (!existingCPU.isEmpty || !existingMem.isEmpty) {
            let cpuTuple = (next.totalCPU, next.userCPU, next.systemCPU, next.idleCPU)
            let updatedDiag = engine.buildDiagnosis(
                cpu: cpuTuple,
                memory: next.memory,
                disk: next.disk,
                thermal: next.thermalState,
                temperatures: next.temperatures,
                topCPU: existingCPU,
                topMem: existingMem
            )
            next = SystemSnapshot(
                timestamp: next.timestamp,
                cpuModel: next.cpuModel,
                osVersion: next.osVersion,
                performanceCoreCount: next.performanceCoreCount,
                efficiencyCoreCount: next.efficiencyCoreCount,
                totalCPU: next.totalCPU,
                userCPU: next.userCPU,
                systemCPU: next.systemCPU,
                idleCPU: next.idleCPU,
                perCore: next.perCore,
                memory: next.memory,
                disk: next.disk,
                battery: next.battery,
                network: next.network,
                temperatures: next.temperatures,
                thermalState: next.thermalState,
                isLowPowerMode: next.isLowPowerMode,
                uptimeSeconds: next.uptimeSeconds,
                loadAverage: next.loadAverage,
                topCPUProcesses: existingCPU,
                topMemoryProcesses: existingMem,
                allProcesses: existingAll,
                diagnosis: updatedDiag
            )
        }

        snapshot = next
        cpuHistory.append(next.totalCPU)
        if cpuHistory.count > 60 {
            cpuHistory.removeFirst(cpuHistory.count - 60)
        }
        appendTimeline(from: next)
    }

    private func appendTimeline(from s: SystemSnapshot) {
        let swapGB = Double(s.memory.swapUsedBytes) / 1_073_741_824.0
        let topCPU = s.topCPUProcesses.first
        let topRAM = s.topMemoryProcesses.first

        var reason: String?
        if s.totalCPU >= 75.0 {
            reason = String(format: "CPU พุ่ง %.0f%%", s.totalCPU)
        } else if s.memory.pressureLevel == .critical {
            reason = String(format: "Memory วิกฤต (Swap %.1f GB)", swapGB)
        } else if s.thermalState == .serious || s.thermalState == .critical {
            reason = "เครื่องร้อนสูง"
        }

        let item = TimelineSample(
            timestamp: s.timestamp,
            totalCPU: s.totalCPU,
            systemCPU: s.systemCPU,
            ramPercent: s.memory.usedPercent,
            swapGB: swapGB,
            topCPUName: topCPU?.name ?? "-",
            topCPUPct: topCPU?.cpuPercent ?? 0,
            topRAMName: topRAM?.name ?? "-",
            topRAMMB: Double(topRAM?.rssBytes ?? 0) / 1_048_576.0,
            isSpike: reason != nil,
            spikeReason: reason
        )

        timeline.append(item)
        if timeline.count > maxTimelineSamples {
            timeline.removeFirst(timeline.count - maxTimelineSamples)
        }
    }
}
