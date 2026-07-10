import AppKit
import SwiftUI
import Combine

@MainActor
final class RecentDocumentsStore: ObservableObject {
    @Published private(set) var documents: [URL] = []
    @Published private(set) var searchFolders: [URL] = []

    private let defaults = UserDefaults.standard

    init() {
        documents = Self.decodePaths(defaults.stringArray(forKey: "recentMarkdownDocuments") ?? [])
        searchFolders = (defaults.stringArray(forKey: "markdownSearchFolderBookmarks") ?? []).compactMap { encoded in
            guard let data = Data(base64Encoded: encoded) else { return nil }
            var stale = false
            return try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale)
        }
    }

    func remember(_ url: URL?) {
        guard let url else { return }
        documents.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        documents.insert(url, at: 0)
        documents = Array(documents.prefix(30))
        save()
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }

    func addSearchFolder(_ url: URL) {
        guard !searchFolders.contains(where: { $0.standardizedFileURL == url.standardizedFileURL }) else { return }
        searchFolders.append(url)
        save()
    }

    func removeSearchFolder(_ url: URL) {
        searchFolders.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        save()
    }

    private func save() {
        defaults.set(documents.map(\.path), forKey: "recentMarkdownDocuments")
        let bookmarks = searchFolders.compactMap { url in
            try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil).base64EncodedString()
        }
        defaults.set(bookmarks, forKey: "markdownSearchFolderBookmarks")
    }

    private static func decodePaths(_ paths: [String]) -> [URL] {
        paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }
}
