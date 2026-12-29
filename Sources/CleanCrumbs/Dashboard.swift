import SwiftUI
import AppKit

struct Dashboard: View {
    @ObservedObject var model: Model

    var disk: (text: String, used: Int64) {
        let v = try? FileManager.default.homeDirectoryForCurrentUser
            .resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        guard let size = v?.volumeTotalCapacity, let free = v?.volumeAvailableCapacityForImportantUsage else { return ("Unknown", 0) }
        return (bytes(Int64(size) - free), Int64(size) - free)
    }
    var byPlace: [(name: String, size: Int64)] {
        Dictionary(grouping: model.items.flatMap(\.entries), by: \.place)
            .map { (name: $0.key, size: $0.value.reduce(0) { $0 + $1.size }) }
            .sorted { $0.size > $1.size }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        Stat(title: "Disk used", value: disk.text)
                        Stat(title: "Possible leftovers", value: bytes(model.total))
                    }
                    if !model.items.isEmpty {
                        SizeChart(title: "Largest leftovers", data: model.items.map { (name: $0.id, size: $0.size) })
                        SizeChart(title: "By Library folder", data: byPlace)
                    }
                }
            }
            VStack(spacing: 16) {
                VStack(spacing: 12) {
                    Ring(fraction: Double(model.total) / Double(max(disk.used, 1)))
                    Text("of used disk space may be leftovers").font(.caption).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).card()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Recent scans").font(.headline)
                    ForEach(model.history, id: \.self) { Text($0).font(.caption) }
                }
                .card()
                Spacer()
            }
            .frame(width: 210)
        }
    }
}
