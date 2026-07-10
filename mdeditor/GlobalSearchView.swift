import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SearchResult: Identifiable, Hashable {
    let url: URL
    let line: Int
    let excerpt: String
    var id: String { "\(url.path):\(line)" }
}

struct GlobalSearchView: View {
    @EnvironmentObject private var store: RecentDocumentsStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [SearchResult] = []
    @State private var choosingFolder = false
    @State private var isSearching = false

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 12) {
                Label("Ubicaciones", systemImage: "folder")
                    .font(.headline)
                Text("Archivos recientes")
                    .foregroundStyle(.secondary)
                ForEach(store.searchFolders, id: \.self) { folder in
                    HStack {
                        Image(systemName: "folder.fill")
                        Text(folder.lastPathComponent).lineLimit(1)
                        Spacer()
                        Button { store.removeSearchFolder(folder) } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                    }
                    .help(folder.path)
                }
                Button("Añadir ubicación…", systemImage: "plus") { choosingFolder = true }
                Spacer()
            }
            .padding()
            .navigationSplitViewColumnWidth(min: 180, ideal: 220)
        } detail: {
            Group {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    ContentUnavailableView("Buscar en Markdown", systemImage: "doc.text.magnifyingglass", description: Text("Busca en archivos recientes y en las ubicaciones que autorices."))
                } else if isSearching {
                    ProgressView("Buscando…")
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    List(results) { result in
                        Button { open(result) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Image(systemName: "doc.text")
                                    Text(result.url.lastPathComponent).fontWeight(.medium)
                                    Spacer()
                                    Text("Línea \(result.line)").foregroundStyle(.secondary)
                                }
                                Text(result.excerpt).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                                Text(result.url.deletingLastPathComponent().path).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .searchable(text: $query, placement: .toolbar, prompt: "Texto, título o etiqueta")
            .onSubmit(of: .search) { search() }
            .onChange(of: query) { _, _ in search() }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { dismiss() } }
            }
        }
        .frame(minWidth: 760, minHeight: 520)
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { store.addSearchFolder(url); search() }
        }
    }

    private func search() {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard needle.count >= 2 else { results = []; return }
        isSearching = true
        let roots = store.searchFolders
        let recent = store.documents
        DispatchQueue.global(qos: .userInitiated).async {
            var files = Set(recent)
            let manager = FileManager.default
            for root in roots {
                let accessing = root.startAccessingSecurityScopedResource()
                defer { if accessing { root.stopAccessingSecurityScopedResource() } }
                let keys: [URLResourceKey] = [.isRegularFileKey, .isHiddenKey]
                let enumerator = manager.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while let url = enumerator?.nextObject() as? URL {
                    if ["md", "markdown", "mdown", "mkd"].contains(url.pathExtension.lowercased()) { files.insert(url) }
                }
            }
            var matches: [SearchResult] = []
            for url in files {
                guard let contents = try? String(contentsOf: url, encoding: .utf8) else { continue }
                for (offset, line) in contents.components(separatedBy: .newlines).enumerated() where line.localizedCaseInsensitiveContains(needle) {
                    matches.append(SearchResult(url: url, line: offset + 1, excerpt: line.trimmingCharacters(in: .whitespaces)))
                    if matches.count >= 500 { break }
                }
                if matches.count >= 500 { break }
            }
            let sorted = matches.sorted { $0.url.lastPathComponent.localizedCaseInsensitiveCompare($1.url.lastPathComponent) == .orderedAscending }
            DispatchQueue.main.async { results = sorted; isSearching = false }
        }
    }

    private func open(_ result: SearchResult) {
        NSDocumentController.shared.openDocument(withContentsOf: result.url, display: true) { _, _, error in
            if let error { NSAlert(error: error).runModal() }
        }
    }
}
