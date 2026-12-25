import Foundation
import Darwin
import IOKit.ps

enum CoreKind: String {
    case efficiency = "E"
    case performance = "P"
}

struct CoreUsage: Identifiable {
    let id: Int
    let kind: CoreKind
    let kindIndex: Int
    let user: Double
    let system: Double
    var total: Double { min(100.0, max(0.0, user + system)) }
    var shortLabel: String { "\(kind.rawValue)\(kindIndex)" }
}

struct ProcessItem: Identifiable {
    let id: Int32
    let name: String
    let cpuPercent: Double
    let memPercent: Double
    let rssBytes: UInt64
}

struct GroupedProcessItem: Identifiable {
    let id: String
    let displayName: String
    let pids: [Int32]
    let totalCPU: Double
    let totalRSSBytes: UInt64
    var processCount: Int { pids.count }
}

enum MemoryPressureLevel: String {
    case normal = "Normal"
    case warning = "Warning"
    case critical = "Critical"

    var thaiLabel: String {
        switch self {
        case .normal: return "ปกติ (Normal)"
        case .warning: return "ตึงตัว (Warning)"
        case .critical: return "วิกฤต (Critical)"
        }
    }
}

struct MemoryStats {
    let totalBytes: UInt64
    let usedBytes: UInt64
    let activeBytes: UInt64
    let wiredBytes: UInt64
    let compressedBytes: UInt64
    let freeBytes: UInt64
    let swapTotalBytes: UInt64
    let swapUsedBytes: UInt64
    let swapFreeBytes: UInt64
    let freePercentLevel: Int
    let pressureLevel: MemoryPressureLevel

    var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        return min(100.0, Double(usedBytes) / Double(totalBytes) * 100.0)
    }
}

struct DiskStats {
    let totalBytes: UInt64
    let freeBytes: UInt64
    let readBytesPerSec: Double
    let writeBytesPerSec: Double
    var usedBytes: UInt64 { totalBytes > freeBytes ? totalBytes - freeBytes : 0 }
    var usedPercent: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(usedBytes) / Double(totalBytes) * 100.0
    }
}

struct BatteryStats {
    let isPresent: Bool
    let percent: Int
    let isCharging: Bool
    let powerSource: String
}

struct NetworkStats {
    let downloadBytesPerSec: Double
    let uploadBytesPerSec: Double
    let totalDownloadedBytes: UInt64
    let totalUploadedBytes: UInt64
}

struct TemperatureStats {
    let cpuCelsius: Double?
    let gpuCelsius: Double?
    let ssdCelsius: Double?
    let socMaxCelsius: Double?
}

enum BottleneckSeverity: String {
    case healthy = "Healthy"
    case warning = "Warning"
    case critical = "Critical"
}

struct BottleneckDiagnosis {
    let severity: BottleneckSeverity
    let headline: String
    let detail: String
    let culpritName: String?
    let culpritPID: Int32?
}

struct SystemSnapshot {
    let timestamp: Date
    let cpuModel: String
    let osVersion: String
    let performanceCoreCount: Int
    let efficiencyCoreCount: Int
    let totalCPU: Double
    let userCPU: Double
    let systemCPU: Double
    let idleCPU: Double
    let perCore: [CoreUsage]
    let memory: MemoryStats
    let disk: DiskStats
    let battery: BatteryStats
    let network: NetworkStats
    let temperatures: TemperatureStats
    let thermalState: ProcessInfo.ThermalState
    let isLowPowerMode: Bool
    let uptimeSeconds: TimeInterval
    let loadAverage: (Double, Double, Double)
    let topCPUProcesses: [ProcessItem]
    let topMemoryProcesses: [ProcessItem]
    let allProcesses: [ProcessItem]
    let diagnosis: BottleneckDiagnosis
}

final class SystemMonitorEngine {
    private var prevCPUInfo: host_cpu_load_info?
    private var prevPerCoreTicks: [(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)] = []
    private var prevNetBytes: (inBytes: UInt64, outBytes: UInt64, timestamp: Date)?
    private var prevDiskIO: (readBytes: UInt64, writeBytes: UInt64, timestamp: Date)?
    private let thermalReader = AppleSiliconThermalReader()

    let cpuModel: String
    let osVersion: String
    let totalPhysicalMemory: UInt64
    let performanceCoreCount: Int
    let efficiencyCoreCount: Int

