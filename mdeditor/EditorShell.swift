import SwiftUI

struct EditorShell: View {
    enum Mode: String, CaseIterable, Identifiable {
        case markdown, split, visual, preview
        var id: String { rawValue }
        var label: String {
            switch self { case .markdown: "Markdown"; case .split: "Dividida"; case .visual: "Visual"; case .preview: "Lectura" }
        }
        var icon: String {
            switch self { case .markdown: "chevron.left.forwardslash.chevron.right"; case .split: "rectangle.split.2x1"; case .visual: "textformat"; case .preview: "eye" }
        }
        var help: String {
            switch self {
            case .markdown: "Editar el código Markdown"
            case .split: "Editar Markdown y ver el resultado al mismo tiempo"
            case .visual: "Editar el documento con formato visual"
            case .preview: "Ver el resultado final sin editar"
            }
        }
    }

    @Binding var document: MarkdownDocument
    let fileURL: URL?
    @StateObject private var history: DocumentHistory
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var recents: RecentDocumentsStore
    @State private var mode: Mode = .markdown
    @State private var focusMode = false
    @State private var showSearch = false
    @State private var showOutline = true
    @State private var showWorkspace = false
    @State private var showDocumentSearch = false

    init(document: Binding<MarkdownDocument>, fileURL: URL?) {
        _document = document
        self.fileURL = fileURL
        let key = fileURL.map { Data($0.standardizedFileURL.path.utf8).base64EncodedString() }
        _history = StateObject(wrappedValue: DocumentHistory(initial: document.wrappedValue.text, persistenceKey: key))
    }

