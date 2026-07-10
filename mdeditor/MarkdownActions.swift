import SwiftUI

enum MarkdownAction: String {
    case bold, italic, strike, highlight, link, heading, bulletList, numberedList
    case task, quote, inlineCode, codeBlock, table, footnote

    var trimsOuterWhitespace: Bool {
        switch self {
        case .bold, .italic, .strike, .highlight, .link, .inlineCode: true
        default: false
        }
    }
}

extension Notification.Name {
    static let markdownFormat = Notification.Name("markdownFormat")
    static let showGlobalSearch = Notification.Name("showGlobalSearch")
    static let exportHTML = Notification.Name("exportHTML")
    static let exportPDF = Notification.Name("exportPDF")
    static let toggleFocusMode = Notification.Name("toggleFocusMode")
    static let navigateToHeading = Notification.Name("navigateToHeading")
    static let documentUndo = Notification.Name("documentUndo")
    static let documentRedo = Notification.Name("documentRedo")
    static let showDocumentSearch = Notification.Name("showDocumentSearch")
    static let toggleSplitView = Notification.Name("toggleSplitView")
}

struct MarkdownCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Deshacer") {
                NotificationCenter.default.post(name: .documentUndo, object: nil)
            }
            .keyboardShortcut("z")
            Button("Rehacer") {
                NotificationCenter.default.post(name: .documentRedo, object: nil)
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textFormatting) {
            Button("Buscar y reemplazar…") {
                NotificationCenter.default.post(name: .showDocumentSearch, object: nil)
            }
            .keyboardShortcut("f")
            Button("Negrita") { format(.bold) }.keyboardShortcut("b")
            Button("Cursiva") { format(.italic) }.keyboardShortcut("i")
            Button("Enlace") { format(.link) }.keyboardShortcut("k")
            Divider()
            Button("Buscar en documentos…") {
                NotificationCenter.default.post(name: .showGlobalSearch, object: nil)
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
        }
        CommandMenu("Markdown") {
            Button("Título") { format(.heading) }
            Button("Lista") { format(.bulletList) }
            Button("Lista numerada") { format(.numberedList) }
            Button("Tarea") { format(.task) }
            Button("Cita") { format(.quote) }
            Button("Código") { format(.inlineCode) }
            Button("Bloque de código") { format(.codeBlock) }
            Button("Tabla") { format(.table) }
            Button("Nota al pie") { format(.footnote) }
        }
        CommandGroup(after: .saveItem) {
            Divider()
            Button("Exportar como HTML…") {
                NotificationCenter.default.post(name: .exportHTML, object: nil)
            }
            Button("Exportar como PDF…") {
                NotificationCenter.default.post(name: .exportPDF, object: nil)
            }
        }
        CommandMenu("Vista") {
            Button("Vista dividida") {
                NotificationCenter.default.post(name: .toggleSplitView, object: nil)
            }
            .keyboardShortcut("\\", modifiers: [.command])
            Button("Modo concentración") {
                NotificationCenter.default.post(name: .toggleFocusMode, object: nil)
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
        }
    }

    private func format(_ action: MarkdownAction) {
        NotificationCenter.default.post(name: .markdownFormat, object: action.rawValue)
    }
}