    init() {
        self.cpuModel = Self.readSysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
        let v = ProcessInfo.processInfo.operatingSystemVersion
        self.osVersion = "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        self.totalPhysicalMemory = ProcessInfo.processInfo.physicalMemory
        self.performanceCoreCount = Int(Self.readSysctlInt32("hw.perflevel0.physicalcpu") ?? 0)
        self.efficiencyCoreCount = Int(Self.readSysctlInt32("hw.perflevel1.physicalcpu") ?? 0)

        // Prime initial counters so the first visible sample has real deltas
        _ = readAggregateCPU()
        _ = readPerCoreCPU()
        _ = readNetwork()
        _ = readDiskIO()
    }

    func sample(includeProcesses: Bool = true) -> SystemSnapshot {
        let cpu = readAggregateCPU()
        let cores = readPerCoreCPU()
        let mem = readMemory()
        let disk = readDisk()
        let battery = readBattery()
        let network = readNetwork()
        let load = readLoadAverage()
        let thermal = ProcessInfo.processInfo.thermalState
        let temps = thermalReader.read()
        let procs = includeProcesses ? readProcesses() : (cpu: [ProcessItem](), mem: [ProcessItem](), all: [ProcessItem]())

        let diag = buildDiagnosis(
            cpu: cpu,
            memory: mem,
            disk: disk,
            thermal: thermal,
            temperatures: temps,
            topCPU: procs.cpu,
            topMem: procs.mem
        )

        return SystemSnapshot(
            timestamp: Date(),
            cpuModel: cpuModel,
            osVersion: osVersion,
            performanceCoreCount: performanceCoreCount,
            efficiencyCoreCount: efficiencyCoreCount,
            totalCPU: cpu.total,
            userCPU: cpu.user,
            systemCPU: cpu.system,
            idleCPU: cpu.idle,
            perCore: cores,
            memory: mem,
            disk: disk,
            battery: battery,
            network: network,
            temperatures: temps,
            thermalState: thermal,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            uptimeSeconds: ProcessInfo.processInfo.systemUptime,
            loadAverage: load,
            topCPUProcesses: procs.cpu,
            topMemoryProcesses: procs.mem,
            allProcesses: procs.all,
            diagnosis: diag
        )
    }