    private var words: Int { document.text.split { $0.isWhitespace || $0.isNewline }.count }
    private var characters: Int { document.text.count }
    private var paragraphs: Int { document.text.components(separatedBy: "\n\n").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count }
    private var readingMinutes: Int { max(1, Int(ceil(Double(words) / 220.0))) }
    private var title: String { fileURL?.lastPathComponent ?? "Sin título.md" }
    private var headings: [(Int, String)] {
        document.text.components(separatedBy: .newlines).compactMap { line in
            guard let match = line.firstMatch(of: /^(#{1,6})\s+(.+)$/) else { return nil }
            return (match.1.count, String(match.2))
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            if showOutline && !focusMode && (showWorkspace || !headings.isEmpty) {
                Group {
                    if showWorkspace { WorkspaceView().environmentObject(recents).padding(12).frame(width: 280) }
                    else { outline }
                }
                Divider()
            }
            VStack(spacing: 0) {
                editor
                Divider()
                statusBar
            }
        }
        .frame(minWidth: 720, minHeight: 520)
        .navigationTitle("")
        .toolbar { toolbar }
        .preferredColorScheme(settings.appearance.colorScheme)
        .toolbarColorScheme(settings.appearance.colorScheme, for: .windowToolbar)
        .sheet(isPresented: $showSearch) {
            GlobalSearchView().environmentObject(recents)
        }
        .sheet(isPresented: $showDocumentSearch) {
            DocumentSearchView(text: $document.text)
        }
        .onAppear { recents.remember(fileURL) }
        .onChange(of: fileURL) { _, newValue in recents.remember(newValue) }
        .onChange(of: document.text) { _, newValue in history.record(newValue) }
        .onReceive(NotificationCenter.default.publisher(for: .showGlobalSearch)) { _ in showSearch = true }
        .onReceive(NotificationCenter.default.publisher(for: .toggleFocusMode)) { _ in focusMode.toggle() }
        .onReceive(NotificationCenter.default.publisher(for: .exportHTML)) { _ in ExportService.exportHTML(markdown: document.text, settings: settings, suggestedName: title) }
        .onReceive(NotificationCenter.default.publisher(for: .exportPDF)) { _ in ExportService.exportPDF(markdown: document.text, settings: settings, suggestedName: title) }
        .onReceive(NotificationCenter.default.publisher(for: .documentUndo)) { _ in undo() }
        .onReceive(NotificationCenter.default.publisher(for: .documentRedo)) { _ in redo() }
        .onReceive(NotificationCenter.default.publisher(for: .showDocumentSearch)) { _ in showDocumentSearch = true }
        .onReceive(NotificationCenter.default.publisher(for: .toggleSplitView)) { _ in mode = mode == .split ? .markdown : .split }
    }

    @ViewBuilder private var editor: some View {
        switch mode {
        case .markdown:
            MarkdownTextEditor(text: $document.text, fontSize: settings.fontSize, fontFamily: settings.fontFamily, focusMode: focusMode, typewriterMode: settings.typewriterMode)
                .frame(maxWidth: focusMode ? settings.editorWidth : .infinity, maxHeight: .infinity)
        case .split:
            HSplitView {
                MarkdownTextEditor(text: $document.text, fontSize: settings.fontSize, fontFamily: settings.fontFamily, focusMode: false, typewriterMode: settings.typewriterMode)
                    .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                NativeMarkdownView(markdown: $document.text, editable: false, fontSize: settings.fontSize, fontFamily: settings.fontFamily)
                    .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
            }
        case .visual:
            NativeMarkdownView(markdown: $document.text, editable: true, fontSize: settings.fontSize, fontFamily: settings.fontFamily)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .preview:
            NativeMarkdownView(markdown: $document.text, editable: false, fontSize: settings.fontSize, fontFamily: settings.fontFamily)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var outline: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label("Esquema", systemImage: "list.bullet.indent")
                .font(.system(size: 15, weight: .semibold))
                .padding(.bottom, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(headings.enumerated()), id: \.offset) { index, heading in
                        Button {
                            NotificationCenter.default.post(name: .navigateToHeading, object: index)
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(heading.0 <= 2 ? Color.accentColor : Color.secondary.opacity(0.7))
                                    .frame(width: heading.0 <= 2 ? 6 : 4, height: heading.0 <= 2 ? 6 : 4)
                                Text(heading.1)
                                    .font(.system(size: 15, weight: heading.0 <= 2 ? .medium : .regular))
                                    .foregroundStyle(heading.0 > 2 ? .secondary : .primary)
                                    .lineLimit(2)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                            .padding(.vertical, 2)
                            .padding(.leading, CGFloat(heading.0 - 1) * 9)
                        }
                        .buttonStyle(.plain)
                        .help("Ir a \(heading.1)")
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .frame(width: 250)
    }

    private var statusBar: some View {
        HStack(spacing: 16) {
            Label("Guardado automático", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
            Spacer()
            Text("\(words) palabras")
            Text("\(characters) caracteres")
            Text("\(paragraphs) párrafos")
            Text("\(readingMinutes) min de lectura")
            Text("UTF-8")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: focusMode ? 0 : 27)
        .opacity(focusMode ? 0 : 1)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            if !focusMode {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("Documento Markdown")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(width: 130, alignment: .leading)
                Button { showOutline.toggle() } label: { Image(systemName: "sidebar.left") }.help("Mostrar esquema")
                Button {
                    showWorkspace.toggle()
                    showOutline = true
                } label: { Image(systemName: showWorkspace ? "list.bullet.indent" : "folder") }
                    .help(showWorkspace ? "Mostrar esquema" : "Mostrar espacio de trabajo")
                Button { showDocumentSearch = true } label: { Image(systemName: "text.magnifyingglass") }.help("Buscar y reemplazar en este documento")
                Button { showSearch = true } label: { Image(systemName: "doc.text.magnifyingglass") }.help("Búsqueda global")
                Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!history.canUndo)
                    .help("Deshacer la última modificación")
                Button { redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .disabled(!history.canRedo)
                    .help("Rehacer la última modificación deshecha")
            }
        }
        ToolbarItem(placement: .principal) {
            HStack(spacing: 2) {
                ForEach(Mode.allCases) { option in
                    Button {
                        mode = option
                    } label: {
                        Group {
                            if option == .visual {
                                Text("Aa").font(.system(size: 15, weight: .medium))
                            } else {
                                Image(systemName: option.icon).font(.system(size: 15, weight: .medium))
                            }
                        }
                        .frame(width: 34, height: 25)
                        .background(mode == option ? Color.primary.opacity(0.11) : Color.clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .contentShape(Capsule())
                    .help(Text(option.help))
                    .accessibilityLabel(option.label)
                }
            }
            .padding(4)
            .background(.thinMaterial, in: Capsule())
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if mode != .preview && !focusMode {
                Menu { formattingMenu } label: { Image(systemName: "textformat") }.help("Formato")
            }
            Menu {
                ForEach(AppSettings.Appearance.allCases) { appearance in
                    Button {
                        settings.appearance = appearance
                    } label: {
                        Label(appearance.label, systemImage: settings.appearance == appearance ? "checkmark" : appearance.icon)
                    }
                }
            } label: {
                Image(systemName: settings.appearance.icon)
            }
            .help("Cambiar apariencia: automática, clara u oscura")
            Menu {
                Button("Aumentar tamaño") { settings.fontSize = min(48, settings.fontSize + 1) }
                    .keyboardShortcut("+", modifiers: .command)
                Button("Reducir tamaño") { settings.fontSize = max(10, settings.fontSize - 1) }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Restablecer a 15 pt") { settings.fontSize = 15 }
                Divider()
                ForEach(AppSettings.FontFamily.allCases) { family in
                    Button {
                        settings.fontFamily = family
                    } label: {
                        Label(family.label, systemImage: settings.fontFamily == family ? "checkmark" : "textformat")
                    }
                }
            } label: {
                Image(systemName: "textformat.size")
            }
            .help("Tipografía y tamaño actual: \(settings.fontFamily.label), \(Int(settings.fontSize)) pt")
            Menu {
                Button("Exportar HTML…") { ExportService.exportHTML(markdown: document.text, settings: settings, suggestedName: title) }
                Button("Exportar PDF…") { ExportService.exportPDF(markdown: document.text, settings: settings, suggestedName: title) }
            } label: { Image(systemName: "square.and.arrow.up") }
            Button { focusMode.toggle() } label: { Image(systemName: focusMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") }.help("Modo concentración")
        }
    }

    @ViewBuilder private var formattingMenu: some View {
        Button("Negrita") { format(.bold) }
        Button("Cursiva") { format(.italic) }
        Button("Tachado") { format(.strike) }
        Button("Resaltado") { format(.highlight) }
        Divider()
        Button("Título") { format(.heading) }
        Button("Enlace") { format(.link) }
        Button("Lista") { format(.bulletList) }
        Button("Lista numerada") { format(.numberedList) }
        Button("Tarea") { format(.task) }
        Button("Cita") { format(.quote) }
        Button("Código") { format(.inlineCode) }
        Button("Bloque de código") { format(.codeBlock) }
        Button("Tabla") { format(.table) }
        Button("Nota al pie") { format(.footnote) }
    }

    private func format(_ action: MarkdownAction) {
        NotificationCenter.default.post(name: .markdownFormat, object: action.rawValue)
    }

    private func undo() {
        if let previous = history.undo() { document.text = previous }
    }

    private func redo() {
        if let next = history.redo() { document.text = next }
    }
}
