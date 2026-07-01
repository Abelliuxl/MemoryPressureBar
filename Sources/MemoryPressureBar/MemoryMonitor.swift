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

    static func formatBytes(_ bytes: UInt64) -> String {
        let gib = Double(bytes) / 1_073_741_824.0
        return String(format: "%.1f GB", gib)
    }
}

struct ProcessMemoryUsage {
    let pid: pid_t
    let name: String
    let bytes: UInt64
    let totalMemory: UInt64

    var sizeDescription: String {
        MemorySnapshot.formatBytes(bytes)
    }

    var percentageDescription: String {
        guard totalMemory > 0 else {
            return "0%"
        }

        let ratio = Double(bytes) / Double(totalMemory)
        return String(format: "%.1f%%", ratio * 100)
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
        pressureLevel = Self.readPressureLevel() ?? .normal
        startMemoryPressureEvents()
    }

    func currentSnapshot() -> MemorySnapshot {
        let usedBytes = Self.readUsedMemory(totalMemory: totalMemory)
        let ratio = totalMemory > 0 ? min(max(Double(usedBytes) / Double(totalMemory), 0.0), 1.0) : 0.0
        let pressure = currentPressureLevel()

        return MemorySnapshot(
            usedBytes: usedBytes,
            totalBytes: totalMemory,
            usedRatio: ratio,
            pressure: pressure
        )
    }

    func topProcessMemoryUsage(limit: Int) -> [ProcessMemoryUsage] {
        guard limit > 0 else {
            return []
        }

        return Self.readProcessMemoryUsage(totalMemory: totalMemory)
            .sorted { lhs, rhs in
                if lhs.bytes == rhs.bytes {
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                }

                return lhs.bytes > rhs.bytes
            }
            .prefix(limit)
            .map { $0 }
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
            if let sampledLevel = Self.readPressureLevel() {
                nextLevel = sampledLevel
            } else if source.mask.contains(.critical) {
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

    private func currentPressureLevel() -> MemoryPressureLevel {
        let sampledLevel = Self.readPressureLevel()

        return stateQueue.sync {
            if let sampledLevel {
                pressureLevel = sampledLevel
            }

            return pressureLevel
        }
    }

    private static func readTotalMemory() -> UInt64 {
        var totalMemory: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        let result = sysctlbyname("hw.memsize", &totalMemory, &size, nil, 0)
        return result == 0 ? totalMemory : 0
    }

    private static func readPressureLevel() -> MemoryPressureLevel? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let result = sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)

        guard result == 0 else {
            return nil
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

    private static func readProcessMemoryUsage(totalMemory: UInt64) -> [ProcessMemoryUsage] {
        let pidCount = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard pidCount > 0 else {
            return []
        }

        let pidCapacity = Int(pidCount) / MemoryLayout<pid_t>.stride
        var pids = Array(repeating: pid_t(0), count: pidCapacity)
        let bytesWritten = pids.withUnsafeMutableBytes { buffer in
            proc_listpids(UInt32(PROC_ALL_PIDS), 0, buffer.baseAddress, Int32(buffer.count))
        }

        guard bytesWritten > 0 else {
            return []
        }

        let returnedCount = min(Int(bytesWritten) / MemoryLayout<pid_t>.stride, pids.count)

        return pids.prefix(returnedCount).compactMap { pid in
            guard pid > 0 else {
                return nil
            }

            let bytes = readProcessResidentMemory(pid: pid)
            guard bytes > 0 else {
                return nil
            }

            return ProcessMemoryUsage(
                pid: pid,
                name: readProcessName(pid: pid),
                bytes: bytes,
                totalMemory: totalMemory
            )
        }
    }

    private static func readProcessResidentMemory(pid: pid_t) -> UInt64 {
        var taskInfo = proc_taskinfo()
        let result = withUnsafeMutablePointer(to: &taskInfo) { pointer in
            proc_pidinfo(
                pid,
                Int32(PROC_PIDTASKINFO),
                0,
                UnsafeMutableRawPointer(pointer),
                Int32(MemoryLayout<proc_taskinfo>.stride)
            )
        }

        guard result == Int32(MemoryLayout<proc_taskinfo>.stride) else {
            return 0
        }

        return UInt64(taskInfo.pti_resident_size)
    }

    private static func readProcessName(pid: pid_t) -> String {
        var nameBuffer = [CChar](repeating: 0, count: Int(MAXCOMLEN + 1))
        let length = proc_name(pid, &nameBuffer, UInt32(nameBuffer.count))

        if length > 0 {
            let name = String(cString: nameBuffer)
            if !name.isEmpty {
                return name
            }
        }

        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let pathLength = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))

        guard pathLength > 0 else {
            return "PID \(pid)"
        }

        let path = String(cString: pathBuffer)
        let processName = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent

        return processName.isEmpty ? "PID \(pid)" : processName
    }
}