    func buildDiagnosis(
        cpu: (total: Double, user: Double, system: Double, idle: Double),
        memory: MemoryStats,
        disk: DiskStats,
        thermal: ProcessInfo.ThermalState,
        temperatures: TemperatureStats,
        topCPU: [ProcessItem],
        topMem: [ProcessItem]
    ) -> BottleneckDiagnosis {
        let swapGB = Double(memory.swapUsedBytes) / 1_073_741_824.0
        let totalRAMGB = max(8.0, Double(memory.totalBytes) / 1_073_741_824.0)
        let criticalSwapGB = max(6.0, totalRAMGB * 0.50)
        let warningSwapGB = max(2.5, totalRAMGB * 0.25)
        let freeDiskGB = Double(disk.freeBytes) / 1_073_741_824.0
        let topRAMApp = topMem.first
        let topCPUApp = topCPU.first

        if thermal == .critical || thermal == .serious || (temperatures.cpuCelsius ?? 0) >= 92.0 {
            let tempStr = temperatures.cpuCelsius.map { String(format: " (CPU %.1f°C)", $0) } ?? ""
            return BottleneckDiagnosis(
                severity: .critical,
                headline: "เครื่องร้อนจัด (Thermal Throttling)\(tempStr)",
                detail: "macOS อาจลดความเร็ว CPU ลงเพื่อระบายความร้อน แนะนำลดงานหนักหรือตรวจสอบช่องระบายอากาศ",
                culpritName: topCPUApp?.name,
                culpritPID: topCPUApp?.id
            )
        }

        if swapGB >= criticalSwapGB || memory.pressureLevel == .critical {
            let culpritText: String
            if let app = topRAMApp {
                let mb = Double(app.rssBytes) / 1_048_576.0
                culpritText = "ตัวที่ใช้ RAM สูงสุดคือ \(app.name) (~\(String(format: "%.0f MB", mb)))"
            } else {
                culpritText = "แนะนำปิดแอปหรือแท็บเบราว์เซอร์ที่ไม่ได้ใช้งาน"
            }
            return BottleneckDiagnosis(
                severity: .critical,
                headline: String(format: "RAM ตึงตัวหนัก — ใช้ Swap สูง %.1f GB", swapGB),
                detail: "ระบบต้องยืม SSD มาทำ RAM สำรองจำนวนมาก ทำให้เกิดอาการหน่วงและเร่งการสึกหรอของ SSD • \(culpritText)",
                culpritName: topRAMApp?.name,
                culpritPID: topRAMApp?.id
            )
        }

        if cpu.total >= 85.0 {
            let culpritText = topCPUApp.map { "ตัวการหลัก: \($0.name) (\(String(format: "%.1f%%", $0.cpuPercent)))" } ?? "มีโปรเซสกำลังใช้ CPU หนัก"
            return BottleneckDiagnosis(
                severity: .warning,
                headline: String(format: "CPU ทำงานหนักมาก (%.1f%%)", cpu.total),
                detail: cpu.system > cpu.user
                    ? "System/Kernel ใช้ CPU สูง (\(String(format: "%.1f%%", cpu.system))) มักเกิดจากการสลับ RAM หรือ I/O • \(culpritText)"
                    : culpritText,
                culpritName: topCPUApp?.name,
                culpritPID: topCPUApp?.id
            )
        }

        if swapGB >= warningSwapGB || memory.pressureLevel == .warning {
            let culpritText = topRAMApp.map { "แอปที่ใช้ RAM มากสุด: \($0.name)" } ?? "ควรปิดแอปเบื้องหลังที่ไม่จำเป็น"
            return BottleneckDiagnosis(
                severity: .warning,
                headline: String(format: "RAM เริ่มตึงตัว (Swap %.1f GB)", swapGB),
                detail: "เริ่มมีการยืม SSD มาทำ Swap แล้ว หากเปิดแอปเพิ่มอาจเริ่มกระตุก • \(culpritText)",
                culpritName: topRAMApp?.name,
                culpritPID: topRAMApp?.id
            )
        }

        if freeDiskGB > 0 && freeDiskGB < 25.0 {
            return BottleneckDiagnosis(
                severity: .warning,
                headline: String(format: "พื้นที่ SSD เหลือน้อย (%.1f GB)", freeDiskGB),
                detail: "ควรเหลือพื้นที่ว่างอย่างน้อย 30–40 GB เพื่อรองรับไฟล์ Swap และการกระจายการเขียนของ SSD",
                culpritName: nil,
                culpritPID: nil
            )
        }

        return BottleneckDiagnosis(
            severity: .healthy,
            headline: "สุขภาพระบบปกติ — สมรรถภาพดีเยี่ยม",
            detail: String(format: "CPU %.1f%% · Swap %.1f GB · พื้นที่ว่าง %.1f GB", cpu.total, swapGB, freeDiskGB),
            culpritName: nil,
            culpritPID: nil
        )
    }

    static func terminateProcess(pid: Int32, force: Bool) -> Bool {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        guard pid > 1 && pid != selfPID else { return false }
        let sig = force ? SIGKILL : SIGTERM
        return Darwin.kill(pid, sig) == 0
    }

