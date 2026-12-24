import AppKit
import SwiftUI
import ServiceManagement
import MacLoadCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private let collector = MetricsCollector()
    private let viewModel = DashboardViewModel()

    private var timer: Timer?
    private var lastLevel: LoadLevel = .normal
    private var smoothedLoad: Double?
    private var lastQuantizedLoad: Int = -1
    private var lastIsDarkBar: Bool = true
    private var lastToolTip: String = ""
    private var isPopoverOpen = false

    private let backgroundInterval: TimeInterval = 3.0
    private let foregroundInterval: TimeInterval = 1.0

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupStatusItem()
        setupPopover()

        viewModel.refreshLaunchAtLoginState()
        viewModel.onToggleLaunchAtLogin = { [weak self] enabled in
            self?.setLaunchAtLogin(enabled) ?? (false, nil)
        }
        viewModel.onQuit = {
            NSApp.terminate(nil)
        }

        // Prime CPU tick delta so the first displayed sample is accurate.
        _ = collector.collect(diskMaxAge: 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.sample(diskMaxAge: 0, forceHistory: true)
        }

        scheduleTimer(interval: backgroundInterval)
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        guard let button = item.button else { return }
        lastIsDarkBar = isDarkAppearance(for: button)
        button.image = SpeedometerIcon.image(load: 0, level: .normal, isDarkBar: lastIsDarkBar)
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(togglePopover)
        button.toolTip = "MacLoad"
    }

    private func setupPopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: DashboardView(viewModel: viewModel))
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            viewModel.refreshLaunchAtLoginState()
            isPopoverOpen = true
            sample(diskMaxAge: 5.0, forceHistory: false)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            scheduleTimer(interval: foregroundInterval)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        isPopoverOpen = false
        scheduleTimer(interval: backgroundInterval)
        if NSApp.isActive {
            NSApp.deactivate()
        }
    }

    private func scheduleTimer(interval: TimeInterval) {
        timer?.invalidate()
        let newTimer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sample(
                    diskMaxAge: self.isPopoverOpen ? 5.0 : 30.0,
                    forceHistory: false
                )
            }
        }
        newTimer.tolerance = interval * 0.2
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func sample(diskMaxAge: TimeInterval, forceHistory: Bool) {
        let snapshot = collector.collect(diskMaxAge: diskMaxAge)

        updateStatusIcon(snapshot: snapshot)

        if isPopoverOpen || forceHistory {
            viewModel.apply(snapshot, forceHistory: forceHistory)
        } else {
            viewModel.recordHistorySample(snapshot)
        }
    }

    private func isDarkAppearance(for button: NSStatusBarButton) -> Bool {
        let match = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        return match != .aqua
    }

    private func updateStatusIcon(snapshot: SystemSnapshot) {
        guard let button = statusItem?.button else { return }

        let rawLoad = snapshot.headlineLoad
        let alpha = 0.35 // smooth short spikes over ~3 ticks
        let currentSmoothed: Double
        if let prev = smoothedLoad {
            currentSmoothed = prev * (1.0 - alpha) + rawLoad * alpha
        } else {
            currentSmoothed = rawLoad
        }
        smoothedLoad = currentSmoothed

        let level = snapshot.computeLoadLevel(
            effectiveLoadPercent: currentSmoothed * 100.0,
            previous: lastLevel
        )
        let quantized = Int((currentSmoothed * 20).rounded()) // 5% steps avoids redraw churn
        let darkBar = isDarkAppearance(for: button)

        if level != lastLevel || quantized != lastQuantizedLoad || darkBar != lastIsDarkBar {
            lastLevel = level
            lastQuantizedLoad = quantized
            lastIsDarkBar = darkBar
            button.image = SpeedometerIcon.image(load: currentSmoothed, level: level, isDarkBar: darkBar)
        }

        let roundedCPU = Int((snapshot.cpuLoad / 5.0).rounded()) * 5
        let roundedGPU = Int((snapshot.gpuLoad / 5.0).rounded()) * 5
        let newToolTip: String
        if let cpuTemp = snapshot.cpuTemp {
            let roundedTemp = Int((cpuTemp / 2.0).rounded()) * 2
            newToolTip = "CPU \(roundedCPU)% (\(roundedTemp)°C) · GPU \(roundedGPU)% · \(L10n.ram) \(snapshot.memory.percent)%"
        } else {
            newToolTip = "CPU \(roundedCPU)% · GPU \(roundedGPU)% · \(L10n.ram) \(snapshot.memory.percent)%"
        }
        if newToolTip != lastToolTip {
            lastToolTip = newToolTip
            button.toolTip = newToolTip
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) -> (enabled: Bool, errorMessage: String?) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                let actual = (SMAppService.mainApp.status == .enabled)
                return (actual, enabled ? L10n.launchAtLoginError : nil)
            }
            let actual = (SMAppService.mainApp.status == .enabled)
            let error = (enabled && !actual) ? L10n.launchAtLoginError : nil
            return (actual, error)
        }
        return (false, nil)
    }
}
