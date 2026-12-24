import Foundation
import IOKit
import Darwin
import MacLoadCore

final class MetricsCollector {
    private var prevCPUTicks: [UInt64]?
    private let pageSize: UInt64
    private let totalPhysicalMemory: UInt64
    private var lastDiskUpdateUptime: TimeInterval = -.infinity
    private var cachedDisk = DiskMetrics()

    private let temperatureReader = HIDTemperatureReader()

    init() {
        var size: vm_size_t = 0
        host_page_size(mach_host_self(), &size)
        self.pageSize = UInt64(size > 0 ? size : 16384)
        self.totalPhysicalMemory = ProcessInfo.processInfo.physicalMemory
    }

    func collect(diskMaxAge: TimeInterval = 30) -> SystemSnapshot {
        let cpuLoad = readCPULoad()
        let gpuLoad = readGPULoad()
        let temps = temperatureReader.readTemperatures()
        let memory = readMemory()
        let swap = readSwap()

        let now = ProcessInfo.processInfo.systemUptime
        if now - lastDiskUpdateUptime >= diskMaxAge {
            cachedDisk = readDisk()
            lastDiskUpdateUptime = now
        }

        return SystemSnapshot(
            cpuLoad: cpuLoad,
            cpuTemp: temps.cpu,
            gpuLoad: gpuLoad,
            gpuTemp: temps.gpu,
            memory: memory,
            swap: swap,
            disk: cachedDisk
        )
    }

    // MARK: - CPU Load (Mach host_processor_info)

    private func readCPULoad() -> Double {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )
        guard result == KERN_SUCCESS, let info = cpuInfo else {
            return 0
        }
        defer {
            let byteCount = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), byteCount)
        }

        var user: UInt64 = 0
        var system: UInt64 = 0
        var idle: UInt64 = 0
        var nice: UInt64 = 0

        let stride = Int(CPU_STATE_MAX)
        for cpu in 0..<Int(numCPUs) {
            let base = cpu * stride
            user &+= UInt64(bitPattern: Int64(info[base + Int(CPU_STATE_USER)]))
            system &+= UInt64(bitPattern: Int64(info[base + Int(CPU_STATE_SYSTEM)]))
            idle &+= UInt64(bitPattern: Int64(info[base + Int(CPU_STATE_IDLE)]))
            nice &+= UInt64(bitPattern: Int64(info[base + Int(CPU_STATE_NICE)]))
        }

        let current = [user, system, idle, nice]
        defer { prevCPUTicks = current }

        guard let prev = prevCPUTicks, prev.count == 4 else {
            return 0
        }

        let dUser = current[0] &- prev[0]
        let dSys = current[1] &- prev[1]
        let dIdle = current[2] &- prev[2]
        let dNice = current[3] &- prev[3]
        let total = dUser &+ dSys &+ dIdle &+ dNice
        guard total > 0 else { return 0 }

        let active = dUser &+ dSys &+ dNice
        return min(max((Double(active) / Double(total)) * 100.0, 0), 100)
    }

    // MARK: - GPU Load (IOAccelerator PerformanceStatistics)

    private func readGPULoad() -> Double {
        var iterator: io_iterator_t = 0
        let kr = IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        )
        guard kr == kIOReturnSuccess else { return 0 }
        defer { IOObjectRelease(iterator) }

        var maxUtil: Double = 0
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            var properties: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == kIOReturnSuccess,
                  let dict = properties?.takeRetainedValue() as? [String: Any],
                  let stats = dict["PerformanceStatistics"] as? [String: Any]
            else { continue }

            if let util = (stats["Device Utilization %"] as? NSNumber)?.doubleValue
                ?? (stats["Renderer Utilization %"] as? NSNumber)?.doubleValue {
                maxUtil = max(maxUtil, util)
            }
        }
        return min(max(maxUtil, 0), 100)
    }

    // MARK: - RAM Usage (host_statistics64)

    private func readMemory() -> MemoryMetrics {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else {
            return MemoryMetrics(usedBytes: 0, totalBytes: totalPhysicalMemory)
        }

        // Matches macOS Activity Monitor "Memory Used" closely:
        // App memory (internal - purgeable) + wired + compressed
        let appPages = UInt64(stats.internal_page_count) > UInt64(stats.purgeable_count)
            ? UInt64(stats.internal_page_count) - UInt64(stats.purgeable_count)
            : UInt64(stats.active_count)
        let wiredPages = UInt64(stats.wire_count)
        let compressedPages = UInt64(stats.compressor_page_count)
        let used = min((appPages + wiredPages + compressedPages) * pageSize, totalPhysicalMemory)

        return MemoryMetrics(usedBytes: used, totalBytes: totalPhysicalMemory)
    }

    // MARK: - Swap Usage (sysctl vm.swapusage)

    private func readSwap() -> SwapMetrics {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 else {
            return SwapMetrics()
        }
        return SwapMetrics(usedBytes: swap.xsu_used, totalBytes: swap.xsu_total)
    }

    // MARK: - Disk Usage (root volume)

    private func readDisk() -> DiskMetrics {
        let url = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]
        guard let values = try? url.resourceValues(forKeys: keys),
              let totalInt = values.volumeTotalCapacity, totalInt > 0
        else {
            return cachedDisk
        }
        let total = UInt64(totalInt)
        let available: UInt64
        if let important = values.volumeAvailableCapacityForImportantUsage, important >= 0 {
            available = min(UInt64(important), total)
        } else if let basic = values.volumeAvailableCapacity, basic >= 0 {
            available = min(UInt64(basic), total)
        } else {
            available = 0
        }
        let used = total > available ? total - available : 0
        return DiskMetrics(
            name: values.volumeName ?? "Macintosh HD",
            usedBytes: used,
            availableBytes: available,
            totalBytes: total
        )
    }
}

