import SwiftUI
import AppKit

struct Cleanup: View {
    @ObservedObject var model: Model
    var chosen: [(item: Leftover, entry: Entry)] {
        CleanGroup.all.flatMap { model.rows($0) }.filter { model.selection.contains($0.entry.url) }
    }
    var body: some View {
        Button { model.page = .leftovers } label: { Label("Back to Clean", systemImage: "chevron.left") }
            .buttonStyle(.borderless)
        if chosen.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle").font(.system(size: 48)).foregroundStyle(.green)
                Text("Nothing left to review").font(.title3.bold())
                Button("Open Trash") {
                    NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash"))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 12) {
                Stat(title: "Space to move", value: bytes(model.selected))
                Stat(title: "Folders", value: "\(chosen.count)")
                Stat(title: "Need checking", value: "\(chosen.filter { $0.item.note != "Likely leftover" }.count)")
            }
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(CleanGroup.all) { group in
                        let rows = chosen.filter { group.places.contains($0.entry.place) }
                        if !rows.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Label(group.name, systemImage: group.icon).font(.headline).foregroundStyle(group.color)
                                ForEach(rows, id: \.entry.url) { row in
                                    FolderRow(item: row.item, entry: row.entry) {
                                        Button { model.selection.remove(row.entry.url) } label: { Image(systemName: "xmark.circle.fill") }
                                            .buttonStyle(.borderless).help("Keep this folder")
                                    }
                                    .contextMenu {
                                        copyMenu(row.item.id, row.entry.url)
                                        Button("Keep this folder") { model.selection.remove(row.entry.url) }
                                    }
                                }
                            }
                            .card()
                        }
                    }
                }
            }
            HStack {
                Text("Space is freed only after you empty the Trash.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Show all in Finder") { reveal(chosen.map(\.entry.url)) }.buttonStyle(.borderless)
                Button("Move to Trash…") { model.confirming = true }.buttonStyle(Pill()).disabled(model.busy)
            }
        }
    }
}