    private func readAggregateCPU() -> (total: Double, user: Double, system: Double, idle: Double) {
        var size = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        var cpuInfo = host_cpu_load_info()

        let result = withUnsafeMutablePointer(to: &cpuInfo) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &size)
            }
        }

        guard result == KERN_SUCCESS else {
            return (0, 0, 0, 100)
        }

        defer { prevCPUInfo = cpuInfo }
        guard let prev = prevCPUInfo else {
            return (0, 0, 0, 100)
        }

        let userDiff = Double(cpuInfo.cpu_ticks.0 &- prev.cpu_ticks.0)
        let sysDiff = Double(cpuInfo.cpu_ticks.1 &- prev.cpu_ticks.1)
        let idleDiff = Double(cpuInfo.cpu_ticks.2 &- prev.cpu_ticks.2)
        let niceDiff = Double(cpuInfo.cpu_ticks.3 &- prev.cpu_ticks.3)

        let totalTicks = userDiff + sysDiff + idleDiff + niceDiff
        guard totalTicks > 0 else { return (0, 0, 0, 100) }

        let userPct = ((userDiff + niceDiff) / totalTicks) * 100.0
        let sysPct = (sysDiff / totalTicks) * 100.0
        let idlePct = (idleDiff / totalTicks) * 100.0
        let totalPct = min(100.0, max(0.0, userPct + sysPct))

        return (totalPct, userPct, sysPct, idlePct)
    }

    private func readPerCoreCPU() -> [CoreUsage] {
        var numCPUs: natural_t = 0
        var cpuInfoPtr: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfoPtr,
            &numCPUInfo
        )

        guard result == KERN_SUCCESS, let info = cpuInfoPtr else {
            return []
        }

        defer {
            let byteSize = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), byteSize)
        }

        let stride = Int(CPU_STATE_MAX)
        var currentTicks: [(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)] = []
        currentTicks.reserveCapacity(Int(numCPUs))

        for i in 0..<Int(numCPUs) {
            let base = i * stride
            let user = UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])
            let system = UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)])
            let idle = UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])
            let nice = UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)])
            currentTicks.append((user, system, idle, nice))
        }

        defer { prevPerCoreTicks = currentTicks }

        func coreKindAndIndex(_ rawIndex: Int) -> (CoreKind, Int) {
            // Apple Silicon enumerates Efficiency cores first, then Performance cores
            if efficiencyCoreCount > 0 && performanceCoreCount > 0 {
                if rawIndex < efficiencyCoreCount {
                    return (.efficiency, rawIndex + 1)
                }
                return (.performance, (rawIndex - efficiencyCoreCount) + 1)
            }
            return (.performance, rawIndex + 1)
        }

        guard prevPerCoreTicks.count == currentTicks.count else {
            return (0..<Int(numCPUs)).map { i in
                let (kind, idx) = coreKindAndIndex(i)
                return CoreUsage(id: i, kind: kind, kindIndex: idx, user: 0, system: 0)
            }
        }

        var usages: [CoreUsage] = []
        usages.reserveCapacity(Int(numCPUs))

        for i in 0..<Int(numCPUs) {
            let (kind, idx) = coreKindAndIndex(i)
            let cur = currentTicks[i]
            let prev = prevPerCoreTicks[i]
            let userDiff = Double(cur.user &- prev.user) + Double(cur.nice &- prev.nice)
            let sysDiff = Double(cur.system &- prev.system)
            let idleDiff = Double(cur.idle &- prev.idle)
            let total = userDiff + sysDiff + idleDiff

            if total > 0 {
                usages.append(CoreUsage(
                    id: i,
                    kind: kind,
                    kindIndex: idx,
                    user: (userDiff / total) * 100.0,
                    system: (sysDiff / total) * 100.0
                ))
            } else {
                usages.append(CoreUsage(id: i, kind: kind, kindIndex: idx, user: 0, system: 0))
            }
        }
        return usages
    }

    private func readMemory() -> MemoryStats {
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)

        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        var vmStats = vm_statistics64()

        let result = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &size)
            }
        }

        // Read Swap usage via sysctl vm.swapusage
        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        let swapOK = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0
        let swapTotal = swapOK ? UInt64(swap.xsu_total) : 0
        let swapUsed = swapOK ? UInt64(swap.xsu_used) : 0
        let swapFree = swapOK ? UInt64(swap.xsu_avail) : 0

        let freeLevel = Int(Self.readSysctlInt32("kern.memorystatus_level") ?? 50)
        let swapGB = Double(swapUsed) / 1_073_741_824.0
        let pressure: MemoryPressureLevel
        if freeLevel <= 15 || swapGB >= 6.0 {
            pressure = .critical
        } else if freeLevel <= 30 || swapGB >= 2.5 {
            pressure = .warning
        } else {
            pressure = .normal
        }

        guard result == KERN_SUCCESS else {
            return MemoryStats(
                totalBytes: totalPhysicalMemory,
                usedBytes: 0,
                activeBytes: 0,
                wiredBytes: 0,
                compressedBytes: 0,
                freeBytes: totalPhysicalMemory,
                swapTotalBytes: swapTotal,
                swapUsedBytes: swapUsed,
                swapFreeBytes: swapFree,
                freePercentLevel: freeLevel,
                pressureLevel: pressure
            )
        }

        let ps = UInt64(pageSize)
        let active = UInt64(vmStats.active_count) * ps
        let wired = UInt64(vmStats.wire_count) * ps
        let compressed = UInt64(vmStats.compressor_page_count) * ps
        let internalPages = UInt64(vmStats.internal_page_count) * ps
        let purgeable = UInt64(vmStats.purgeable_count) * ps

        let appMemory = internalPages > purgeable ? (internalPages - purgeable) : 0
        let used = min(totalPhysicalMemory, appMemory + wired + compressed)
        let free = totalPhysicalMemory > used ? (totalPhysicalMemory - used) : 0

        return MemoryStats(
            totalBytes: totalPhysicalMemory,
            usedBytes: used,
            activeBytes: active,
            wiredBytes: wired,
            compressedBytes: compressed,
            freeBytes: free,
            swapTotalBytes: swapTotal,
            swapUsedBytes: swapUsed,
            swapFreeBytes: swapFree,
            freePercentLevel: freeLevel,
            pressureLevel: pressure
        )
    }

    private func readDisk() -> DiskStats {
        let url = URL(fileURLWithPath: "/")
        var total: UInt64 = 0
        var free: UInt64 = 0

        if let values = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]) {
            total = UInt64(values.volumeTotalCapacity ?? 0)
            if let importantFree = values.volumeAvailableCapacityForImportantUsage, importantFree > 0 {
                free = UInt64(importantFree)
            } else if let availFree = values.volumeAvailableCapacity, availFree > 0 {
                free = UInt64(availFree)
            }
        }

        if free == 0 || total == 0 {
            if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: "/") {
                if total == 0, let sysSize = attrs[.systemSize] as? NSNumber {
                    total = sysSize.uint64Value
                }
                if free == 0, let sysFree = attrs[.systemFreeSize] as? NSNumber {
                    free = sysFree.uint64Value
                }
            }
        }

        let io = readDiskIO()
        return DiskStats(totalBytes: total, freeBytes: free, readBytesPerSec: io.readPerSec, writeBytesPerSec: io.writePerSec)
    }

    private func readDiskIO() -> (readPerSec: Double, writePerSec: Double) {
        let match = IOServiceMatching("IOBlockStorageDriver")
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, match, &iter) == KERN_SUCCESS else {
            return (0, 0)
        }
        defer { IOObjectRelease(iter) }

        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0

        var service = IOIteratorNext(iter)
        while service != 0 {
            if let props = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] {
                if let r = props["Bytes (Read)"] as? NSNumber {
                    totalRead &+= r.uint64Value
                }
                if let w = props["Bytes (Write)"] as? NSNumber {
                    totalWrite &+= w.uint64Value
                }
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iter)
        }

        let now = Date()
        defer { prevDiskIO = (totalRead, totalWrite, now) }

        guard let prev = prevDiskIO else { return (0, 0) }
        let dt = max(0.1, now.timeIntervalSince(prev.timestamp))
        let rDiff = totalRead >= prev.readBytes ? Double(totalRead - prev.readBytes) : 0
        let wDiff = totalWrite >= prev.writeBytes ? Double(totalWrite - prev.writeBytes) : 0
        return (rDiff / dt, wDiff / dt)
    }

    private func readBattery() -> BatteryStats {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              !list.isEmpty else {
            return BatteryStats(isPresent: false, percent: 100, isCharging: false, powerSource: "AC")
        }

        for ps in list {
            if let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] {
                let current = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 0
                let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int ?? 100
                let pct = maxCap > 0 ? Int((Double(current) / Double(maxCap)) * 100.0) : current
                let isCharging = desc[kIOPSIsChargingKey as String] as? Bool ?? false
                let state = desc[kIOPSPowerSourceStateKey as String] as? String ?? "Battery"
                return BatteryStats(isPresent: true, percent: pct, isCharging: isCharging, powerSource: state)
            }
        }
        return BatteryStats(isPresent: false, percent: 100, isCharging: false, powerSource: "AC")
    }

    private func readNetwork() -> NetworkStats {
        var addrs: UnsafeMutablePointer<ifaddrs>?
        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0

        if getifaddrs(&addrs) == 0, let first = addrs {
            var cur: UnsafeMutablePointer<ifaddrs>? = first
            while let ptr = cur {
                let flags = Int32(ptr.pointee.ifa_flags)
                let isUp = (flags & IFF_UP) != 0
                let isLoopback = (flags & IFF_LOOPBACK) != 0

                if isUp && !isLoopback,
                   let addr = ptr.pointee.ifa_addr,
                   addr.pointee.sa_family == UInt8(AF_LINK),
                   let data = ptr.pointee.ifa_data {
                    let name = String(cString: ptr.pointee.ifa_name)
                    if name.hasPrefix("en") {
                        let ifd = data.assumingMemoryBound(to: if_data.self).pointee
                        totalIn &+= UInt64(ifd.ifi_ibytes)
                        totalOut &+= UInt64(ifd.ifi_obytes)
                    }
                }
                cur = ptr.pointee.ifa_next
            }
            freeifaddrs(first)
        }

        let now = Date()
        defer { prevNetBytes = (totalIn, totalOut, now) }

        guard let prev = prevNetBytes else {
            return NetworkStats(downloadBytesPerSec: 0, uploadBytesPerSec: 0, totalDownloadedBytes: totalIn, totalUploadedBytes: totalOut)
        }

        let dt = max(0.1, now.timeIntervalSince(prev.timestamp))
        let inDiff = totalIn >= prev.inBytes ? Double(totalIn - prev.inBytes) : 0
        let outDiff = totalOut >= prev.outBytes ? Double(totalOut - prev.outBytes) : 0

        return NetworkStats(
            downloadBytesPerSec: inDiff / dt,
            uploadBytesPerSec: outDiff / dt,
            totalDownloadedBytes: totalIn,
            totalUploadedBytes: totalOut
        )
    }

    private func readLoadAverage() -> (Double, Double, Double) {
        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 {
            return (loads[0], loads[1], loads[2])
        }
        return (0, 0, 0)
    }

    private func readProcesses() -> (cpu: [ProcessItem], mem: [ProcessItem], all: [ProcessItem]) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-Arco", "pid,pcpu,pmem,rss,comm"]

        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()

        do {
            try task.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()

            guard let output = String(data: data, encoding: .utf8) else { return ([], [], []) }
            let lines = output.split(separator: "\n").dropFirst()
            var allItems: [ProcessItem] = []

            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                let parts = trimmed.split(maxSplits: 4, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
                guard parts.count == 5,
                      let pid = Int32(parts[0]),
                      let cpu = Double(parts[1]),
                      let mem = Double(parts[2]),
                      let rssKB = UInt64(parts[3]) else {
                    continue
                }
                let rawName = String(parts[4])
                let name = (rawName as NSString).lastPathComponent
                allItems.append(ProcessItem(
                    id: pid,
                    name: name,
                    cpuPercent: cpu,
                    memPercent: mem,
                    rssBytes: rssKB * 1024
                ))
            }

            let topCPU = Array(allItems.prefix(10))
            let topMem = Array(allItems.sorted { $0.rssBytes > $1.rssBytes }.prefix(10))
            return (topCPU, topMem, Array(allItems.prefix(80)))
        } catch {
            return ([], [], [])
        }
    }

    static func groupProcesses(_ items: [ProcessItem]) -> [GroupedProcessItem] {
        var buckets: [String: (pids: [Int32], cpu: Double, rss: UInt64)] = [:]
        for p in items {
            let key = normalizeAppName(p.name)
            var entry = buckets[key] ?? ([], 0, 0)
            entry.pids.append(p.id)
            entry.cpu += p.cpuPercent
            entry.rss += p.rssBytes
            buckets[key] = entry
        }
        return buckets.map { key, val in
            GroupedProcessItem(
                id: key,
                displayName: key,
                pids: val.pids,
                totalCPU: val.cpu,
                totalRSSBytes: val.rss
            )
        }
    }

    private static func normalizeAppName(_ raw: String) -> String {
        var name = raw
        let suffixes = [
            " Helper (Renderer)", " Helper (GPU)", " Helper (Plugin)", " Helper (Alerts)",
            " Helper", " Web Content", " Networking", " Graphics and Media"
        ]
        for s in suffixes {
            if name.hasSuffix(s) {
                name = String(name.dropLast(s.count))
                break
            }
        }
        return name
    }

    private static func readSysctlString(_ name: String) -> String? {
        var size: Int = 0
        sysctlbyname(name, nil, &size, nil, 0)
        guard size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname(name, &buffer, &size, nil, 0)
        return String(cString: buffer)
    }

    private static func readSysctlInt32(_ name: String) -> Int32? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }
}

