import AppKit
import SwiftUI

struct PreferencesView: View {
    @Bindable var store: TranslationStore
    @AppStorage("autoTranslate") private var autoTranslate = true
    @AppStorage(TranslationEngine.storageKey) private var engineRawValue = TranslationEngine.local.rawValue
    @AppStorage(TranslationEngine.googleAPIKeyStorageKey) private var googleAPIKey = ""
    @AppStorage(TranslationEngine.showPhoneticsStorageKey) private var showPhonetics = true
    @AppStorage(TranslationEngine.showAlternativesStorageKey) private var showAlternatives = true
    @AppStorage(SpeechAccent.storageKey) private var speechAccentRawValue = SpeechAccent.us.rawValue
    @AppStorage(SpeechVoiceSource.storageKey) private var speechVoiceSourceRawValue = SpeechVoiceSource.onlineFirst.rawValue
    @AppStorage(AppAppearance.storageKey) private var appearanceRawValue = AppAppearance.system.rawValue
    @Environment(\.scenePhase) private var scenePhase
    private var loginItemState = State(initialValue: LoginItemManager())

    private var loginItem: LoginItemManager { loginItemState.wrappedValue }

    private var selectedEngine: TranslationEngine {
        TranslationEngine(rawValue: engineRawValue) ?? .local
    }

    private var selectedVoiceSource: SpeechVoiceSource {
        SpeechVoiceSource(rawValue: speechVoiceSourceRawValue) ?? .onlineFirst
    }

    var body: some View {
        Form {
            Section {
                Picker("翻译方式", selection: $engineRawValue) {
                    ForEach(TranslationEngine.allCases) { engine in
                        Text(engine.title)
                            .tag(engine.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                Text(selectedEngine.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if selectedEngine.usesGoogle {
                    SecureField("Google Cloud API Key（可选）", text: $googleAPIKey)
                    Text("留空时默认使用在线 Google 翻译；填写官方 API Key 后将改用 Google Cloud Translation v2 接口。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Label("翻译引擎", systemImage: "globe")
            }

            Section {
                Toggle("输入后自动翻译", isOn: $autoTranslate)
                Text("关闭后，可按 Command-Return 或点击“翻译”。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("显示音标与拼音", isOn: $showPhonetics)
                Text("短词句显示国际音标与中文拼音；英文长段落自动挑选并标记重点词汇音标，支持朗读与复制。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("显示更多译法与词典释义", isOn: $showAlternatives)
                Text("使用 Google 翻译或双引擎对照时，一并展示备选译法与多词性词典释义。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Label("翻译与显示", systemImage: "character.book.closed")
            }

            Section {
                Picker("英文口音", selection: $speechAccentRawValue) {
                    ForEach(SpeechAccent.allCases) { accent in
                        Text(accent.title)
                            .tag(accent.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                Picker("语音来源", selection: $speechVoiceSourceRawValue) {
                    ForEach(SpeechVoiceSource.allCases) { source in
                        Text(source.title)
                            .tag(source.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                Text(selectedVoiceSource.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Label("语音朗读", systemImage: "waveform")
            }

            Section {
                Picker("界面外观", selection: $appearanceRawValue) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.title)
                            .tag(appearance.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                Text("此设置会同时应用到菜单栏翻译面板、置顶悬浮窗和设置窗口。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Label("外观", systemImage: "sparkles.rectangle.stack")
            }

            Section {
                Toggle(
                    "登录时自动启动双译",
                    isOn: Binding(
                        get: { loginItem.isRequested },
                        set: { loginItem.setLaunchAtLogin($0) }
                    )
                )
                .disabled(loginItem.isUpdating)

                Text(loginItem.statusMessage)
                    .font(.caption)
                    .foregroundStyle(loginItem.requiresApproval ? .orange : .secondary)

                if loginItem.requiresApproval {
                    Button("打开“登录项”设置") {
                        loginItem.openLoginItemsSettings()
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                }

                if let errorMessage = loginItem.errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                Label("启动", systemImage: "power.circle")
            }

            Section {
                LabeledContent("立即翻译") { KeyCapBadge(keys: "⌘ ↩") }
                LabeledContent("粘贴并翻译") { KeyCapBadge(keys: "⇧ ⌘ V") }
                LabeledContent("合并原文换行") { KeyCapBadge(keys: "⇧ ⌘ M") }
                LabeledContent("复制选中／译文") { KeyCapBadge(keys: "⌘ C") }
                LabeledContent("复制全文译文") { KeyCapBadge(keys: "⇧ ⌘ C") }
                LabeledContent("交换语言") { KeyCapBadge(keys: "⇧ ⌘ X") }
                LabeledContent("收起菜单栏面板") { KeyCapBadge(keys: "Esc") }
            } header: {
                Label("快捷键与操作", systemImage: "command")
            }

            Section {
                GlassEffectContainer(spacing: 8) {
                    HStack {
                        Button("清空最近翻译记录（\(store.recentHistory.count)）") {
                            store.clearHistory()
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .disabled(store.recentHistory.isEmpty)

                        Spacer()

                        Button("退出双译", role: .destructive) {
                            NSApplication.shared.terminate(nil)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                    }
                }
            } header: {
                Label("数据与应用", systemImage: "externaldrive")
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .frame(width: 510)
        .onAppear {
            NSApp.activate(ignoringOtherApps: true)
            loginItem.refresh()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                loginItem.refresh()
            }
        }
    }
}
