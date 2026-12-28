import EchoKit
import Observation

/// The Search screen, kept up to date by the engine.
@MainActor
@Observable
final class SearchModel {
    private(set) var state: EchoSearchState?
    /// What the field shows. The engine follows it, and only replaces it when a search starts or ends.
    private(set) var text = ""
    /// Set to move the keyboard focus to the field.
    var wantsFocus = false
    let results: FeedModel

    @ObservationIgnored private let search: EchoSearch
    @ObservationIgnored private var subscription: EchoSubscription?

    init(_ search: EchoSearch) {
        self.search = search
        results = FeedModel(search.results)
        subscription = search.observe { [weak self] state in
            MainActor.assumeIsolated { self?.apply(state) }
        }
    }

    func type(_ text: String) {
        guard text != self.text else { return }
        self.text = text
        if text.isEmpty { clear() } else { search.setDraft(text: text) }
    }

    func submit(_ query: String) {
        text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        search.submit(query: text)
    }

    /// Goes back to browsing.
    func clear() {
        text = ""
        search.clear()
    }

    func openSuggestions() { search.openSuggestions() }

    func closeSuggestions() {
        guard state?.isSuggesting == true else { return }
        search.closeSuggestions()
        text = state?.query ?? ""
    }

    func deleteRecent(_ query: String) { search.deleteRecent(query: query) }
    func clearRecents() { search.clearRecents() }
    func play(_ suggestion: EchoSuggestion) { search.play(suggestion: suggestion) }

    private func apply(_ new: EchoSearchState) {
        if new.query != state?.query || new.extensionId != state?.extensionId { text = new.query }
        state = new
    }
}
