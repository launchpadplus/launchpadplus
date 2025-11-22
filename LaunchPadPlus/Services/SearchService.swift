import Foundation
import Combine

class SearchService: ObservableObject {
    @Published var searchFilter = SearchFilter()
    @Published var searchResults: [LaunchpadItem] = []

    private var cancellables = Set<AnyCancellable>()
    private let appManager: AppManager

    init(appManager: AppManager) {
        self.appManager = appManager

        $searchFilter
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] filter in
                self?.performSearch(with: filter)
            }
            .store(in: &cancellables)

        appManager.$launchpadItems
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.performSearch(with: self?.searchFilter ?? SearchFilter())
                }
            }
            .store(in: &cancellables)

        performSearch(with: searchFilter)

        appManager.$apps
            .filter { !$0.isEmpty }
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.performSearch(with: self?.searchFilter ?? SearchFilter())
                }
            }
            .store(in: &cancellables)
    }

    private func performSearch(with filter: SearchFilter) {
        let trimmedQuery = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedQuery.isEmpty {
            searchResults = appManager.launchpadItems
        } else {
            let allApps = appManager.allAppsIncludingGroups()
            let filtered = allApps.filter { filter.matches($0) }
            let sorted = filter.sort(filtered)
            searchResults = sorted.map { LaunchpadItem.app($0) }
        }
    }

    func updateQuery(_ query: String) {
        searchFilter.query = query
    }

    func clearSearch() {
        searchFilter = SearchFilter()
    }

    func getFilteredItems() -> [LaunchpadItem] {
        return searchResults
    }
}
