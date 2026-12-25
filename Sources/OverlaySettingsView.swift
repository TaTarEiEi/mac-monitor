import SwiftUI
import ServiceManagement

struct OverlaySettingsView: View {
    @ObservedObject var settings: OverlaySettings
    @State private var launchAtLogin: Bool = (SMAppService.mainApp.status == .enabled)
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // General App & Menu Bar Settings
            VStack(alignment: .leading, spacing: 10) {
                Label("ตั้งค่าแอปทั่วไป & Menu Bar", systemImage: "menubar.rectangle")
                    .font(.headline)

                Toggle(isOn: $settings.hideDockIcon) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ซ่อนไอคอนบน Dock (Menu Bar Only)")
                            .font(.subheadline.weight(.medium))
                        Text("ทำงานเป็น Utility เฉพาะบน Menu Bar ด้านบน ไม่เกะกะ Dock")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Divider()

                Toggle(isOn: Binding(
                    get: { launchAtLogin },
                    set: { newValue in
                        do {
                            if newValue {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                            launchAtLogin = (SMAppService.mainApp.status == .enabled)
                            loginError = nil
                        } catch {
                            loginError = "ตั้งค่าเปิดอัตโนมัติไม่สำเร็จ (ต้องเปิดจาก .app ใน Applications): \(error.localizedDescription)"
                        }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("เปิดอัตโนมัติเมื่อเปิดเครื่อง (Launch at Login)")
                            .font(.subheadline.weight(.medium))
                        if let loginError {
                            Text(loginError)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        } else {
                            Text("เริ่มทำงานบน Menu Bar ทันทีหลังล็อกอินเข้า macOS")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .toggleStyle(.switch)

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("ข้อมูลที่แสดงบน Menu Bar ด้านบน:")
                        .font(.subheadline.weight(.medium))
                    HStack(spacing: 16) {
                        Toggle("CPU %", isOn: $settings.menuBarShowCPU)
                        Toggle("อุณหภูมิ °C", isOn: $settings.menuBarShowTemp)
                        Toggle("RAM %", isOn: $settings.menuBarShowRAM)
                        Toggle("Swap GB", isOn: $settings.menuBarShowSwap)
                    }
                    .toggleStyle(.checkbox)
                }
            }
            .padding(14)
            .background(cardBackground)

            // Master Controls
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("ตั้งค่า Overlay HUD (สไตล์ NVIDIA)", systemImage: "rectangle.inset.topright.filled")
                        .font(.headline)
                    Spacer()
                    Text("คีย์ลัด: ⌥R เปิด/ปิด  |  ⌥⇧R ทะลุเมาส์")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }

                Toggle(isOn: $settings.isOverlayEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("แสดง Overlay ลอยอยู่บนหน้าจอตลอดเวลา")
                            .font(.subheadline.weight(.medium))
                        Text("แสดงทับทุกหน้าต่าง รวมถึงโหมดเต็มจอ (Full Screen) โดยไม่แย่งโฟกัสเมาส์")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Divider()

                Toggle(isOn: $settings.isClickThrough) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("โหมดทะลุเมาส์ (Click-Through)")
                            .font(.subheadline.weight(.medium))
                        Text("เมื่อเปิด คลิกเมาส์จะทะลุผ่าน HUD ไปยังแอปหรือเกมด้านล่างทันที (ปิดโหมดนี้หากต้องการลากย้ายตำแหน่ง)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Divider()

                Toggle(isOn: $settings.autoHideDuringMeeting) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ซ่อน Overlay อัตโนมัติตอนประชุม / อัดหน้าจอ (Context-Aware)")
                            .font(.subheadline.weight(.medium))
                        Text("ซ่อน HUD ชั่วคราวเมื่อตรวจพบ Zoom, Microsoft Teams, OBS หรือเครื่องมือแคป/อัดหน้าจอทำงานอยู่")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Divider()

                Toggle(isOn: $settings.enableHighLoadAlert) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("เปลี่ยนสีขอบ HUD เตือนเมื่อเครื่องตึงตัว (Bottleneck Alert)")
                            .font(.subheadline.weight(.medium))
                        Text("ขอบ HUD จะเปลี่ยนเป็นสีส้ม/แดงเมื่อ Swap สูง, CPU หนัก หรือเครื่องร้อน")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }
            .padding(14)
            .background(cardBackground)

            // Appearance & Layout
            VStack(alignment: .leading, spacing: 12) {
                Text("รูปแบบและตำแหน่ง (Layout & Position)")
                    .font(.headline)

                HStack {
                    Text("สไตล์ HUD:")
                        .frame(width: 110, alignment: .leading)
                    Picker("", selection: Binding(
                        get: { settings.layoutMode },
                        set: { settings.layoutMode = $0 }
                    )) {
                        ForEach(OverlayLayout.allCases) { mode in
                            Text(mode.thaiLabel).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                HStack {
                    Text("ตำแหน่งมุมจอ:")
                        .frame(width: 110, alignment: .leading)
                    Picker("", selection: Binding(
                        get: { settings.position },
                        set: { settings.position = $0 }
                    )) {
                        ForEach(OverlayPosition.allCases) { pos in
                            Text(pos.label).tag(pos)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                HStack {
                    Text("ธีมสีตัวอักษร:")
                        .frame(width: 110, alignment: .leading)
                    HStack(spacing: 10) {
                        ForEach(OverlayTheme.allCases) { theme in
                            Button(action: { settings.accentTheme = theme }) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(theme.color)
                                        .frame(width: 10, height: 10)
                                    Text(theme.label)
                                        .font(.caption.weight(.medium))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    settings.accentTheme == theme
                                    ? theme.color.opacity(0.22)
                                    : Color.secondary.opacity(0.1),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .stroke(settings.accentTheme == theme ? theme.color : .clear, lineWidth: 1.5)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack {
                    Text("ความทึบพื้นหลัง:")
                        .frame(width: 110, alignment: .leading)
                    Slider(value: $settings.opacity, in: 0.35...0.95)
                    Text("\(Int(settings.opacity * 100))%")
                        .font(.caption.monospacedDigit())
                        .frame(width: 42, alignment: .trailing)
                }

                HStack {
                    Text("ขนาด HUD:")
                        .frame(width: 110, alignment: .leading)
                    Slider(value: $settings.scale, in: 0.85...1.35)
                    Text("\(Int(settings.scale * 100))%")
                        .font(.caption.monospacedDigit())
                        .frame(width: 42, alignment: .trailing)
                }
            }
            .padding(14)
            .background(cardBackground)

            // Visible Metrics
            VStack(alignment: .leading, spacing: 10) {
                Text("ข้อมูลที่แสดงบน Overlay")
                    .font(.headline)

                let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
                LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
                    Toggle("CPU %", isOn: $settings.showCPU)
                    Toggle("กราฟ CPU ย่อ", isOn: $settings.showCPUGraph)
                    Toggle("แยก P/E-Core (Detailed)", isOn: $settings.showPerCore)
                    Toggle("RAM % / GB", isOn: $settings.showRAM)
                    Toggle("Swap + Pressure", isOn: $settings.showSwap)
                    Toggle("ความเร็วเน็ต (↓↑)", isOn: $settings.showNetwork)
                    Toggle("พื้นที่ว่าง Disk", isOn: $settings.showDisk)
                    Toggle("แบตเตอรี่ %", isOn: $settings.showBattery)
                    Toggle("ความร้อน (Thermal)", isOn: $settings.showThermal)
                    Toggle("Top CPU & RAM", isOn: $settings.showTopProcess)
                    Toggle("ป้ายเตือนคอขวด", isOn: $settings.showBottleneckBanner)
                }
                .toggleStyle(.checkbox)
            }
            .padding(14)
            .background(cardBackground)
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
}
