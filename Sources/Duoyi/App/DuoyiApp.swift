import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

@main
struct DuoyiApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = TranslationStore()
    @AppStorage(AppAppearance.storageKey) private var appearanceRawValue = AppAppearance.system.rawValue

    private var appearance: AppAppearance {
        AppAppearance(rawValue: appearanceRawValue) ?? .system
    }

    var body: some Scene {
        MenuBarExtra {
            TranslatorPanel(store: store, appearance: appearance)
                .preferredColorScheme(appearance.colorScheme)
        } label: {
            MenuBarIcon()
        }
        .menuBarExtraStyle(.window)
        .commands {
            translationCommands
        }

        Settings {
            PreferencesView()
                .preferredColorScheme(appearance.colorScheme)
        }
    }

    @CommandsBuilder
    private var translationCommands: some Commands {
        CommandMenu("翻译") {
            Button("立即翻译") {
                store.submitTranslation()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!store.hasInput)

            Button("交换语言") {
                store.swapLanguages()
            }
            .keyboardShortcut("x", modifiers: [.command, .shift])

            Divider()

            Button("复制译文") {
                store.copyTranslation()
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(store.translatedText.isEmpty)
        }
    }
}
