import SwiftUI
import CleanCore

/// Ręczny adres programu, którego źródła nie da się znaleźć.
struct GitHubField: View {
    @ObservedObject var model: AppModel
    let update: AppUpdate
    @StateObject private var draft = Draft()
    final class Draft: ObservableObject { @Published var text = ""; @Published var error: String?; @Published var isBusy = false; @Published var isOpen = false }

    var body: some View {
        let own = model.addresses[update.path]
        VStack(alignment: .leading, spacing: 8) {
            if own != nil, !draft.isOpen {
                HStack(spacing: 10) {
                    Text(L("Adres podany przez Ciebie: \(own!)")).foregroundStyle(.secondary).textSelection(.enabled)
                    Button(L("Zmień")) { draft.text = own!; draft.isOpen = true }
                    Button(L("Usuń")) { model.setAddress(update, nil) { _ in } }
                }
            } else {
                Text(L("Adres na GitHubie")).font(.headline)
                Text(L("Jeśli program pochodzi z GitHuba, wklej adres jego strony. NuboClean zapamięta go i będzie sprawdzać nowe wersje.")).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    TextField(L("Adres na GitHubie"), text: $draft.text, prompt: Text(verbatim: "github.com/autor/projekt")).labelsHidden().textFieldStyle(.roundedBorder).frame(maxWidth: 340).onSubmit(save).disabled(draft.isBusy)
                    Button(L("Sprawdź"), action: save).disabled(draft.isBusy || draft.text.trimmingCharacters(in: .whitespaces).isEmpty)
                    if draft.isOpen { Button(L("Anuluj")) { draft.isOpen = false; draft.error = nil } }
                    if draft.isBusy { ProgressView().controlSize(.small) }
                }
                if let e = draft.error { Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            }
        }
        .font(.callout).fixedSize(horizontal: false, vertical: true)
    }

    private func save() {
        guard !draft.isBusy, let repo = GitHub.repo(from: draft.text) else { draft.error = L("To nie wygląda na adres projektu na GitHubie."); return }
        draft.isBusy = true
        draft.error = nil
        model.setAddress(update, repo) { error in
            draft.isBusy = false
            draft.error = error
            if error == nil { draft.isOpen = false }
        }
    }
}
