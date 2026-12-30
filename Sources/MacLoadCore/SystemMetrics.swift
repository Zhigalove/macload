import Foundation

public enum LoadLevel: Equatable {
    case normal
    case elevated
    case critical

    public var label: String {
        switch self {
        case .normal: return L10n.statusNormal
        case .elevated: return L10n.statusElevated
        case .critical: return L10n.statusCritical
        }
    }
}

/// Shared thresholds used identically by the menu bar icon, header pill, and dashboard gauges.
public enum LoadThresholds {
    public static let elevatedLoadPercent: Double = 65
    public static let stayElevatedLoadPercent: Double = 58
    public static let criticalLoadPercent: Double = 85
    public static let stayCriticalLoadPercent: Double = 78

    public static let elevatedTemp: Double = 82
    public static let stayElevatedTemp: Double = 78
    public static let criticalTemp: Double = 93
    public static let stayCriticalTemp: Double = 90

    public static let elevatedRAMRatio: Double = 0.90
    public static let stayElevatedRAMRatio: Double = 0.87
    public static let criticalRAMRatio: Double = 0.96
    public static let stayCriticalRAMRatio: Double = 0.94

    public static let elevatedSwapRatio: Double = 0.65
    public static let criticalSwapRatio: Double = 0.85

    public static let elevatedDiskRatio: Double = 0.80
    public static let criticalDiskRatio: Double = 0.90

    public static func level(loadPercent: Double, temperature: Double?) -> LoadLevel {
        let temp = temperature ?? 0
        if loadPercent >= criticalLoadPercent || temp >= criticalTemp {
            return .critical
        }
        if loadPercent >= elevatedLoadPercent || temp >= elevatedTemp {
            return .elevated
        }
        return .normal
    }

    public static func temperatureLevel(_ temperature: Double?) -> LoadLevel {
        guard let temp = temperature else { return .normal }
        if temp >= criticalTemp { return .critical }
        if temp >= elevatedTemp { return .elevated }
        return .normal
    }

    public static func ratioLevel(_ ratio: Double, elevated: Double, critical: Double) -> LoadLevel {
        if ratio >= critical { return .critical }
        if ratio >= elevated { return .elevated }
        return .normal
    }
}

public struct MemoryMetrics: Equatable {
    public var usedBytes: UInt64
    public var totalBytes: UInt64

    public init(usedBytes: UInt64 = 0, totalBytes: UInt64 = 0) {
        self.usedBytes = usedBytes
        self.totalBytes = totalBytes
    }

    public var ratio: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }

    public var percent: Int {
        Int((ratio * 100).rounded())
    }
}

public struct SwapMetrics: Equatable {
    public var usedBytes: UInt64
    public var totalBytes: UInt64

    public init(usedBytes: UInt64 = 0, totalBytes: UInt64 = 0) {
        self.usedBytes = usedBytes
        self.totalBytes = totalBytes
    }

    public var ratio: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }

    public var percent: Int {
        Int((ratio * 100).rounded())
    }
}

public struct DiskMetrics: Equatable {
    public var name: String
    public var usedBytes: UInt64
    public var availableBytes: UInt64
    public var totalBytes: UInt64

    public init(
        name: String = "Macintosh HD",
        usedBytes: UInt64 = 0,
        availableBytes: UInt64 = 0,
        totalBytes: UInt64 = 0
    ) {
        self.name = name
        self.usedBytes = usedBytes
        self.availableBytes = availableBytes
        self.totalBytes = totalBytes
    }

    public var ratio: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }

    public var percent: Int {
        Int((ratio * 100).rounded())
    }
}

public struct SystemSnapshot: Equatable {
    public var cpuLoad: Double
    public var cpuTemp: Double?
    public var gpuLoad: Double
    public var gpuTemp: Double?
    public var memory: MemoryMetrics
    public var swap: SwapMetrics
    public var disk: DiskMetrics

    public init(
        cpuLoad: Double = 0,
        cpuTemp: Double? = nil,
        gpuLoad: Double = 0,
        gpuTemp: Double? = nil,
        memory: MemoryMetrics = .init(),
        swap: SwapMetrics = .init(),
        disk: DiskMetrics = .init()
    ) {
        self.cpuLoad = cpuLoad
        self.cpuTemp = cpuTemp
        self.gpuLoad = gpuLoad
        self.gpuTemp = gpuTemp
        self.memory = memory
        self.swap = swap
        self.disk = disk
    }

