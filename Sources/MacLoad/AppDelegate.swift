import AppKit
import SwiftUI
import ServiceManagement
import MacLoadCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var panel: NSPanel?
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var localKeyMonitor: Any?
    private let collector = MetricsCollector()
    private let viewModel = DashboardViewModel()
    private let panelCornerRadius: CGFloat = 16

    private var timer: Timer?
    private var lastLevel: LoadLevel = .normal
    private var smoothedLoad: Double?
    private var lastQuantizedLoad: Int = -1
    private var lastIsDarkBar: Bool = true
    private var lastToolTip: String = ""
    private var lastSnapshot: SystemSnapshot?
    private var lastTextSignature: String = ""
    private var menuBarMode: MenuBarMode = .speedometer
    private var isPopoverOpen = false
    private var lastClosedAt: TimeInterval = -.infinity

    private let backgroundInterval: TimeInterval = 3.0
    private let foregroundInterval: TimeInterval = 1.0

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        menuBarMode = viewModel.menuBarMode
        setupStatusItem()
        setupPopover()

        viewModel.refreshLaunchAtLoginState()
        viewModel.onMenuBarModeChange = { [weak self] mode in
            self?.applyMenuBarMode(mode)
        }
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
        stopMonitors()
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        guard let button = item.button else { return }
        lastIsDarkBar = isDarkAppearance(for: button)
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(togglePopover)
        button.toolTip = "MacLoad"
        updateStatusIcon(snapshot: SystemSnapshot())
    }

    private func setupPopover() {
        let hostingController = NSHostingController(rootView: DashboardView(viewModel: viewModel))
        let fittingSize = hostingController.view.fittingSize

        let effectView = NSVisualEffectView(frame: NSRect(origin: .zero, size: fittingSize))
        effectView.material = .popover
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.maskImage = Self.roundedMaskImage(size: fittingSize, cornerRadius: panelCornerRadius)
        effectView.wantsLayer = true
        effectView.layer?.backgroundColor = NSColor.clear.cgColor
        effectView.layer?.cornerRadius = panelCornerRadius
        effectView.layer?.cornerCurve = .circular
        effectView.layer?.masksToBounds = true
        effectView.layer?.borderWidth = 0.75
        effectView.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor

        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = NSColor.clear.cgColor
        hostingController.view.frame = effectView.bounds
        hostingController.view.autoresizingMask = [.width, .height]
        effectView.addSubview(hostingController.view)

        let floatingPanel = NSPanel(
            contentRect: NSRect(origin: .zero, size: fittingSize),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        floatingPanel.isOpaque = false
        floatingPanel.backgroundColor = .clear
        floatingPanel.hasShadow = true
        floatingPanel.level = .statusBar
        floatingPanel.collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace]
        floatingPanel.contentView = effectView
        panel = floatingPanel
    }

    private static func roundedMaskImage(size: NSSize, cornerRadius: CGFloat) -> NSImage {
        let imageSize = NSSize(width: max(size.width, cornerRadius * 2), height: max(size.height, cornerRadius * 2))
        return NSImage(size: imageSize, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
    }

    @objc private func togglePopover() {
        if isPopoverOpen {
            closePanel()
        } else {
            guard ProcessInfo.processInfo.systemUptime - lastClosedAt >= 0.25 else { return }
            openPanel()
        }
    }

    private func openPanel() {
        guard let button = statusItem?.button,
              let buttonWindow = button.window,
              let panel else { return }

        viewModel.refreshLaunchAtLoginState()
        isPopoverOpen = true
        sample(diskMaxAge: 5.0, forceHistory: false)

        if let effectView = panel.contentView as? NSVisualEffectView,
           let contentView = effectView.subviews.first {
            let size = contentView.fittingSize
            if effectView.frame.size != size {
                panel.setContentSize(size)
                effectView.maskImage = Self.roundedMaskImage(size: size, cornerRadius: panelCornerRadius)
            }
        }

        let buttonRect = buttonWindow.convertToScreen(button.bounds)
        var originX = buttonRect.midX - panel.frame.width / 2
        let originY = buttonRect.minY - panel.frame.height - 6

        if let screenFrame = buttonWindow.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            let margin: CGFloat = 8
            originX = min(max(originX, screenFrame.minX + margin), screenFrame.maxX - panel.frame.width - margin)
        }

        panel.setFrameOrigin(NSPoint(x: round(originX), y: round(originY)))
        panel.invalidateShadow()
        panel.orderFrontRegardless()
        startMonitors()
        scheduleTimer(interval: foregroundInterval)
    }

    private func closePanel() {
        guard isPopoverOpen else { return }
        panel?.orderOut(nil)
        isPopoverOpen = false
        lastClosedAt = ProcessInfo.processInfo.systemUptime
        stopMonitors()
        scheduleTimer(interval: backgroundInterval)
        if NSApp.isActive {
            NSApp.deactivate()
        }
    }

    private func startMonitors() {
        stopMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if let button = self.statusItem?.button,
                   let buttonWindow = button.window {
                    let buttonRect = buttonWindow.convertToScreen(button.bounds)
                    if buttonRect.contains(NSEvent.mouseLocation) {
                        return
                    }
                }
                self.closePanel()
            }
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self, self.isPopoverOpen else { return event }
            if let eventWindow = event.window,
               eventWindow !== self.panel,
               eventWindow !== self.statusItem?.button?.window {
                self.closePanel()
            }
            return event
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.closePanel()
                return nil
            }
            return event
        }
    }

    private func stopMonitors() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor)
            self.localClickMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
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

    private func applyMenuBarMode(_ mode: MenuBarMode) {
        menuBarMode = mode
        lastTextSignature = ""
        lastQuantizedLoad = -1
        lastLevel = .normal
        smoothedLoad = nil
        if let snapshot = lastSnapshot {
            updateStatusIcon(snapshot: snapshot)
        }
    }

    private func updateStatusIcon(snapshot: SystemSnapshot) {
        lastSnapshot = snapshot
        guard let button = statusItem?.button else { return }

        let darkBar = isDarkAppearance(for: button)

        if menuBarMode == .text {
            let metrics = snapshot.menuBarMetrics
            let signature = metrics
                .map { "\($0.percent):\($0.level)" }
                .joined(separator: "|")
            let newSignature = "\(signature)|\(darkBar)|\(L10n.isRussian)"
            if newSignature != lastTextSignature {
                lastTextSignature = newSignature
                lastIsDarkBar = darkBar
                button.image = MetricsTextIcon.image(snapshot: snapshot, isDarkBar: darkBar)
                button.imagePosition = .imageOnly
            }
            updateToolTip(snapshot: snapshot, button: button)
            return
        }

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

        if level != lastLevel || quantized != lastQuantizedLoad || darkBar != lastIsDarkBar {
            lastLevel = level
            lastQuantizedLoad = quantized
            lastIsDarkBar = darkBar
            button.image = SpeedometerIcon.image(load: currentSmoothed, level: level, isDarkBar: darkBar)
            button.imagePosition = .imageOnly
        }

        updateToolTip(snapshot: snapshot, button: button)
    }

    private func updateToolTip(snapshot: SystemSnapshot, button: NSStatusBarButton) {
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
