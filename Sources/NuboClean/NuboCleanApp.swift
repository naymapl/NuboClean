import SwiftUI
import CleanCore

@main
struct NuboCleanApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("NuboClean", id: "main") {
            MainView(model: model).frame(minWidth: 900, minHeight: 520)
        }
        .defaultSize(width: 1200, height: 850)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Skanuj ponownie") { model.scan(model.section) }.keyboardShortcut("r").disabled(model.isBusy)
                Button("Szukaj") { model.finds += 1 }.keyboardShortcut("f").disabled(model.section == .overview)
                Button(model.isCompact ? "Rozwiń pasek boczny" : "Zwiń pasek boczny") { withAnimation(.easeInOut(duration: 0.2)) { model.isCompact.toggle() } }.keyboardShortcut("s", modifiers: [.command, .control])
            }
        }
    }
}

struct MainView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(model: model).frame(width: model.isCompact ? Sidebar.compact : Sidebar.full)
            Rectangle().fill(.separator).frame(width: 1).ignoresSafeArea()
            VStack(spacing: 0) {
                switch model.section {
                case .overview: OverviewView(model: model)
                case .apps: AppsView(model: model)
                case .updates: UpdatesView(model: model)
                case .history: HistoryView(model: model)
                default: GroupsView(model: model, section: model.section)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).navigationTitle(model.section.title)
        }
        .sheet(item: $model.pending) { ConfirmView(model: model, pending: $0) }
        .buttonStyle(NuboButton())
        .onAppear { model.scanIfNeeded(model.section); FieldRelease.start() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refreshAccess() }
    }
}

struct Banner: View {
    let icon: String
    let text: String
    var body: some View {
        Label(text, systemImage: icon).font(.callout).lineLimit(1).truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 8)
            .background(.yellow.opacity(0.15))
    }
}

struct AccessBanner: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield").font(.title2).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("Lista może być niepełna").font(.callout.weight(.medium))
                Text("Włącz NuboClean w Pełnym dostępie do dysku, a potem uruchom go ponownie.").font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Otwórz Ustawienia") { Access.openSettings() }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(.quaternary.opacity(0.5))
    }
}
