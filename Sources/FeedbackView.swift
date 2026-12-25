import SwiftUI
import AppKit

struct FeedbackView: View {
    @ObservedObject var store: MonitorStore
    @ObservedObject var settings: OverlaySettings
    @Environment(\.dismiss) private var dismiss

    @State private var feedbackText: String = ""
    @State private var feedbackType: String = "แนะนำฟีเจอร์ (Suggestion)"
    @State private var copiedNotice: Bool = false

    private let types = [
        "แนะนำฟีเจอร์ (Suggestion)",
        "แจ้งบั๊ก (Bug)",
        "แจ้ง Error / ค้าง",
        "ชม / ความคิดเห็นทั่วไป"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("ส่ง Feedback — MacMonitor (Beta v0.9)", systemImage: "bubble.left.and.exclamationmark.bubble.right.fill")
                    .font(.headline)
                Spacer()
                Text("BETA")
                    .font(.caption.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.2), in: Capsule())
                    .foregroundStyle(.orange)
            }

            Text("แอปนี้อยู่ระหว่างพัฒนาเพื่อแจกให้ใช้งานฟรี หากพบอาการค้าง ตัวเลขผิดปกติ หรืออยากได้ฟีเจอร์เพิ่ม สามารถส่งข้อมูลด้านล่างกลับมาได้ทันทีครับ")
                .font(.caption)
                .foregroundStyle(.secondary)

            Picker("ประเภท:", selection: $feedbackType) {
                ForEach(types, id: \.self) { t in
                    Text(t).tag(t)
                }
            }
            .pickerStyle(.segmented)

            TextEditor(text: $feedbackText)
                .font(.body)
                .frame(height: 110)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))

            GroupBox("ข้อมูลระบบที่แนบให้อัตโนมัติ (ช่วยวิเคราะห์ปัญหาได้เร็วขึ้น)") {
                Text(diagnosticSummary)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
            }

            HStack {
                Text("ลิงก์รับ Feedback:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("https://github.com/... หรือ mailto:you@email.com", text: $settings.feedbackURL)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
            }

            HStack {
                if copiedNotice {
                    Text("คัดลอกรายงานเรียบร้อยแล้ว!")
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                }
                Spacer()
                Button("ปิด") {
                    dismiss()
                }
                Button("คัดลอกรายงาน (Copy)") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(fullReport, forType: .string)
                    copiedNotice = true
                }
                .buttonStyle(.bordered)

                Button("ส่งผ่านลิงก์ / Email") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(fullReport, forType: .string)
                    if let url = URL(string: settings.feedbackURL.trimmingCharacters(in: .whitespacesAndNewlines)) {
                        NSWorkspace.shared.open(url)
                    }
                    copiedNotice = true
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 560)
    }

    private var diagnosticSummary: String {
        let s = store.snapshot
        let swapGB = Double(s.memory.swapUsedBytes) / 1_073_741_824.0
        let ramGB = Double(s.memory.totalBytes) / 1_073_741_824.0
        let tempStr = s.temperatures.cpuCelsius.map { String(format: "%.1f°C", $0) } ?? "N/A"
        return """
        App: MacMonitor Beta v0.9 | Device: \(s.cpuModel) (\(s.performanceCoreCount)P+\(s.efficiencyCoreCount)E) | OS: \(s.osVersion)
        CPU: \(String(format: "%.1f%%", s.totalCPU)) | Temp: \(tempStr) | RAM: \(String(format: "%.0f%%", s.memory.usedPercent)) / \(String(format: "%.0f GB", ramGB)) | Swap: \(String(format: "%.1f GB", swapGB))
        """
    }

    private var fullReport: String {
        """
        [MacMonitor Beta Feedback]
        Type: \(feedbackType)
        Message:
        \(feedbackText.isEmpty ? "(ไม่ได้ระบุข้อความ)" : feedbackText)

        --- System Diagnostics ---
        \(diagnosticSummary)
        """
    }
}