// MARK: - Apple Silicon HID Temperature Reader (rootless, cached services)

private final class HIDTemperatureReader {
    private typealias CreateClientFn = @convention(c) (CFAllocator?) -> OpaquePointer?
    private typealias SetMatchingFn = @convention(c) (OpaquePointer, CFDictionary) -> Void
    private typealias CopyServicesFn = @convention(c) (OpaquePointer) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFn = @convention(c) (OpaquePointer, CFString) -> Unmanaged<CFTypeRef>?
    private typealias CopyEventFn = @convention(c) (OpaquePointer, Int64, Int32, Int64) -> OpaquePointer?
    private typealias GetFloatValueFn = @convention(c) (OpaquePointer, Int32) -> Double

    private let copyEvent: CopyEventFn?
    private let getFloatValue: GetFloatValueFn?

    private var client: OpaquePointer?
    private var retainedServices: CFArray?
    private var cpuServices: [OpaquePointer] = []
    private var fallbackCPUServices: [OpaquePointer] = []
    private var gpuServices: [OpaquePointer] = []

    init() {
        guard let h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else {
            self.copyEvent = nil
            self.getFloatValue = nil
            return
        }

        guard let createSym = dlsym(h, "IOHIDEventSystemClientCreate"),
              let setMatchSym = dlsym(h, "IOHIDEventSystemClientSetMatching"),
              let copyServicesSym = dlsym(h, "IOHIDEventSystemClientCopyServices"),
              let copyPropSym = dlsym(h, "IOHIDServiceClientCopyProperty"),
              let copyEventSym = dlsym(h, "IOHIDServiceClientCopyEvent"),
              let getFloatSym = dlsym(h, "IOHIDEventGetFloatValue")
        else {
            self.copyEvent = nil
            self.getFloatValue = nil
            return
        }

        let createClient = unsafeBitCast(createSym, to: CreateClientFn.self)
        let setMatching = unsafeBitCast(setMatchSym, to: SetMatchingFn.self)
        let copyServices = unsafeBitCast(copyServicesSym, to: CopyServicesFn.self)
        let copyProperty = unsafeBitCast(copyPropSym, to: CopyPropertyFn.self)
        self.copyEvent = unsafeBitCast(copyEventSym, to: CopyEventFn.self)
        self.getFloatValue = unsafeBitCast(getFloatSym, to: GetFloatValueFn.self)

        guard let client = createClient(kCFAllocatorDefault) else { return }
        self.client = client

        let matching: [String: Any] = ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5]
        setMatching(client, matching as CFDictionary)

        guard let services = copyServices(client)?.takeRetainedValue() else { return }
        self.retainedServices = services

        let count = CFArrayGetCount(services)
        for idx in 0..<count {
            guard let rawPtr = CFArrayGetValueAtIndex(services, idx) else { continue }
            let svc = OpaquePointer(rawPtr)
            guard let propRef = copyProperty(svc, "Product" as CFString)?.takeRetainedValue() else { continue }
            let name = (propRef as? String) ?? ""
            let lower = name.lowercased()

            if lower.contains("pacc mtr temp") || lower.contains("eacc mtr temp") {
                cpuServices.append(svc)
            } else if lower.contains("pmu tdie") || lower.contains("pmu2 tdie") {
                fallbackCPUServices.append(svc)
            } else if lower.contains("gpu mtr temp") {
                gpuServices.append(svc)
            }
        }
    }

    deinit {
        retainedServices = nil
        if let client {
            Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(client)).release()
        }
    }

    func readTemperatures() -> (cpu: Double?, gpu: Double?) {
        let activeCPU = cpuServices.isEmpty ? fallbackCPUServices : cpuServices
        let cpu = averageTemperature(for: activeCPU)
        let gpu = averageTemperature(for: gpuServices)
        return (cpu, gpu)
    }

    private func averageTemperature(for services: [OpaquePointer]) -> Double? {
        guard !services.isEmpty, let copyEvent, let getFloatValue else { return nil }
        var sum = 0.0
        var count = 0

        for svc in services {
            guard let event = copyEvent(svc, 15, 0, 0) else { continue }
            let temp = getFloatValue(event, 15 << 16)
            Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(event)).release()
            if temp > 10 && temp < 120 {
                sum += temp
                count += 1
            }
        }
        guard count > 0 else { return nil }
        return sum / Double(count)
    }
}
