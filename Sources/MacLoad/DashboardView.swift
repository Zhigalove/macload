import SwiftUI
import ServiceManagement
import MacLoadCore

enum MenuBarMode: String {
    case speedometer
    case text

    static let storageKey = "menuBarMode"
}

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published var snapshot: SystemSnapshot = .init()
    @Published var cpuHistory: [Double] = []
    @Published var gpuHistory: [Double] = []
    @Published var launchAtLogin: Bool = false
    @Published var launchAtLoginError: String?
    @Published private(set) var menuBarMode: MenuBarMode

    private let maxSamples = 40
    private let historyInterval: TimeInterval = 3.0
    private var lastHistoryUptime: TimeInterval = -.infinity
    private var bgCPUHistory: [Double] = []
    private var bgGPUHistory: [Double] = []

    var onToggleLaunchAtLogin: ((Bool) -> (enabled: Bool, errorMessage: String?))?
    var onMenuBarModeChange: ((MenuBarMode) -> Void)?
    var onQuit: (() -> Void)?

    init() {
        let saved = UserDefaults.standard.string(forKey: MenuBarMode.storageKey) ?? ""
        menuBarMode = MenuBarMode(rawValue: saved) ?? .speedometer
    }

    func setMenuBarMode(_ mode: MenuBarMode) {
        guard mode != menuBarMode else { return }
        menuBarMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: MenuBarMode.storageKey)
        onMenuBarModeChange?(mode)
    }

    /// Records a sample at a fixed ~3s cadence so the sparkline time window
    /// stays consistent (~2 min) whether the popover is open or closed.
    func recordHistorySample(_ newSnapshot: SystemSnapshot, force: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        guard force || now - lastHistoryUptime >= historyInterval - 0.15 else { return }
        lastHistoryUptime = now

        bgCPUHistory.append(newSnapshot.cpuLoad / 100.0)
        bgGPUHistory.append(newSnapshot.gpuLoad / 100.0)
        if bgCPUHistory.count > maxSamples {
            bgCPUHistory.removeFirst(bgCPUHistory.count - maxSamples)
        }
        if bgGPUHistory.count > maxSamples {
            bgGPUHistory.removeFirst(bgGPUHistory.count - maxSamples)
        }
    }

    func apply(_ newSnapshot: SystemSnapshot, forceHistory: Bool = false) {
        recordHistorySample(newSnapshot, force: forceHistory)
        snapshot = newSnapshot
        cpuHistory = bgCPUHistory
        gpuHistory = bgGPUHistory
    }

    func refreshLaunchAtLoginState() {
        launchAtLoginError = nil
        if #available(macOS 13.0, *) {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        if let onToggleLaunchAtLogin {
            let result = onToggleLaunchAtLogin(enabled)
            launchAtLogin = result.enabled
            launchAtLoginError = result.errorMessage
        }
    }
}

struct DashboardView: View {
    @ObservedObject var viewModel: DashboardViewModel

    private var snap: SystemSnapshot { viewModel.snapshot }

