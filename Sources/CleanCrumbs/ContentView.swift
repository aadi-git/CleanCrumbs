import SwiftUI
import AppKit

struct ContentView: View {
    @StateObject private var model = Model()
    private var page: Page { model.page ?? .dashboard }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Clean Crumbs").font(.title3.bold()).padding(.top, 36).padding(.bottom, 20)
                ForEach(Page.allCases.filter { $0 != .cleanup }) { item in
                    if item == .leftovers || item == .activity {
                        Text(item == .leftovers ? "Utilities" : "App").font(.caption.bold()).foregroundStyle(.secondary).padding(.top, 10)
                    }
                    Button { model.page = item } label: {
                        Label(item.rawValue, systemImage: item.icon)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                            .background(item == page ? Color.white.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Label("No telemetry", systemImage: "lock.shield").font(.caption).foregroundStyle(.secondary)
                Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown")")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding(14).frame(width: 200)
            .background(Theme.side, in: RoundedRectangle(cornerRadius: 14))
            .padding(8)

            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(page.rawValue).font(.title2.bold())
                    Spacer()
                    Button("Find leftovers", action: model.find)
                        .disabled(model.busy || model.selectedScanPlaces.isEmpty)
                }
                .buttonStyle(Pill())
                if model.busy {
                    VStack(alignment: .leading) {
                        if let fraction = model.progress {
                            Text("Measuring candidate sizes: \(Int(fraction * 100))% \(model.remaining)")
                            ProgressView(value: fraction).tint(.blue)
                        } else {
                            Text("Checking installed apps…")
                            ProgressView().progressViewStyle(.linear).tint(.blue)
                        }
                    }
                    .card()
                }
                switch page {
                case .dashboard: Dashboard(model: model)
                case .leftovers: Leftovers(model: model)
                case .uninstall: UninstallPage()
                case .cleanup: Cleanup(model: model)
                case .activity: Activity(model: model)
                case .settings: SettingsPage(model: model)
                }
                if !model.selection.isEmpty && page != .cleanup && page != .uninstall {
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                        Text("\(model.selection.count) folders selected, \(bytes(model.selected))").fontWeight(.semibold)
                        Spacer()
                        Button("Clear") { model.selection = [] }.buttonStyle(.borderless)
                        Button("Review", action: model.review).buttonStyle(Pill()).disabled(model.busy)
                    }
                    .card()
                }
                Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            .padding(24).padding(.top, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.back)
        .ignoresSafeArea()
        .confirmationDialog("Move \(model.entries.count) items (\(bytes(model.selected))) to Trash?", isPresented: $model.confirming) {
            Button("Move to Trash", role: .destructive, action: model.trash)
        } message: { Text("Space is freed only after you empty the Trash.") }
    }
}