    /// Normalized 0...1 load used to drive the speedometer needle.
    /// GPU utilization on Apple Silicon runs moderately high even under light compositing,
    /// so we weight it slightly below CPU to avoid noisy idle spikes.
    public var headlineLoad: Double {
        let compute = max(cpuLoad, gpuLoad * 0.85) / 100.0
        return min(max(compute, 0), 1)
    }

    public var loadLevel: LoadLevel {
        computeLoadLevel(effectiveLoadPercent: headlineLoad * 100.0, previous: .normal)
    }

    public var diskLevel: LoadLevel {
        LoadThresholds.ratioLevel(
            disk.ratio,
            elevated: LoadThresholds.elevatedDiskRatio,
            critical: LoadThresholds.criticalDiskRatio
        )
    }

    /// Four compact metrics for the text menu bar mode: CPU, GPU, RAM and disk fill.
    public var menuBarMetrics: [MenuBarMetric] {
        [
            MenuBarMetric(
                label: "CPU",
                percent: Int(min(max(cpuLoad, 0), 100).rounded()),
                level: LoadThresholds.level(loadPercent: cpuLoad, temperature: cpuTemp)
            ),
            MenuBarMetric(
                label: "GPU",
                percent: Int(min(max(gpuLoad, 0), 100).rounded()),
                level: LoadThresholds.level(loadPercent: gpuLoad, temperature: gpuTemp)
            ),
            MenuBarMetric(
                label: "RAM",
                percent: memory.percent,
                level: LoadThresholds.ratioLevel(
                    memory.ratio,
                    elevated: LoadThresholds.elevatedRAMRatio,
                    critical: LoadThresholds.criticalRAMRatio
                )
            ),
            MenuBarMetric(
                label: "DISK",
                percent: disk.percent,
                level: diskLevel
            )
        ]
    }

    /// Computes load level with hysteresis so the menu bar icon does not flicker near boundaries.
    public func computeLoadLevel(effectiveLoadPercent: Double, previous: LoadLevel) -> LoadLevel {
        let maxTemp = max(cpuTemp ?? 0, gpuTemp ?? 0)
        let ram = memory.ratio

        let enterCritical = effectiveLoadPercent >= LoadThresholds.criticalLoadPercent
            || maxTemp >= LoadThresholds.criticalTemp
            || ram >= LoadThresholds.criticalRAMRatio
        let stayCritical = effectiveLoadPercent >= LoadThresholds.stayCriticalLoadPercent
            || maxTemp >= LoadThresholds.stayCriticalTemp
            || ram >= LoadThresholds.stayCriticalRAMRatio
        if enterCritical || (previous == .critical && stayCritical) {
            return .critical
        }

        let enterElevated = effectiveLoadPercent >= LoadThresholds.elevatedLoadPercent
            || maxTemp >= LoadThresholds.elevatedTemp
            || ram >= LoadThresholds.elevatedRAMRatio
        let stayElevated = effectiveLoadPercent >= LoadThresholds.stayElevatedLoadPercent
            || maxTemp >= LoadThresholds.stayElevatedTemp
            || ram >= LoadThresholds.stayElevatedRAMRatio
        if enterElevated || (previous != .normal && stayElevated) {
            return .elevated
        }

        return .normal
    }
}

public struct MenuBarMetric: Equatable {
    public var label: String
    public var percent: Int
    public var level: LoadLevel

    public init(label: String, percent: Int, level: LoadLevel) {
        self.label = label
        self.percent = percent
        self.level = level
    }
}

public enum ByteFormatter {
    public static func gigabytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        let unit = L10n.gigabytesUnit
        if gb >= 100 {
            return String(format: "%.0f %@", gb, unit)
        } else if gb >= 10 {
            return String(format: "%.1f %@", gb, unit)
        } else {
            return String(format: "%.2f %@", gb, unit)
        }
    }

    public static func decimalGigabytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_000_000_000.0
        let unit = L10n.gigabytesUnit
        if gb >= 100 {
            return String(format: "%.0f %@", gb, unit)
        } else {
            return String(format: "%.1f %@", gb, unit)
        }
    }
}
