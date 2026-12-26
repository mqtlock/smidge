import Darwin
import SwiftUI

/// Processor, memory and storage, read only while the row is on screen.
struct Stats: Equatable {
    var cpu: Double?
    var memory = 0.0
    var free: Int64 = 0
    var storage = 0.0

    struct Ticks { var busy: UInt64, total: UInt64 }

    /// The counters only ever grow, so the load is the difference between two readings.
    static func load(_ a: Ticks, _ b: Ticks) -> Double? {
        b.total > a.total && b.busy >= a.busy ? Double(b.busy - a.busy) / Double(b.total - a.total) : nil
    }

    static func ticks() -> Ticks? {
        var info = host_cpu_load_info(), count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks, busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3) // user, system, nice
        return Ticks(busy: busy, total: busy + UInt64(t.2))
    }

    /// App memory, wired and compressed, which is what Activity Monitor calls used.
    static func memoryInUse() -> Double {
        var info = vm_statistics64(), count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let pages = Double(info.internal_page_count) - Double(info.purgeable_count) + Double(info.wire_count) + Double(info.compressor_page_count)
        return min(max(pages * Double(getpagesize()) / Double(ProcessInfo.processInfo.physicalMemory), 0), 1)
    }

    static func disk() -> (free: Int64, used: Double) {
        let values = try? URL(filePath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage, let total = values?.volumeTotalCapacity, total > 0 else { return (0, 0) }
        return (free, min(max(1 - Double(free) / Double(total), 0), 1))
    }

    private static let host = mach_host_self()
}

struct StatsRow: View {
    static let height: CGFloat = 20
    @State private var stats = Stats()

    var body: some View {
        HStack(spacing: 18) {
            item("CPU", stats.cpu ?? 0, stats.cpu.map(percent) ?? "–").frame(width: 118)
            item("RAM", stats.memory, percent(stats.memory)).frame(width: 118)
            item("Storage", stats.storage, "\(stats.free / 1_000_000_000) GB free")
        }
        .font(.system(size: 10.5, weight: .medium))
        .lineLimit(1)
        .frame(height: Self.height - 6)
        .padding(.bottom, 6)
        .task {
            #if DEBUG
            if Demo.active { stats = Stats(cpu: 0.18, memory: 0.52, free: Demo.flags.contains("long") ? 8_888_800_000_000 : 312_000_000_000, storage: 0.38); return }
            #endif
            let disk = Stats.disk()
            (stats.free, stats.storage) = (disk.free, disk.used)
            var last = Stats.ticks(), pause = 0.4
            while !Task.isCancelled {
                stats.memory = Stats.memoryInUse()
                try? await Task.sleep(for: .seconds(pause))
                pause = 2
                let now = Stats.ticks()
                if let last, let now, let load = Stats.load(last, now) { stats.cpu = load }
                last = now
            }
        }
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

    private func item(_ name: String, _ fraction: Double, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(name).foregroundStyle(Color.secondaryText).fixedSize()
            GeometryReader { g in
                Color.fillActive.overlay(alignment: .leading) { Color.primaryText.frame(width: g.size.width * fraction) }
            }
            .frame(height: 4)
            .clipShape(.capsule)
            // The outer fixedSize keeps a long value from being squeezed over the bar.
            Text(value).monospacedDigit().frame(minWidth: 28, alignment: .trailing).fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(value)
        .animation(.easeOut(duration: 0.3), value: fraction)
    }
}
