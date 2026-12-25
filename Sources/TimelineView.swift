import SwiftUI

struct TimelineView: View {
    @ObservedObject var store: MonitorStore
    @State private var selectedIndex: Double = 0

    private var samples: [TimelineSample] { store.timeline }

    private var activeSample: TimelineSample? {
        guard !samples.isEmpty else { return nil }
        let idx = min(samples.count - 1, max(0, Int(selectedIndex.rounded())))
        return samples[idx]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerCard
            scrubberCard
            spikesCard
        }
        .onAppear {
            selectedIndex = Double(max(0, samples.count - 1))
        }
        .onChange(of: samples.count) { _, newCount in
            // Auto-follow latest if user was near the end
            if selectedIndex >= Double(max(0, newCount - 3)) {
                selectedIndex = Double(max(0, newCount - 1))
            }
        }
    }

    private var headerCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Label("ย้อนเวลาดูตัวการ (Time-Travel Timeline)", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
                Text("บันทึกประวัติการทำงานอัตโนมัติ (สูงสุด 900 ตัวอย่างล่าสุด) เพื่อดูว่าตอนเครื่องกระตุก แอปไหนกำลังพุ่ง")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("เก็บแล้ว \(samples.count) จุด")
                .font(.caption.bold().monospacedDigit())
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.blue.opacity(0.14), in: Capsule())
        }
        .padding(14)
        .background(cardBackground)
    }

    private var scrubberCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if samples.count >= 2 {
                // Visual mini bar chart across timeline
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let count = samples.count
                    let selIdx = min(count - 1, max(0, Int(selectedIndex.rounded())))

                    ZStack(alignment: .leading) {
                        Path { p in
                            for (i, item) in samples.enumerated() {
                                let x = w * CGFloat(i) / CGFloat(max(1, count - 1))
                                let y = h * (1.0 - CGFloat(min(100.0, item.totalCPU) / 100.0))
                                if i == 0 {
                                    p.move(to: CGPoint(x: x, y: h))
                                    p.addLine(to: CGPoint(x: x, y: y))
                                } else {
                                    p.addLine(to: CGPoint(x: x, y: y))
                                }
                            }
                            p.addLine(to: CGPoint(x: w, y: h))
                            p.closeSubpath()
                        }
                        .fill(Color.blue.opacity(0.22))

                        // Selected cursor line
                        let cursorX = w * CGFloat(selIdx) / CGFloat(max(1, count - 1))
                        Rectangle()
                            .fill(Color.orange)
                            .frame(width: 2, height: h)
                            .offset(x: cursorX)
                    }
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
                .frame(height: 90)

                Slider(
                    value: $selectedIndex,
                    in: 0...Double(max(1, samples.count - 1)),
                    step: 1
                )
            } else {
                Text("กำลังเริ่มเก็บข้อมูล Timeline... (รออย่างน้อย 2 วินาที)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let s = activeSample {
                Divider()
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("เวลาที่เลือก")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(formatTime(s.timestamp))
                            .font(.subheadline.bold().monospacedDigit())
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("CPU / Sys")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.1f%% (Sys %.0f%%)", s.totalCPU, s.systemCPU))
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(s.totalCPU >= 75 ? .red : .primary)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("RAM / Swap")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.0f%% · Swap %.1f GB", s.ramPercent, s.swapGB))
                            .font(.subheadline.bold().monospacedDigit())
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 3) {
                        Text("ตัวการ ณ เวลานั้น")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("CPU: \(s.topCPUName) (\(String(format: "%.1f%%", s.topCPUPct)))  •  RAM: \(s.topRAMName) (\(String(format: "%.0f MB", s.topRAMMB)))")
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(.blue)
                    }
                }
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private var spikesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("จุดพีค / เหตุการณ์ผิดปกติล่าสุด (Spike Log)", systemImage: "bolt.horizontal.circle.fill")
                    .font(.headline)
                Spacer()
                Text("คลิกที่รายการเพื่อกระโดดไปดูเวลานั้น")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            let spikes = Array(store.recentSpikes.prefix(10))
            if spikes.isEmpty {
                Text("ยังไม่พบช่วงที่ CPU พุ่งสูงหรือ Memory วิกฤตในรอบการเปิดแอปนี้")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 6) {
                    ForEach(spikes) { spike in
                        Button(action: {
                            if let idx = samples.firstIndex(where: { $0.id == spike.id }) {
                                selectedIndex = Double(idx)
                            }
                        }) {
                            HStack {
                                Text(formatTime(spike.timestamp))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 70, alignment: .leading)

                                Text(spike.spikeReason ?? "Spike")
                                    .font(.caption.bold())
                                    .foregroundStyle(.orange)

                                Spacer()

                                Text("CPU: \(spike.topCPUName) (\(String(format: "%.0f%%", spike.topCPUPct)))  |  RAM: \(spike.topRAMName)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.primary)
                            }
                            .padding(.vertical, 5)
                            .padding(.horizontal, 8)
                            .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private func formatTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: date)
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
