import SwiftUI

enum OverlayLayout: String, CaseIterable, Identifiable {
    case minimal = "Minimal"
    case standard = "Standard"
    case detailed = "Detailed"

    var id: String { rawValue }
    var thaiLabel: String {
        switch self {
        case .minimal: return "Minimal (แถบเล็ก)"
        case .standard: return "Standard (แบบ NVIDIA)"
        case .detailed: return "Detailed (ละเอียด)"
        }
    }
}

enum OverlayPosition: String, CaseIterable, Identifiable {
    case topRight = "topRight"
    case topLeft = "topLeft"
    case bottomRight = "bottomRight"
    case bottomLeft = "bottomLeft"
    case custom = "custom"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .topRight: return "ขวาบน"
        case .topLeft: return "ซ้ายบน"
        case .bottomRight: return "ขวาล่าง"
        case .bottomLeft: return "ซ้ายล่าง"
        case .custom: return "ลากวางเอง"
        }
    }
}

enum OverlayTheme: String, CaseIterable, Identifiable {
    case nvidiaGreen = "nvidiaGreen"
    case cyberCyan = "cyberCyan"
    case amberGold = "amberGold"
    case pureWhite = "pureWhite"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .nvidiaGreen: return "NVIDIA Green"
        case .cyberCyan: return "Cyber Cyan"
        case .amberGold: return "Amber"
        case .pureWhite: return "White"
        }
    }

    var color: Color {
        switch self {
        case .nvidiaGreen: return Color(red: 0.463, green: 0.725, blue: 0.0) // #76B900
        case .cyberCyan: return Color(red: 0.15, green: 0.85, blue: 0.95)
        case .amberGold: return Color(red: 1.0, green: 0.72, blue: 0.15)
        case .pureWhite: return .white
        }
    }
}

enum DashboardTab: String, CaseIterable, Identifiable {
    case monitor = "Monitor"
    case timeline = "Timeline"
    case overlay = "Overlay HUD"
    var id: String { rawValue }
}

@MainActor
final class OverlaySettings: ObservableObject {
    @Published var activeTab: DashboardTab = .monitor
    @AppStorage("overlay.enabled") var isOverlayEnabled: Bool = true
    @AppStorage("overlay.clickThrough") var isClickThrough: Bool = false
    @AppStorage("overlay.layout") var layoutModeRaw: String = OverlayLayout.standard.rawValue
    @AppStorage("overlay.position") var positionRaw: String = OverlayPosition.topRight.rawValue
    @AppStorage("overlay.theme") var themeRaw: String = OverlayTheme.nvidiaGreen.rawValue
    @AppStorage("overlay.opacity") var opacity: Double = 0.80
    @AppStorage("overlay.scale") var scale: Double = 1.0

    @AppStorage("overlay.showCPU") var showCPU: Bool = true
    @AppStorage("overlay.showCPUGraph") var showCPUGraph: Bool = true
    @AppStorage("overlay.showPerCore") var showPerCore: Bool = true
    @AppStorage("overlay.showRAM") var showRAM: Bool = true
    @AppStorage("overlay.showSwap") var showSwap: Bool = true
    @AppStorage("overlay.showNetwork") var showNetwork: Bool = true
    @AppStorage("overlay.showDisk") var showDisk: Bool = false
    @AppStorage("overlay.showBattery") var showBattery: Bool = true
    @AppStorage("overlay.showThermal") var showThermal: Bool = true
    @AppStorage("overlay.showTopProcess") var showTopProcess: Bool = true
    @AppStorage("overlay.showBottleneck") var showBottleneckBanner: Bool = true
    @AppStorage("overlay.autoHideMeeting") var autoHideDuringMeeting: Bool = false
    @AppStorage("overlay.highLoadAlert") var enableHighLoadAlert: Bool = true

    @AppStorage("app.hideDockIcon") var hideDockIcon: Bool = false
    @AppStorage("app.menuBarCPU") var menuBarShowCPU: Bool = true
    @AppStorage("app.menuBarTemp") var menuBarShowTemp: Bool = true
    @AppStorage("app.menuBarRAM") var menuBarShowRAM: Bool = false
    @AppStorage("app.menuBarSwap") var menuBarShowSwap: Bool = true
    @AppStorage("app.feedbackURL") var feedbackURL: String = "https://github.com/issues"

    var layoutMode: OverlayLayout {
        get { OverlayLayout(rawValue: layoutModeRaw) ?? .standard }
        set {
            layoutModeRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    var position: OverlayPosition {
        get { OverlayPosition(rawValue: positionRaw) ?? .topRight }
        set {
            positionRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    var accentTheme: OverlayTheme {
        get { OverlayTheme(rawValue: themeRaw) ?? .nvidiaGreen }
        set {
            themeRaw = newValue.rawValue
            objectWillChange.send()
        }
    }
}
