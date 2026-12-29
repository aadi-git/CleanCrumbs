import SwiftUI
import AppKit

struct Leftovers: View {
    @ObservedObject var model: Model
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(CleanGroup.all) { c in
                        let rows = model.rows(c)
                        HStack(spacing: 10) {
                            Toggle("Select likely leftovers", isOn: model.allSafe(c)).labelsHidden().disabled(model.safe(c).isEmpty)
                            Image(systemName: c.icon).font(.title3).frame(width: 34, height: 34)
                                .background(c.color.gradient, in: RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading) {
                                Text(c.name).fontWeight(.semibold)
                                Text("\(rows.count) items").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(bytes(rows.reduce(0) { $0 + $1.entry.size })).monospacedDigit()
                        }
                        .padding(10)
                        .background(c == model.category ? Color.white.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                        .onTapGesture { model.category = c }
                    }
                }
            }
            .frame(width: 290)

            VStack(alignment: .leading, spacing: 8) {
                Text(model.category.name).font(.title3.bold())
                Text(model.category.about).font(.callout).foregroundStyle(.secondary)
                TextField("Search", text: $model.search).textFieldStyle(.roundedBorder)
                Divider()
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(model.rows(model.category).filter {
                            model.search.isEmpty || $0.item.id.localizedCaseInsensitiveContains(model.search)
                                || $0.entry.url.path.localizedCaseInsensitiveContains(model.search)
                        }, id: \.entry.url) { row in
                            HStack {
                                Toggle("Select \(row.item.id)", isOn: model.checked(row.entry.url)).labelsHidden()
                                FolderRow(item: row.item, entry: row.entry) { EmptyView() }
                            }
                            .contextMenu {
                                copyMenu(row.item.id, row.entry.url)
                                Button(model.selection.contains(row.entry.url) ? "Deselect" : "Select") {
                                    model.checked(row.entry.url).wrappedValue.toggle()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@MainActor
func appIcon(_ id: String, _ folder: URL) -> NSImage {
    let workspace = NSWorkspace.shared
    if let app = workspace.urlForApplication(withBundleIdentifier: id) { return workspace.icon(forFile: app.path) }
    let trashed = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash/\(folder.lastPathComponent).app")
    if FileManager.default.fileExists(atPath: trashed.path) { return workspace.icon(forFile: trashed.path) }
    return workspace.icon(forFile: folder.path)
}

struct FolderRow<Action: View>: View {
    let item: Leftover
    let entry: Entry
    @ViewBuilder var action: Action
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: appIcon(item.id, entry.url)).resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading) {
                Text(item.id).lineLimit(1).textSelection(.enabled)
                Text(entry.url.path).font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Text(entry.matchReason).font(.caption2)
                    .foregroundStyle(entry.uncertain ? Color.orange : Color.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Text(bytes(entry.size)).font(.caption).monospacedDigit()
            Button { reveal([entry.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless).help("Show in Finder")
            action
        }
        .contentShape(Rectangle())
        .help(entry.url.path)
    }
}
