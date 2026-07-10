//
//  mdeditorApp.swift
//  mdeditor
//
//  Created by Antonio Garcia on 10/07/2026.
//

import SwiftUI

@main
struct mdeditorApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var recents = RecentDocumentsStore()

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { configuration in
            EditorShell(
                document: configuration.$document,
                fileURL: configuration.fileURL
            )
            .environmentObject(settings)
            .environmentObject(recents)
            .environment(\.locale, Locale(identifier: "es_ES"))
        }
        .commands {
            MarkdownCommands()
        }

        Settings {
            SettingsView()
                .environmentObject(settings)
                .environment(\.locale, Locale(identifier: "es_ES"))
                .frame(width: 620, height: 460)
        }
    }
}
