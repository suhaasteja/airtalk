import Darwin
import Foundation
import UIKit

/// Battery, heat, CPU and memory snapshots for the session log.
@MainActor
enum Health {
    struct Snapshot {
        let battery: Float          // 0…1, or −1 when unknown
        let charging: Bool
        let thermal: ProcessInfo.ThermalState
        let cpuPercent: Double      // this app, summed across cores
        let memoryMB: Double        // physical footprint
    }

    static func snapshot() -> Snapshot {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        return Snapshot(battery: device.batteryLevel,
                        charging: [.charging, .full].contains(device.batteryState),
                        thermal: ProcessInfo.processInfo.thermalState,
                        cpuPercent: cpuUsage(), memoryMB: memoryFootprintMB())
    }

    static func describe(_ s: Snapshot) -> String {
        let thermal = switch s.thermal {
        case .nominal: "nominal"; case .fair: "fair"; case .serious: "SERIOUS"; case .critical: "CRITICAL"
        @unknown default: "?"
        }
        let battery = s.battery < 0 ? "?" : String(format: "%.0f%%", s.battery * 100)
        return String(format: "battery %@%@ · thermal %@ · cpu %.0f%% · memory %.0f MB",
                      battery, s.charging ? " (charging)" : "", thermal, s.cpuPercent, s.memoryMB)
    }

    /// CPU used by this process across all threads, in percent of one core.
    private static func cpuUsage() -> Double {
        var threads: thread_act_array_t?
        var count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &threads, &count) == KERN_SUCCESS, let threads else { return 0 }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: threads)),
                          vm_size_t(Int(count) * MemoryLayout<thread_t>.stride))
        }
        var total = 0.0
        for i in 0..<Int(count) {
            var info = thread_basic_info()
            var infoCount = mach_msg_type_number_t(THREAD_INFO_MAX)
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(infoCount)) {
                    thread_info(threads[i], thread_flavor_t(THREAD_BASIC_INFO), $0, &infoCount)
                }
            }
            if result == KERN_SUCCESS, info.flags & TH_FLAGS_IDLE == 0 {
                total += Double(info.cpu_usage) / Double(TH_USAGE_SCALE) * 100
            }
        }
        return total
    }

    private static func memoryFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}