    var body: some View {
        VStack(spacing: 12) {
            header

            HStack(spacing: 10) {
                ComputeCard(
                    title: "CPU",
                    loadPercent: snap.cpuLoad,
                    temperature: snap.cpuTemp,
                    history: viewModel.cpuHistory
                )
                ComputeCard(
                    title: "GPU",
                    loadPercent: snap.gpuLoad,
                    temperature: snap.gpuTemp,
                    history: viewModel.gpuHistory
                )
            }

            memoryCard

            diskCard

            footer
        }
        .padding(14)
        .frame(width: 320)
        .background(Color.clear)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            MiniSpeedometerGlyph(load: snap.headlineLoad, color: accentColor(for: snap.loadLevel))
                .frame(width: 18, height: 16)

            Text("MacLoad")
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .foregroundColor(.primary)

            Spacer()

            HStack(spacing: 5) {
                Circle()
                    .fill(accentColor(for: snap.loadLevel))
                    .frame(width: 6, height: 6)
                Text(snap.loadLevel.label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(0.06))
            )
        }
    }

    // MARK: - Memory & Swap Card

    private var memoryCard: some View {
        VStack(spacing: 10) {
            MetricBarRow(
                title: L10n.ram,
                detail: "\(ByteFormatter.gigabytes(snap.memory.usedBytes)) / \(ByteFormatter.gigabytes(snap.memory.totalBytes))",
                percent: snap.memory.percent,
                ratio: snap.memory.ratio,
                tint: ramColor(ratio: snap.memory.ratio)
            )

            Divider()
                .opacity(0.35)

            MetricBarRow(
                title: "Swap",
                detail: snap.swap.totalBytes > 0
                    ? "\(ByteFormatter.gigabytes(snap.swap.usedBytes)) / \(ByteFormatter.gigabytes(snap.swap.totalBytes))"
                    : L10n.swapUnused,
                percent: snap.swap.totalBytes > 0 ? snap.swap.percent : nil,
                ratio: snap.swap.ratio,
                tint: swapColor(ratio: snap.swap.ratio)
            )
        }
        .padding(12)
        .background(cardBackground)
    }

    // MARK: - Disk Card

    private var diskCard: some View {
        VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(snap.disk.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer()
                Text(L10n.diskFree(ByteFormatter.decimalGigabytes(snap.disk.availableBytes)))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.secondary)
            }

            SlimProgressBar(ratio: snap.disk.ratio, tint: diskColor(ratio: snap.disk.ratio))

            HStack {
                Text(L10n.diskUsedOfTotal(
                    ByteFormatter.decimalGigabytes(snap.disk.usedBytes),
                    ByteFormatter.decimalGigabytes(snap.disk.totalBytes)
                ))
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundColor(.secondary)
                Spacer()
                Text("\(snap.disk.percent)%")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                    .monospacedDigit()
            }
        }
        .padding(12)
        .background(cardBackground)
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Toggle(isOn: Binding(
                    get: { viewModel.launchAtLogin },
                    set: { viewModel.setLaunchAtLogin($0) }
                )) {
                    Text(L10n.launchAtLogin)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                        .fixedSize()
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .fixedSize()

                Toggle(isOn: Binding(
                    get: { viewModel.menuBarMode == .text },
                    set: { viewModel.setMenuBarMode($0 ? .text : .speedometer) }
                )) {
                    Text(L10n.menuBarModeText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                        .fixedSize()
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .fixedSize()

                Spacer(minLength: 4)

                Button {
                    viewModel.onQuit?()
                } label: {
                    Text(L10n.quit)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
            }

            if let errorMessage = viewModel.launchAtLoginError {
                Text(errorMessage)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(Color(red: 1.0, green: 0.45, blue: 0.23))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 2)
    }

    // MARK: - Helpers

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.primary.opacity(0.055))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
    }

    private func accentColor(for level: LoadLevel) -> Color {
        switch level {
        case .normal: return Color.primary.opacity(0.85)
        case .elevated: return Color(red: 1.0, green: 0.82, blue: 0.04)
        case .critical: return Color(red: 1.0, green: 0.27, blue: 0.23)
        }
    }

    private func ramColor(ratio: Double) -> Color {
        switch LoadThresholds.ratioLevel(
            ratio,
            elevated: LoadThresholds.elevatedRAMRatio,
            critical: LoadThresholds.criticalRAMRatio
        ) {
        case .critical: return Color(red: 1.0, green: 0.27, blue: 0.23)
        case .elevated: return Color(red: 1.0, green: 0.82, blue: 0.04)
        case .normal: return Color.accentColor
        }
    }

    private func swapColor(ratio: Double) -> Color {
        switch LoadThresholds.ratioLevel(
            ratio,
            elevated: LoadThresholds.elevatedSwapRatio,
            critical: LoadThresholds.criticalSwapRatio
        ) {
        case .critical: return Color(red: 1.0, green: 0.27, blue: 0.23)
        case .elevated: return Color(red: 1.0, green: 0.82, blue: 0.04)
        case .normal: return Color.secondary.opacity(0.75)
        }
    }

    private func diskColor(ratio: Double) -> Color {
        switch LoadThresholds.ratioLevel(
            ratio,
            elevated: LoadThresholds.elevatedDiskRatio,
            critical: LoadThresholds.criticalDiskRatio
        ) {
        case .critical: return Color(red: 1.0, green: 0.27, blue: 0.23)
        case .elevated: return Color(red: 1.0, green: 0.82, blue: 0.04)
        case .normal: return Color.accentColor.opacity(0.85)
        }
    }
}

