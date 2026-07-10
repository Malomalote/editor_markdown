//
//  mdeditorTests.swift
//  mdeditorTests
//
//  Created by Antonio Garcia on 10/07/2026.
//

import Testing
import WebKit
import SwiftUI
@testable import mdeditor

struct mdeditorTests {

    @Test @MainActor func rendersCoreMarkdownBlocks() {
        let markdown = """
        # Título

        - [x] Terminada
        - [ ] Pendiente

        | Nombre | Estado |
        | --- | --- |
        | Prueba | **OK** |
        """
        let html = MarkdownEngine.render(markdown)

        #expect(html.contains("<h1 id=\"heading-0\">Título</h1>"))
        #expect(html.contains("type=\"checkbox\" disabled checked"))
        #expect(html.contains("<table>"))
        #expect(html.contains("<strong>OK</strong>"))
    }

    @Test @MainActor func rendersExtensions() {
        let markdown = """
        > [!NOTE] Importante
        > Contenido

        Texto con ==marca==, $x+y$ y una nota[^1].

        [^1]: Referencia
        """
        let html = MarkdownEngine.render(markdown)

        #expect(html.contains("class=\"callout\""))
        #expect(html.contains("<mark>marca</mark>"))
        #expect(html.contains("class=\"math\""))
        #expect(html.contains("class=\"footnotes\""))
    }

    @Test @MainActor func createsSelfContainedHTML() {
        let html = MarkdownEngine.documentHTML(from: "# Hola", theme: .paper, fontSize: 16)
        #expect(html.contains("<!doctype html>"))
        #expect(html.contains("#ffffff"))
        #expect(html.contains("<h1 id=\"heading-0\">Hola</h1>"))
    }

    @Test @MainActor func webViewDisplaysRenderedText() async throws {
        let webView = WKWebView(frame: .init(x: 0, y: 0, width: 800, height: 600))
        let html = MarkdownEngine.documentHTML(from: "# Visible\n\nContenido renderizado", theme: .system, fontSize: 16)
        webView.loadHTMLString(html, baseURL: nil)

        for _ in 0..<100 where webView.isLoading {
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        let bodyText = try await webView.evaluateJavaScript("document.body.innerText") as? String
        #expect(bodyText?.contains("Visible") == true)
        #expect(bodyText?.contains("Contenido renderizado") == true)
    }

    @Test @MainActor func nativeVisualModePreservesMarkdownStructure() {
        let source = """
        # Título

        Texto con **negrita** y [enlace](https://example.com).

        - Uno
        - Dos

        > Una cita

        ```
        let value = 1
        ```
        """
        let visual = MarkdownAttributedCodec.decode(source)
        let visualText = String(visual.characters)
        let encoded = MarkdownAttributedCodec.encode(visual)

        #expect(visualText.contains("Título\n\nTexto"))
        #expect(visualText.contains("• Uno\n• Dos"))
        #expect(encoded.contains("# Título"))
        #expect(encoded.contains("**negrita**"))
        #expect(encoded.contains("[enlace](https://example.com)"))
        #expect(encoded.contains("- Uno\n- Dos"))
        #expect(encoded.contains("> Una cita"))
        #expect(encoded.contains("```\nlet value = 1\n```"))
        #expect(MarkdownAttributedCodec.headingRange(in: MarkdownAttributedCodec.decode(source), at: 0) != nil)
    }

    @Test @MainActor func visualAttributesSerializeToMarkdown() {
        var bold = MarkdownAttributedCodec.decode("Texto")
        let boldEnd = bold.characters.index(bold.startIndex, offsetBy: 5)
        bold[bold.startIndex..<boldEnd].inlinePresentationIntent = .stronglyEmphasized
        #expect(MarkdownAttributedCodec.encode(bold).contains("**Texto**"))

        var highlighted = MarkdownAttributedCodec.decode("Marca")
        let highlightEnd = highlighted.characters.index(highlighted.startIndex, offsetBy: 5)
        highlighted[highlighted.startIndex..<highlightEnd].backgroundColor = .yellow.opacity(0.45)
        let encoded = MarkdownAttributedCodec.encode(highlighted)
        #expect(encoded.contains("==Marca=="))
        #expect(String(MarkdownAttributedCodec.decode(encoded).characters).contains("==") == false)
    }

    @Test @MainActor func documentHistorySupportsUndoAndRedo() {
        let history = DocumentHistory(initial: "Primera")
        history.record("Segunda")
        #expect(history.canUndo)
        #expect(history.undo() == "Primera")
        history.record("Primera")
        #expect(history.canRedo)
        #expect(history.redo() == "Segunda")
        history.record("Segunda")
        #expect(history.canUndo)
    }

    @Test @MainActor func formattingSelectionExcludesOuterWhitespace() {
        let parts = MarkdownSelectionSanitizer.parts(of: " es ")
        #expect(parts.leading == " ")
        #expect(parts.core == "es")
        #expect(parts.trailing == " ")

        let attributed = AttributedString(" Pepe ")
        let range = attributed.startIndex..<attributed.endIndex
        let trimmed = MarkdownSelectionSanitizer.trimmedRange(in: attributed, range: range)
        #expect(trimmed.map { String(attributed[$0].characters) } == "Pepe")
    }

    @Test @MainActor func appearanceMapsToExpectedColorScheme() {
        #expect(AppSettings.Appearance.system.colorScheme == nil)
        #expect(AppSettings.Appearance.light.colorScheme == .light)
        #expect(AppSettings.Appearance.dark.colorScheme == .dark)
    }

    @Test @MainActor func selectedFontIsIncludedInExportHTML() {
        let html = MarkdownEngine.documentHTML(from: "# Fuente", theme: .paper, fontSize: 22, fontFamily: .serif)
        #expect(html.contains("22.0px"))
        #expect(html.contains("'New York', Georgia, serif"))
    }

    @Test @MainActor func pdfRendererWaitsAndProducesPDFData() async throws {
        let html = MarkdownEngine.documentHTML(from: "# PDF\n\nContenido", theme: .paper, fontSize: 16, fontFamily: .rounded)
        let data = try await ExportService.renderPDFData(from: html)
        #expect(data.count > 100)
        #expect(String(data: data.prefix(4), encoding: .ascii) == "%PDF")
    }

    @Test @MainActor func writesGeneratedPDFToDisk() async throws {
        let html = MarkdownEngine.documentHTML(from: "# Guardado", theme: .paper, fontSize: 16)
        let data = try await ExportService.renderPDFData(from: html)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("pdf")
        defer { try? FileManager.default.removeItem(at: url) }

        try ExportService.writePDFData(data, to: url)

        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect((try Data(contentsOf: url)).starts(with: Data("%PDF".utf8)))
    }

    @Test @MainActor func headingsKeepTheirVisualScale() {
        let attributed = MarkdownAttributedCodec.decode("# Principal\n\n## Secundario\n\nTexto", fontFamily: .system, fontSize: 15)
        let headingRange = MarkdownAttributedCodec.headingRange(in: attributed, at: 0)
        #expect(headingRange != nil)
        if let headingRange {
            #expect(attributed[headingRange].runs[\.font].first?.0 != nil)
        }
    }

}
