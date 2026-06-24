import Darwin
import Dispatch
import Foundation

enum MemoryPressureLevel: String {
    case normal
    case warning
    case critical

    var displayName: String {
        switch self {
        case .normal:
            "Normal"
        case .warning:
            "Warning"
        case .critical:
            "Critical"
        }
    }
}

struct MemorySnapshot {
    let usedBytes: UInt64
    let totalBytes: UInt64
    let usedRatio: Double
    let pressure: MemoryPressureLevel

    var usedDescription: String {
        Self.formatBytes(usedBytes)
    }

    var totalDescription: String {
        Self.formatBytes(totalBytes)
    }

    var percentageDescription: String {
        "\(Int((usedRatio * 100).rounded()))%"
    }

    private static func formatBytes(_ bytes: UInt64) -> String {
        let gib = Double(bytes) / 1_073_741_824.0
        return String(format: "%.1f GB", gib)
    }
}

final class MemoryMonitor {
    var onPressureChange: ((MemoryPressureLevel) -> Void)?

    private let stateQueue = DispatchQueue(label: "com.liuxiaoliang.MemoryPressureBar.monitor")
    private let totalMemory: UInt64
    private var pressureLevel: MemoryPressureLevel
    private var pressureSource: (any DispatchSourceMemoryPressure)?

    init() {
        totalMemory = Self.readTotalMemory()
        pressureLevel = Self.readInitialPressureLevel()
        startMemoryPressureEvents()
    }

    func currentSnapshot() -> MemorySnapshot {
        let usedBytes = Self.readUsedMemory(totalMemory: totalMemory)
        let ratio = totalMemory > 0 ? min(max(Double(usedBytes) / Double(totalMemory), 0.0), 1.0) : 0.0
        let pressure = stateQueue.sync { pressureLevel }

        return MemorySnapshot(
            usedBytes: usedBytes,
            totalBytes: totalMemory,
            usedRatio: ratio,
            pressure: pressure
        )
    }

    private func startMemoryPressureEvents() {
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical],
            queue: stateQueue
        )

        source.setEventHandler { [weak self, weak source] in
            guard let self, let source else {
                return
            }

            let nextLevel: MemoryPressureLevel
            if source.mask.contains(.critical) {
                nextLevel = .critical
            } else if source.mask.contains(.warning) {
                nextLevel = .warning
            } else {
                nextLevel = .normal
            }

            guard nextLevel != pressureLevel else {
                return
            }

            pressureLevel = nextLevel
            DispatchQueue.main.async { [weak self] in
                self?.onPressureChange?(nextLevel)
            }
        }

        source.resume()
        pressureSource = source
    }

    private static func readTotalMemory() -> UInt64 {
        var totalMemory: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        let result = sysctlbyname("hw.memsize", &totalMemory, &size, nil, 0)
        return result == 0 ? totalMemory : 0
    }

    private static func readInitialPressureLevel() -> MemoryPressureLevel {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let result = sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)

        guard result == 0 else {
            return .normal
        }

        switch level {
        case Int32.min...1:
            return .normal
        case 2:
            return .warning
        default:
            return .critical
        }
    }

    private static func readUsedMemory(totalMemory: UInt64) -> UInt64 {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        )

        let result = withUnsafeMutablePointer(to: &stats) { statsPointer in
            statsPointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, reboundPointer, &count)
            }
        }

        guard result == KERN_SUCCESS else {
            return 0
        }

        var pageSize = vm_size_t()
        guard host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS else {
            return 0
        }

        let usedPages =
            UInt64(stats.active_count) +
            UInt64(stats.wire_count) +
            UInt64(stats.compressor_page_count)

        let usedBytes = usedPages * UInt64(pageSize)
        return min(usedBytes, totalMemory)
    }
}