// MARK: - Compute Card (CPU / GPU)

private struct ComputeCard: View {
    let title: String
    let loadPercent: Double
    let temperature: Double?
    let history: [Double]

    private var ratio: Double { min(max(loadPercent / 100.0, 0), 1) }

    private var loadTint: Color {
        switch LoadThresholds.level(loadPercent: loadPercent, temperature: temperature) {
        case .critical: return Color(red: 1.0, green: 0.27, blue: 0.23)
        case .elevated: return Color(red: 1.0, green: 0.82, blue: 0.04)
        case .normal: return Color.primary.opacity(0.85)
        }
    }

    private var tempTint: Color {
        switch LoadThresholds.temperatureLevel(temperature) {
        case .critical: return Color(red: 1.0, green: 0.27, blue: 0.23)
        case .elevated: return Color(red: 1.0, green: 0.82, blue: 0.04)
        case .normal: return .secondary
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer()
                Text(temperature.map { String(format: "%.0f°C", $0) } ?? "—")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(tempTint)
                    .monospacedDigit()
            }

            ZStack {
                Circle()
                    .trim(from: 0.0, to: 0.72)
                    .stroke(Color.primary.opacity(0.10), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(140.4))

                Circle()
                    .trim(from: 0.0, to: 0.72 * ratio)
                    .stroke(loadTint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(140.4))
                    .animation(.easeOut(duration: 0.35), value: ratio)

                Text(String(format: "%.0f%%", loadPercent))
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                    .monospacedDigit()
                    .offset(y: -1)
            }
            .frame(width: 72, height: 66)

            Sparkline(values: history, tint: loadTint)
                .frame(height: 36)

            HStack(spacing: 4) {
                Text(statLabel("avg", value: averagePercent))
                Spacer()
                Text(statLabel("max", value: peakPercent))
            }
            .font(.system(size: 9.5, weight: .medium, design: .rounded))
            .foregroundColor(.secondary.opacity(0.85))
            .monospacedDigit()
        }
        .padding(11)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.055))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
        )
    }

    private var averagePercent: Int? {
        guard !history.isEmpty else { return nil }
        let avg = history.reduce(0, +) / Double(history.count)
        return Int((avg * 100).rounded())
    }

    private var peakPercent: Int? {
        guard let maxVal = history.max() else { return nil }
        return Int((maxVal * 100).rounded())
    }

    private func statLabel(_ prefix: String, value: Int?) -> String {
        guard let value else { return "\(prefix) —" }
        return "\(prefix) \(value)%"
    }
}

// MARK: - Subcomponents

private struct MetricBarRow: View {
    let title: String
    let detail: String
    let percent: Int?
    let ratio: Double
    let tint: Color

    var body: some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary)
                Spacer()
                Text(detail)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                if let percent {
                    Text("\(percent)%")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                        .monospacedDigit()
                        .frame(width: 32, alignment: .trailing)
                }
            }
            SlimProgressBar(ratio: ratio, tint: tint)
        }
    }
}

private struct SlimProgressBar: View {
    let ratio: Double
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let width = max(0, geo.size.width * min(max(ratio, 0), 1))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.10))
                Capsule()
                    .fill(tint)
                    .frame(width: max(width, ratio > 0.01 ? 5 : 0))
                    .animation(.easeOut(duration: 0.35), value: ratio)
            }
        }
        .frame(height: 5)
    }
}

