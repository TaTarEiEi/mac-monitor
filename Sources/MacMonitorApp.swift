import AppKit
import Carbon
import SwiftUI
import Combine

@main
struct MacMonitorEntry {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--once") {
            runCLI(once: true)
            return
        }
        if args.contains("--cli") {
            runCLI(once: false)
            return
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    static func runCLI(once: Bool) {
        let engine = SystemMonitorEngine()
        Thread.sleep(forTimeInterval: 0.5)

        while true {
            let s = engine.sample(includeProcesses: true)
            let gb = { (b: UInt64) in String(format: "%.1f GB", Double(b) / 1_073_741_824.0) }
            let rate = { (bps: Double) in
                bps >= 1_048_576
                    ? String(format: "%.1f MB/s", bps / 1_048_576.0)
                    : String(format: "%.0f KB/s", bps / 1024.0)
            }
            if !once {
                print("\u{001B}[2J\u{001B}[H", terminator: "")
            }
            print("==========================================")
            print(" MacMonitor - \(s.cpuModel) (\(s.performanceCoreCount)P+\(s.efficiencyCoreCount)E) (\(s.osVersion))")
            print("==========================================")
            print(String(format: " CPU Total : %5.1f%%  (User: %.1f%% | Sys: %.1f%% | Idle: %.1f%%)",
                         s.totalCPU, s.userCPU, s.systemCPU, s.idleCPU))
            let coreStr = s.perCore.map { String(format: "%@:%.0f%%", $0.shortLabel, $0.total) }.joined(separator: "  ")
            print(" Per-Core  : \(coreStr)")
            print(String(format: " RAM Used  : %@ / %@ (%.1f%%)  |  Pressure: %@", gb(s.memory.usedBytes), gb(s.memory.totalBytes), s.memory.usedPercent, s.memory.pressureLevel.rawValue))
            print(" Swap Used : \(gb(s.memory.swapUsedBytes)) / \(gb(s.memory.swapTotalBytes))")
            print(String(format: " Disk Used : %@ / %@ (%.1f%% free: %@)  |  R: %@  W: %@", gb(s.disk.usedBytes), gb(s.disk.totalBytes), s.disk.usedPercent, gb(s.disk.freeBytes), rate(s.disk.readBytesPerSec), rate(s.disk.writeBytesPerSec)))
            print(" Network   : ↓ \(rate(s.network.downloadBytesPerSec))  |  ↑ \(rate(s.network.uploadBytesPerSec))")
            let fmtTemp = { (v: Double?) in v.map { String(format: "%.1f°C", $0) } ?? "N/A" }
            print(" Temp (°C) : CPU \(fmtTemp(s.temperatures.cpuCelsius)) | GPU \(fmtTemp(s.temperatures.gpuCelsius)) | SSD \(fmtTemp(s.temperatures.ssdCelsius)) | Peak \(fmtTemp(s.temperatures.socMaxCelsius))")
            if s.battery.isPresent {
                print(" Battery   : \(s.battery.percent)% (\(s.battery.isCharging ? "Charging" : s.battery.powerSource))")
            }
            print(String(format: " Load Avg  : %.2f, %.2f, %.2f", s.loadAverage.0, s.loadAverage.1, s.loadAverage.2))
            print(" Doctor    : [\(s.diagnosis.severity.rawValue)] \(s.diagnosis.headline)")
            print("------------------------------------------")
            print(" Top Processes (CPU):")
            for p in s.topCPUProcesses.prefix(5) {
                print(String(format: "   %-20s PID %-6d CPU %5.1f%%  RAM %@", (p.name as NSString).utf8String!, p.id, p.cpuPercent, gb(p.rssBytes)))
            }
            print("==========================================")
            fflush(stdout)

            if once { break }
            Thread.sleep(forTimeInterval: 1.0)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var window: NSWindow!
    private var overlayPanel: NSPanel!
    private var store: MonitorStore!
    private var overlaySettings: OverlaySettings!
    private var hotkeyManager: GlobalHotkeyManager!

    private var toggleOverlayMenuItem: NSMenuItem!
    private var clickThroughMenuItem: NSMenuItem!
    private var cancellables = Set<AnyCancellable>()
    private var lastAppliedPosition: OverlayPosition?
    private var isProgrammaticMove = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = MonitorStore()
        overlaySettings = OverlaySettings()
        hotkeyManager = GlobalHotkeyManager()

        setupMainMenu()
        setupStatusBar()
        setupDashboardWindow()
        setupOverlayPanel()
        setupHotkeys()
        bindSettings()

        showDashboard()
        syncOverlayState(forceReposition: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showDashboard()
        }
        return true
    }

    // MARK: - Status Bar
    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusBarTitle(snapshot: store.snapshot)

        let menu = NSMenu()
        let openItem = NSMenuItem(title: "เปิดหน้าต่าง MacMonitor", action: #selector(showDashboard), keyEquivalent: "o")
        openItem.target = self
        menu.addItem(openItem)

        let timelineItem = NSMenuItem(title: "ย้อนเวลาดู Timeline...", action: #selector(openTimeline), keyEquivalent: "t")
        timelineItem.target = self
        menu.addItem(timelineItem)

        let settingsItem = NSMenuItem(title: "ตั้งค่า Overlay HUD...", action: #selector(openOverlaySettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(NSMenuItem.separator())

        toggleOverlayMenuItem = NSMenuItem(title: "แสดง Overlay HUD (⌥R)", action: #selector(toggleOverlay), keyEquivalent: "")
        toggleOverlayMenuItem.target = self
        menu.addItem(toggleOverlayMenuItem)

        clickThroughMenuItem = NSMenuItem(title: "โหมดทะลุเมาส์ Click-Through (⌥⇧R)", action: #selector(toggleClickThrough), keyEquivalent: "")
        clickThroughMenuItem.target = self
        menu.addItem(clickThroughMenuItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "ออกจากโปรแกรม (Quit)", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu

        store.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] snap in
                self?.updateStatusBarTitle(snapshot: snap)
            }
            .store(in: &cancellables)
    }

    private func updateStatusBarTitle(snapshot: SystemSnapshot) {
        guard let button = statusItem.button else { return }
        if let image = NSImage(systemSymbolName: "cpu", accessibilityDescription: "CPU") {
            image.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
        }
        var parts: [String] = []
        if overlaySettings.menuBarShowCPU {
            parts.append(String(format: "%.0f%%", snapshot.totalCPU))
        }
        if overlaySettings.menuBarShowTemp, let temp = snapshot.temperatures.cpuCelsius {
            parts.append(String(format: "%.0f°C", temp))
        }
        if overlaySettings.menuBarShowRAM {
            parts.append(String(format: "RAM %.0f%%", snapshot.memory.usedPercent))
        }
        if overlaySettings.menuBarShowSwap {
            let swapGB = Double(snapshot.memory.swapUsedBytes) / 1_073_741_824.0
            parts.append(String(format: "Sw %.1fG", swapGB))
        }
        button.title = parts.isEmpty ? " MacMonitor" : " " + parts.joined(separator: " · ")
    }

    // MARK: - Dashboard Window
    private func setupDashboardWindow() {
        let contentView = DashboardView(store: store, overlaySettings: overlaySettings)
        let hosting = NSHostingView(rootView: contentView)

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 840, height: 780),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MacMonitor — ตัวตรวจวัดและวินิจฉัยสุขภาพเครื่อง Mac"
        window.contentView = hosting
        window.center()
        window.isReleasedWhenClosed = false
    }

    // MARK: - Floating NVIDIA-Style Overlay Panel
    private func setupOverlayPanel() {
        let hudView = OverlayHUDView(
            store: store,
            settings: overlaySettings,
            onOpenSettings: { [weak self] in
                self?.openOverlaySettings()
            },
            onHideOverlay: { [weak self] in
                self?.overlaySettings.isOverlayEnabled = false
            }
        )
        let hosting = NSHostingView(rootView: hudView)
        hosting.sizingOptions = [.intrinsicContentSize]

        overlayPanel = NSPanel(
            contentRect: NSRect(x: 100, y: 100, width: 300, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        overlayPanel.contentView = hosting
        overlayPanel.isOpaque = false
        overlayPanel.backgroundColor = .clear
        overlayPanel.hasShadow = false
        overlayPanel.level = .statusBar
        overlayPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        overlayPanel.hidesOnDeactivate = false
        overlayPanel.delegate = self

        store.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.resizeAndSnapOverlayIfNeeded()
            }
            .store(in: &cancellables)
    }

    private func bindSettings() {
        overlaySettings.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.syncOverlayState(forceReposition: false)
                }
            }
            .store(in: &cancellables)

        store.$isScreenShareOrMeetingActive
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncOverlayState(forceReposition: false)
            }
            .store(in: &cancellables)
    }

    private func syncOverlayState(forceReposition: Bool) {
        let targetPolicy: NSApplication.ActivationPolicy = overlaySettings.hideDockIcon ? .accessory : .regular
        if NSApp.activationPolicy() != targetPolicy {
            NSApp.setActivationPolicy(targetPolicy)
        }
        updateStatusBarTitle(snapshot: store.snapshot)

        let autoHidden = overlaySettings.autoHideDuringMeeting && store.isScreenShareOrMeetingActive
        let visible = overlaySettings.isOverlayEnabled && !autoHidden
        let clickThrough = overlaySettings.isClickThrough

        toggleOverlayMenuItem?.state = overlaySettings.isOverlayEnabled ? .on : .off
        clickThroughMenuItem?.state = clickThrough ? .on : .off

        overlayPanel.ignoresMouseEvents = clickThrough
        overlayPanel.isMovableByWindowBackground = !clickThrough

        if visible {
            resizeAndSnapOverlayIfNeeded(forceReposition: forceReposition || lastAppliedPosition != overlaySettings.position)
            overlayPanel.orderFrontRegardless()
        } else {
            overlayPanel.orderOut(nil)
        }
    }

    private func resizeAndSnapOverlayIfNeeded(forceReposition: Bool = false) {
        guard let contentView = overlayPanel.contentView else { return }
        let fitting = contentView.fittingSize
        if fitting.width > 20 && fitting.height > 20 {
            let currentFrame = overlayPanel.frame
            if abs(currentFrame.width - fitting.width) > 1 || abs(currentFrame.height - fitting.height) > 1 {
                overlayPanel.setContentSize(fitting)
            }
        }

        let pos = overlaySettings.position
        if pos == .custom {
            if forceReposition,
               let savedX = UserDefaults.standard.object(forKey: "overlay.customX") as? Double,
               let savedY = UserDefaults.standard.object(forKey: "overlay.customY") as? Double {
                isProgrammaticMove = true
                overlayPanel.setFrameOrigin(NSPoint(x: savedX, y: savedY))
                isProgrammaticMove = false
            }
            lastAppliedPosition = pos
            return
        }

        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let size = overlayPanel.frame.size
        let margin: CGFloat = 14

        let origin: NSPoint
        switch pos {
        case .topRight:
            origin = NSPoint(x: visible.maxX - size.width - margin, y: visible.maxY - size.height - margin)
        case .topLeft:
            origin = NSPoint(x: visible.minX + margin, y: visible.maxY - size.height - margin)
        case .bottomRight:
            origin = NSPoint(x: visible.maxX - size.width - margin, y: visible.minY + margin)
        case .bottomLeft:
            origin = NSPoint(x: visible.minX + margin, y: visible.minY + margin)
        case .custom:
            origin = overlayPanel.frame.origin
        }

        if forceReposition || lastAppliedPosition != pos || overlayPanel.frame.origin != origin {
            isProgrammaticMove = true
            overlayPanel.setFrameOrigin(origin)
            isProgrammaticMove = false
        }
        lastAppliedPosition = pos
    }

    func windowDidMove(_ notification: Notification) {
        guard !isProgrammaticMove,
              let moved = notification.object as? NSWindow,
              moved === overlayPanel else {
            return
        }
        let origin = overlayPanel.frame.origin
        UserDefaults.standard.set(Double(origin.x), forKey: "overlay.customX")
        UserDefaults.standard.set(Double(origin.y), forKey: "overlay.customY")
        if overlaySettings.position != .custom {
            overlaySettings.position = .custom
        }
    }

    // MARK: - Global Hotkeys
    private func setupHotkeys() {
        hotkeyManager.register(id: 1, keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(optionKey)) { [weak self] in
            self?.toggleOverlay()
        }
        hotkeyManager.register(id: 2, keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(optionKey | shiftKey)) { [weak self] in
            self?.toggleClickThrough()
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu()
        let quitItem = NSMenuItem(title: "Quit MacMonitor", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func showDashboard() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openTimeline() {
        overlaySettings.activeTab = .timeline
        showDashboard()
    }

    @objc private func openOverlaySettings() {
        overlaySettings.activeTab = .overlay
        showDashboard()
    }

    @objc private func toggleOverlay() {
        overlaySettings.isOverlayEnabled.toggle()
    }

    @objc private func toggleClickThrough() {
        overlaySettings.isClickThrough.toggle()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
