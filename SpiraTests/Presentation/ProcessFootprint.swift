import Foundation
import Darwin

/// Read-only measurement of this process, used only by native tests.
enum ProcessFootprint {
    static func read() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        let footprintEnd = (MemoryLayout<task_vm_info_data_t>.offset(of: \.phys_footprint) ?? 0) + MemoryLayout<UInt64>.size
        guard result == KERN_SUCCESS, Int(count) * MemoryLayout<integer_t>.size >= footprintEnd else { return nil }
        return info.phys_footprint
    }
}