private struct Sparkline: View {
    let values: [Double]
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let topPad: CGFloat = 3
            let bottomPad: CGFloat = 2
            let plotH = max(h - topPad - bottomPad, 1)
            let points: [Double] = values.count >= 2 ? values : (values.isEmpty ? [0, 0] : [values[0], values[0]])
            let maxObserved = points.max() ?? 0
            // Fixed 0...100% scale keeps visual height honest, with a subtle 50% guide line.
            let scaleMax: Double = max(maxObserved, 0.25) > 0.5 ? 1.0 : 0.6

            let coords: [CGPoint] = points.enumerated().map { i, raw in
                let x = w * CGFloat(i) / CGFloat(max(points.count - 1, 1))
                let norm = min(max(raw / scaleMax, 0), 1)
                let y = topPad + plotH * (1 - CGFloat(norm))
                return CGPoint(x: x, y: y)
            }

            ZStack(alignment: .topLeading) {
                // Subtle baseline and midpoint guide
                Path { grid in
                    let midY = topPad + plotH * (1 - CGFloat(0.5 / scaleMax))
                    if midY >= topPad && midY <= topPad + plotH {
                        grid.move(to: CGPoint(x: 0, y: midY))
                        grid.addLine(to: CGPoint(x: w, y: midY))
                    }
                }
                .stroke(Color.primary.opacity(0.10), style: StrokeStyle(lineWidth: 0.75, dash: [2, 2]))

                Path { base in
                    let y = topPad + plotH
                    base.move(to: CGPoint(x: 0, y: y))
                    base.addLine(to: CGPoint(x: w, y: y))
                }
                .stroke(Color.primary.opacity(0.10), lineWidth: 0.75)

                // Soft gradient area fill
                Path { fill in
                    guard let first = coords.first, let last = coords.last else { return }
                    fill.move(to: CGPoint(x: first.x, y: topPad + plotH))
                    for pt in coords {
                        fill.addLine(to: pt)
                    }
                    fill.addLine(to: CGPoint(x: last.x, y: topPad + plotH))
                    fill.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        colors: [tint.opacity(0.24), tint.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                // Crisp trend line
                Path { line in
                    for (i, pt) in coords.enumerated() {
                        if i == 0 {
                            line.move(to: pt)
                        } else {
                            line.addLine(to: pt)
                        }
                    }
                }
                .stroke(tint.opacity(0.92), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))

                // Current value dot on the right edge
                if let last = coords.last, !values.isEmpty {
                    Circle()
                        .fill(tint)
                        .frame(width: 4.5, height: 4.5)
                        .position(last)
                }

                // Subtle scale hint inside top-left corner
                Text(scaleMax >= 0.99 ? "100%" : "60%")
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .foregroundColor(.secondary.opacity(0.55))
                    .monospacedDigit()
                    .padding(.leading, 1)
                    .padding(.top, -1)
            }
        }
    }
}

private struct MiniSpeedometerGlyph: View {
    let load: Double
    let color: Color

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height * 0.62)
            let radius = min(size.width, size.height) * 0.42
            let start = Angle.degrees(150)
            let end = Angle.degrees(390)

            var track = Path()
            track.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
            context.stroke(track, with: .color(color.opacity(0.28)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))

            let sweep = Angle.degrees(150 + 240 * min(max(load, 0), 1))
            var active = Path()
            active.addArc(center: center, radius: radius, startAngle: start, endAngle: sweep, clockwise: false)
            context.stroke(active, with: .color(color), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))

            let rad = sweep.radians
            var needle = Path()
            needle.move(to: center)
            needle.addLine(to: CGPoint(x: center.x + cos(rad) * radius * 0.72, y: center.y + sin(rad) * radius * 0.72))
            context.stroke(needle, with: .color(color), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
    }
}
