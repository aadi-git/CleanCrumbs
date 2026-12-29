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
                    ScanScopePicker(model: model).card()
                    if model.hasScanned {
                        HStack(spacing: 12) {
                            Stat(title: "Disk used", value: disk.text)
                            Stat(title: "Possible leftovers", value: bytes(model.total))
                        }
                        if !model.items.isEmpty {
                            SizeChart(title: "Largest leftovers", data: model.items.map { (name: $0.id, size: $0.size) })
                            SizeChart(title: "By Library folder", data: byPlace)
                        } else {
                            Text("No possible leftovers were found in the selected locations.")
                                .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                                .card()
                        }
                    } else if !model.busy {
                        Text("Choose a scope above, then select Find leftovers to begin.")
                            .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                            .card()
                    }
                }
            }
            VStack(spacing: 16) {
                if model.hasScanned {
                    VStack(spacing: 12) {
                        Ring(fraction: Double(model.total) / Double(max(disk.used, 1)))
                        Text("of used disk space may be leftovers").font(.caption).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).card()
                } else if !model.busy {
                    Text("Run a scan to see possible leftovers.")
                        .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity).card()
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Recent scans").font(.headline)
                    if model.history.isEmpty {
                        Text("No scans yet.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(model.history, id: \.self) { Text($0).font(.caption) }
                    }
                }
                .card()
                Spacer()
            }
            .frame(width: 210)
        }
    }
}

struct ScanScopePicker: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Scan scope").font(.headline)
            Picker("Scan scope", selection: Binding(
                get: { model.scanMode },
                set: { model.setScanMode($0) }
            )) {
                ForEach(ScanMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .disabled(model.busy)
            Text(model.scanMode.description).font(.callout).foregroundStyle(.secondary)

            if model.scanMode == .basic {
                ForEach(ScanLocation.all.filter { ScanLocation.basicNames.contains($0.name) }) { location in
                    locationDescription(location)
                }
            } else {
                HStack {
                    Text("Locations").font(.subheadline.bold())
                    Spacer()
                    Button("Select all") { model.selectAllScanLocations() }
                        .disabled(model.busy || model.selectedScanPlaces == ScanMode.advanced.locations)
                }
                ForEach(ScanLocation.all) { location in
                    Toggle(isOn: Binding(
                        get: { model.selectedScanPlaces.contains(location.name) },
                        set: { model.setScanLocation(location.name, enabled: $0) }
                    )) {
                        locationDescription(location)
                    }
                    .disabled(model.busy)
                }
                if model.selectedScanPlaces.isEmpty {
                    Text("Select at least one location before scanning.")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Text("Scope controls the Library locations checked for leftovers; installed-app inventory is still checked to avoid flagging data for apps you still use.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Scanning only finds possible leftovers. Nothing is selected for removal automatically.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func locationDescription(_ location: ScanLocation) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(location.name).font(.subheadline)
            Text(location.description).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
