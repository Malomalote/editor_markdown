import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DocumentSearchView: View {
    @Binding var text: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var replacement = ""
    @State private var caseSensitive = false

    private var options: String.CompareOptions { caseSensitive ? [] : [.caseInsensitive] }
    private var matches: Int {
        guard !query.isEmpty else { return 0 }
        var count = 0
        var remainder = text.startIndex..<text.endIndex
        while let range = text.range(of: query, options: options, range: remainder) {
            count += 1
            remainder = range.upperBound..<text.endIndex
        }
        return count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Buscar y reemplazar").font(.title2.bold())
                Spacer()
                Text("\(matches) coincidencias").foregroundStyle(.secondary)
            }
            TextField("Buscar", text: $query).textFieldStyle(.roundedBorder)
            TextField("Reemplazar por", text: $replacement).textFieldStyle(.roundedBorder)
            Toggle("Distinguir mayúsculas y minúsculas", isOn: $caseSensitive)
            HStack {
                Button("Cerrar") { dismiss() }
                Spacer()
                Button("Reemplazar siguiente") { replaceNext() }.disabled(matches == 0)
                Button("Reemplazar todo") { replaceAll() }.disabled(matches == 0).buttonStyle(.borderedProminent)
            }
        }
        .padding(22)
        .frame(width: 460)
    }

    private func replaceNext() {
        guard let range = text.range(of: query, options: options) else { return }
        text.replaceSubrange(range, with: replacement)
    }

    private func replaceAll() {
        text = text.replacingOccurrences(of: query, with: replacement, options: options)
    }
}

struct WorkspaceView: View {
    @EnvironmentObject private var recents: RecentDocumentsStore
    @State private var choosingFolder = false

    private var files: [URL] {
        var result: [URL] = []
        for root in recents.searchFolders {
            guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in enumerator where ["md", "markdown"].contains(url.pathExtension.lowercased()) {
                result.append(url)
            }
        }
        return result.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Espacio de trabajo", systemImage: "folder")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button { choosingFolder = true } label: { Image(systemName: "folder.badge.plus") }
                    .buttonStyle(.plain).help("Añadir carpeta")
            }
            if files.isEmpty {
                ContentUnavailableView("Sin documentos", systemImage: "doc.text", description: Text("Añade una carpeta con archivos Markdown."))
            } else {
                List(files, id: \.self) { url in
                    Button { NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in } } label: {
                        Label(url.lastPathComponent, systemImage: "doc.text").lineLimit(1)
                    }.buttonStyle(.plain).help(url.path)
                }.listStyle(.sidebar)
            }
        }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { recents.addSearchFolder(url) }
        }
    }
}
