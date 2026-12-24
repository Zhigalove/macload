import Testing
@testable import MacLoadCore

@Suite("MacLoadCore")
struct MacLoadCoreTests {
    @Test func localeDetection() {
        #expect(L10n.isRussianLocale("ru"))
        #expect(L10n.isRussianLocale("ru-RU"))
        #expect(L10n.isRussianLocale("RU_kz"))
        #expect(!L10n.isRussianLocale("en-US"))
        #expect(!L10n.isRussianLocale("de-DE"))
        #expect(!L10n.isRussianLocale(nil))
    }

    @Test func loadLevelHysteresis() {
        let base = SystemSnapshot(
            cpuLoad: 0,
            cpuTemp: 55,
            gpuLoad: 0,
            gpuTemp: 50,
            memory: MemoryMetrics(usedBytes: 8, totalBytes: 16)
        )

        #expect(base.computeLoadLevel(effectiveLoadPercent: 64, previous: .normal) == .normal)
        #expect(base.computeLoadLevel(effectiveLoadPercent: 65, previous: .normal) == .elevated)
        #expect(base.computeLoadLevel(effectiveLoadPercent: 60, previous: .elevated) == .elevated)
        #expect(base.computeLoadLevel(effectiveLoadPercent: 57, previous: .elevated) == .normal)

        #expect(base.computeLoadLevel(effectiveLoadPercent: 85, previous: .elevated) == .critical)
        #expect(base.computeLoadLevel(effectiveLoadPercent: 80, previous: .critical) == .critical)
        #expect(base.computeLoadLevel(effectiveLoadPercent: 77, previous: .critical) == .elevated)
    }

    @Test func temperatureAndRAMThresholds() {
        var snap = SystemSnapshot(cpuTemp: 82, memory: MemoryMetrics(usedBytes: 8, totalBytes: 16))
        #expect(snap.loadLevel == .elevated)

        snap.cpuTemp = 93
        #expect(snap.loadLevel == .critical)

        snap.cpuTemp = 50
        snap.memory = MemoryMetrics(usedBytes: 91, totalBytes: 100)
        #expect(snap.loadLevel == .elevated)

        snap.memory = MemoryMetrics(usedBytes: 97, totalBytes: 100)
        #expect(snap.loadLevel == .critical)
    }

    @Test func headlineLoadGPUWeighting() {
        let snap = SystemSnapshot(cpuLoad: 20, gpuLoad: 50)
        #expect(abs(snap.headlineLoad - 0.425) < 0.0001)
    }

    @Test func ratioClamping() {
        #expect(MemoryMetrics(usedBytes: 10, totalBytes: 0).ratio == 0)
        #expect(MemoryMetrics(usedBytes: 20, totalBytes: 10).ratio == 1)
        #expect(SwapMetrics(usedBytes: 0, totalBytes: 0).percent == 0)
        #expect(DiskMetrics(usedBytes: 50, availableBytes: 50, totalBytes: 100).percent == 50)
    }

    @Test func byteFormatterOutputs() {
        let unit = L10n.gigabytesUnit
        #expect(ByteFormatter.gigabytes(16 * 1_073_741_824) == "16.0 \(unit)")
        #expect(ByteFormatter.gigabytes(2 * 1_073_741_824) == "2.00 \(unit)")
        #expect(ByteFormatter.decimalGigabytes(256 * 1_000_000_000) == "256 \(unit)")
    }
}
