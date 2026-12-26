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
    private var storeState = State(initialValue: TranslationStore())
    @AppStorage(AppAppearance.storageKey) private var appearanceRawValue = AppAppearance.system.rawValue
    @AppStorage("autoTranslate") private var autoTranslate = true

    private var store: TranslationStore { storeState.wrappedValue }

    private var appearance: AppAppearance {
        AppAppearance(rawValue: appearanceRawValue) ?? .system
    }

    var body: some Scene {
        MenuBarExtra {
            if store.isPinned {
                PinnedMenuBarCard(store: store, appearance: appearance)
                    .preferredColorScheme(appearance.colorScheme)
            } else {
                TranslatorPanel(store: store, appearance: appearance, isPinnedWindow: false)
                    .preferredColorScheme(appearance.colorScheme)
            }
        } label: {
            MenuBarIcon()
        }
        .menuBarExtraStyle(.window)
        .commands {
            translationCommands
        }

        Window("双译", id: TranslatorWindowID.pinned) {
            if store.isPinned {
                TranslatorPanel(store: store, appearance: appearance, isPinnedWindow: true)
                    .preferredColorScheme(appearance.colorScheme)
            } else {
                Color.clear
                    .frame(width: 1, height: 1)
            }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultSize(width: 620, height: 495)
        .restorationBehavior(.disabled)

        Settings {
            PreferencesView(store: store)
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

            Button("粘贴并翻译") {
                store.pasteFromClipboard(autoTranslate: autoTranslate)
            }
            .keyboardShortcut("v", modifiers: [.command, .shift])

            Button("合并原文换行") {
                store.mergeSourceLineBreaks(autoTranslate: autoTranslate)
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .disabled(!store.sourceText.hasCollapsibleLineBreaks)

            Button("交换语言") {
                store.swapLanguages(autoTranslate: autoTranslate)
            }
            .keyboardShortcut("x", modifiers: [.command, .shift])

            Divider()

            Button("复制译文") {
                store.copyTranslation()
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(!store.hasAnyTranslation)
        }
    }
}

private struct PinnedMenuBarCard: View {
    @Bindable var store: TranslationStore
    let appearance: AppAppearance
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    private var theme: DuoyiTheme { DuoyiTheme(colorScheme: colorScheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "pin.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 28, height: 28)
                    .glassEffect(.regular.tint(theme.brandAccent), in: .circle)

                VStack(alignment: .leading, spacing: 2) {
                    Text("双译已置顶悬浮显示")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("切换其他应用时不自动收起")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

            GlassEffectContainer(spacing: 8) {
                VStack(spacing: 8) {
                    Button {
                        let menuBarWindow = NSApp.keyWindow
                        openWindow(id: TranslatorWindowID.pinned)
                        NSApp.activate(ignoringOtherApps: true)
                        menuBarWindow?.orderOut(nil)
                    } label: {
                        Label("激活置顶悬浮窗", systemImage: "macwindow.on.rectangle")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 24)
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .tint(theme.brandAccent)

                    Button {
                        store.isPinned = false
                        dismissWindow(id: TranslatorWindowID.pinned)
                    } label: {
                        Label("取消置顶，回到菜单栏", systemImage: "pin.slash")
                            .font(.system(size: 12, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .frame(height: 24)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                }
            }

            HStack {
                SettingsLink {
                    Label("偏好设置…", systemImage: "gearshape")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                Spacer()

                Button(role: .destructive) {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Label("退出双译", systemImage: "power")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
        }
        .padding(16)
        .frame(width: 284)
        .background {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                theme.windowAmbientWash
            }
        }
        .background {
            WindowAppearanceSynchronizer(appearance: appearance)
                .allowsHitTesting(false)
        }
    }
}
