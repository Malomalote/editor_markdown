import AppKit
import WebKit
import UniformTypeIdentifiers

@MainActor
enum ExportService {
    private static var activePDFExports: [UUID: PDFExportCoordinator] = [:]

    static func exportHTML(markdown: String, settings: AppSettings, suggestedName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = suggestedName.replacingOccurrences(of: ".md", with: "") + ".html"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let html = MarkdownEngine.documentHTML(from: markdown, theme: settings.theme, fontSize: settings.fontSize, fontFamily: settings.fontFamily, customCSS: settings.customCSS)
        do { try html.write(to: url, atomically: true, encoding: .utf8) }
        catch { present(error) }
    }

    static func exportPDF(markdown: String, settings: AppSettings, suggestedName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsOtherFileTypes = false
        panel.isExtensionHidden = false
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = suggestedName.replacingOccurrences(of: ".md", with: "") + ".pdf"
        guard panel.runModal() == .OK, let selectedURL = panel.url else { return }
        let url = selectedURL.pathExtension.lowercased() == "pdf"
            ? selectedURL
            : selectedURL.appendingPathExtension("pdf")

        let html = MarkdownEngine.documentHTML(from: markdown, theme: settings.theme, fontSize: settings.fontSize, fontFamily: settings.fontFamily, customCSS: settings.customCSS)
        Task {
            do {
                let data = try await renderPDFData(from: html)
                guard String(data: data.prefix(4), encoding: .ascii) == "%PDF" else {
                    throw CocoaError(.fileWriteUnknown)
                }
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                try data.write(to: url, options: .atomic)
                let savedData = try Data(contentsOf: url, options: .mappedIfSafe)
                guard String(data: savedData.prefix(4), encoding: .ascii) == "%PDF" else {
                    throw CocoaError(.fileReadCorruptFile)
                }
            } catch {
                present(error)
            }
        }
    }

    static func renderPDFData(from html: String) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let id = UUID()
            let coordinator = PDFExportCoordinator(html: html) { result in
                activePDFExports[id] = nil
                continuation.resume(with: result)
            }
            activePDFExports[id] = coordinator
            coordinator.start()
        }
    }

    private static func present(_ error: Error) {
        let alert = NSAlert(error: error)
        alert.runModal()
    }
}

@MainActor
private final class PDFExportCoordinator: NSObject, WKNavigationDelegate {
    private let html: String
    private let completion: (Result<Data, Error>) -> Void
    private let webView: WKWebView
    private var completed = false

    init(html: String, completion: @escaping (Result<Data, Error>) -> Void) {
        self.html = html
        self.completion = completion
        self.webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 816, height: 1056))
        super.init()
        webView.navigationDelegate = self
    }

    func start() {
        webView.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.createPDF(configuration: WKPDFConfiguration()) { [weak self] result in
            self?.finish(result)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    private func finish(_ result: Result<Data, Error>) {
        guard !completed else { return }
        completed = true
        completion(result)
    }
}
