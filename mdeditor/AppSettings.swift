import AppKit
import SwiftUI
import Combine

@MainActor
final class AppSettings: ObservableObject {
    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var label: String {
            switch self { case .system: "Automática"; case .light: "Clara"; case .dark: "Oscura" }
        }
        var icon: String {
            switch self { case .system: "circle.lefthalf.filled"; case .light: "sun.max"; case .dark: "moon" }
        }
        var colorScheme: ColorScheme? {
            switch self { case .system: nil; case .light: .light; case .dark: .dark }
        }
    }

    enum Theme: String, CaseIterable, Identifiable {
        case system, paper, midnight, sepia
        var id: String { rawValue }
        var label: String {
            switch self {
            case .system: "Sistema"
            case .paper: "Papel"
            case .midnight: "Medianoche"
            case .sepia: "Sepia"
            }
        }
    }

    enum FontFamily: String, CaseIterable, Identifiable {
        case system, serif, rounded, monospaced, humanist
        var id: String { rawValue }
        var label: String {
            switch self {
            case .system: "Sistema"
            case .serif: "Serif"
            case .rounded: "Redondeada"
            case .monospaced: "Monoespaciada"
            case .humanist: "Humanista"
            }
        }
        var cssStack: String {
            switch self {
            case .system: "-apple-system, BlinkMacSystemFont, 'SF Pro Text', sans-serif"
            case .serif: "'New York', Georgia, serif"
            case .rounded: "'SF Pro Rounded', -apple-system, sans-serif"
            case .monospaced: "'SFMono-Regular', Menlo, monospace"
            case .humanist: "'Avenir Next', Avenir, sans-serif"
            }
        }
        func swiftUIFont(size: Double, weight: Font.Weight = .regular) -> Font {
            switch self {
            case .system: .system(size: size, weight: weight)
            case .serif: .system(size: size, weight: weight, design: .serif)
            case .rounded: .system(size: size, weight: weight, design: .rounded)
            case .monospaced: .system(size: size, weight: weight, design: .monospaced)
            case .humanist: .custom("Avenir Next", size: size).weight(weight)
            }
        }
        func nsFont(size: Double, weight: NSFont.Weight = .regular) -> NSFont {
            let base: NSFont
            switch self {
            case .system: base = .systemFont(ofSize: size, weight: weight)
            case .serif: base = NSFont(name: "NewYork-Regular", size: size) ?? NSFont(name: "Georgia", size: size) ?? .systemFont(ofSize: size)
            case .rounded:
                let descriptor = NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign(.rounded)
                base = descriptor.flatMap { NSFont(descriptor: $0, size: size) } ?? .systemFont(ofSize: size, weight: weight)
            case .monospaced: base = .monospacedSystemFont(ofSize: size, weight: weight)
            case .humanist: base = NSFont(name: "Avenir Next", size: size) ?? .systemFont(ofSize: size)
            }
            guard weight >= .semibold else { return base }
            return NSFontManager.shared.convert(base, toHaveTrait: .boldFontMask)
        }
    }

    @Published var theme: Theme { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    @Published var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    @Published var fontFamily: FontFamily { didSet { defaults.set(fontFamily.rawValue, forKey: "fontFamily") } }
    @Published var fontSize: Double { didSet { defaults.set(fontSize, forKey: "fontSize") } }
    @Published var editorWidth: Double { didSet { defaults.set(editorWidth, forKey: "editorWidth") } }
    @Published var typewriterMode: Bool { didSet { defaults.set(typewriterMode, forKey: "typewriterMode") } }
    @Published var customCSS: String { didSet { defaults.set(customCSS, forKey: "customCSS") } }
    @Published var pdfPaper: String { didSet { defaults.set(pdfPaper, forKey: "pdfPaper") } }
    @Published var pdfMargin: Double { didSet { defaults.set(pdfMargin, forKey: "pdfMargin") } }
    @Published var pdfPageNumbers: Bool { didSet { defaults.set(pdfPageNumbers, forKey: "pdfPageNumbers") } }

    private let defaults = UserDefaults.standard

    init() {
        theme = Theme(rawValue: defaults.string(forKey: "theme") ?? "system") ?? .system
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "system") ?? .system
        fontFamily = FontFamily(rawValue: defaults.string(forKey: "fontFamily") ?? "system") ?? .system
        let savedSize = defaults.double(forKey: "fontSize")
        fontSize = savedSize == 0 ? 15 : savedSize
        let savedWidth = defaults.double(forKey: "editorWidth")
        editorWidth = savedWidth == 0 ? 760 : savedWidth
        typewriterMode = defaults.bool(forKey: "typewriterMode")
        customCSS = defaults.string(forKey: "customCSS") ?? ""
        pdfPaper = defaults.string(forKey: "pdfPaper") ?? "A4"
        let storedMargin = defaults.double(forKey: "pdfMargin")
        pdfMargin = storedMargin == 0 ? 18 : storedMargin
        pdfPageNumbers = defaults.object(forKey: "pdfPageNumbers") as? Bool ?? true
    }
}

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        TabView {
            Form {
                Picker("Apariencia", selection: $settings.appearance) {
                    ForEach(AppSettings.Appearance.allCases) { appearance in
                        Label(appearance.label, systemImage: appearance.icon).tag(appearance)
                    }
                }
                Picker("Tema", selection: $settings.theme) {
                    ForEach(AppSettings.Theme.allCases) { theme in
                        Text(theme.label).tag(theme)
                    }
                }
                Picker("Tipografía", selection: $settings.fontFamily) {
                    ForEach(AppSettings.FontFamily.allCases) { family in
                        Text(family.label).tag(family)
                    }
                }
                HStack {
                    Text("Tamaño del texto")
                    Slider(value: $settings.fontSize, in: 10...48, step: 1)
                    Text("\(Int(settings.fontSize)) pt").monospacedDigit().frame(width: 44)
                }
                Toggle("Modo máquina de escribir", isOn: $settings.typewriterMode)
            }
            .formStyle(.grouped)
            .padding()
            .tabItem { Label("General", systemImage: "gearshape") }

            Form {
                Picker("Papel", selection: $settings.pdfPaper) {
                    Text("A4").tag("A4")
                    Text("Carta").tag("Letter")
                }
                HStack {
                    Text("Márgenes")
                    Slider(value: $settings.pdfMargin, in: 8...35, step: 1)
                    Text("\(Int(settings.pdfMargin)) mm").monospacedDigit().frame(width: 55)
                }
                Toggle("Numerar páginas", isOn: $settings.pdfPageNumbers)
            }
            .formStyle(.grouped)
            .padding()
            .tabItem { Label("PDF", systemImage: "doc.richtext") }

            Form {
                VStack(alignment: .leading) {
                    Text("CSS personalizado para lectura y exportación")
                    TextEditor(text: $settings.customCSS)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 220)
                        .border(.quaternary)
                }
            }
            .formStyle(.grouped)
            .padding()
            .tabItem { Label("Avanzado", systemImage: "slider.horizontal.3") }
        }
        .frame(minWidth: 560, minHeight: 380)
        .preferredColorScheme(settings.appearance.colorScheme)
    }
}