// MARK: - Apple Silicon Thermal Sensors (IOHIDEventSystemClient)

@_silgen_name("IOHIDEventSystemClientCreate")
private func _IOHIDEventSystemClientCreate(_ allocator: CFAllocator?) -> UnsafeMutableRawPointer?

@_silgen_name("IOHIDEventSystemClientSetMatching")
private func _IOHIDEventSystemClientSetMatching(_ client: UnsafeMutableRawPointer, _ match: CFDictionary) -> Int32

@_silgen_name("IOHIDEventSystemClientCopyServices")
private func _IOHIDEventSystemClientCopyServices(_ client: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?

@_silgen_name("IOHIDServiceClientCopyProperty")
private func _IOHIDServiceClientCopyProperty(_ service: UnsafeMutableRawPointer, _ key: CFString) -> UnsafeMutableRawPointer?

@_silgen_name("IOHIDServiceClientCopyEvent")
private func _IOHIDServiceClientCopyEvent(_ service: UnsafeMutableRawPointer, _ type: Int64, _ options: Int32, _ timeout: Int64) -> UnsafeMutableRawPointer?

@_silgen_name("IOHIDEventGetFloatValue")
private func _IOHIDEventGetFloatValue(_ event: UnsafeMutableRawPointer, _ field: Int32) -> Double

private final class AppleSiliconThermalReader {
    private var client: UnsafeMutableRawPointer?

    init() {
        if let created = _IOHIDEventSystemClientCreate(kCFAllocatorDefault) {
            let match: [String: Any] = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5]
            _ = _IOHIDEventSystemClientSetMatching(created, match as CFDictionary)
            self.client = created
        }
    }

    deinit {
        if let client {
            Unmanaged<CFTypeRef>.fromOpaque(client).release()
        }
    }

    func read() -> TemperatureStats {
        guard let client,
              let rawServices = _IOHIDEventSystemClientCopyServices(client) else {
            return TemperatureStats(cpuCelsius: nil, gpuCelsius: nil, ssdCelsius: nil, socMaxCelsius: nil)
        }

        let services = Unmanaged<CFArray>.fromOpaque(rawServices).takeRetainedValue() as [AnyObject]
        let kEventTypeTemp: Int64 = 15
        let kEventFieldTempLevel: Int32 = 15 << 16

        var cpuReadings: [Double] = []
        var gpuReadings: [Double] = []
        var ssdReadings: [Double] = []
        var allSocReadings: [Double] = []

        for svc in services {
            let servicePtr = Unmanaged.passUnretained(svc).toOpaque()
            guard let rawEvent = _IOHIDServiceClientCopyEvent(servicePtr, kEventTypeTemp, 0, 0) else {
                continue
            }
            let temp = _IOHIDEventGetFloatValue(rawEvent, kEventFieldTempLevel)
            Unmanaged<CFTypeRef>.fromOpaque(rawEvent).release()

            guard temp > 5.0 && temp < 125.0 else { continue }

            var productName = ""
            if let rawProp = _IOHIDServiceClientCopyProperty(servicePtr, "Product" as CFString) {
                let cfVal = Unmanaged<CFTypeRef>.fromOpaque(rawProp).takeRetainedValue()
                if let str = cfVal as? String {
                    productName = str
                }
            }

            if productName.contains("pACC MTR") || productName.contains("eACC MTR") || productName.contains("PMGR SOC Die") {
                cpuReadings.append(temp)
                allSocReadings.append(temp)
            } else if productName.contains("GPU MTR") {
                gpuReadings.append(temp)
                allSocReadings.append(temp)
            } else if productName.contains("NAND") {
                ssdReadings.append(temp)
            } else if productName.contains("SOC MTR") || productName.contains("PMU tdie") {
                allSocReadings.append(temp)
            }
        }

        let avg = { (arr: [Double]) -> Double? in
            guard !arr.isEmpty else { return nil }
            return arr.reduce(0, +) / Double(arr.count)
        }

        let cpuTemp = avg(cpuReadings) ?? avg(allSocReadings)
        let gpuTemp = avg(gpuReadings)
        let ssdTemp = avg(ssdReadings)
        let maxTemp = allSocReadings.max()

        return TemperatureStats(
            cpuCelsius: cpuTemp,
            gpuCelsius: gpuTemp,
            ssdCelsius: ssdTemp,
            socMaxCelsius: maxTemp
        )
    }
}
