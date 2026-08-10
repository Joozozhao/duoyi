import SwiftUI

struct PreferencesView: View {
    @AppStorage("autoTranslate") private var autoTranslate = true
    @AppStorage(AppAppearance.storageKey) private var appearanceRawValue = AppAppearance.system.rawValue
    @Environment(\.scenePhase) private var scenePhase
    @State private var loginItem = LoginItemManager()

    var body: some View {
        Form {
            Section("翻译") {
                Toggle("输入后自动翻译", isOn: $autoTranslate)
                Text("关闭后，可按 Command-Return 或点击“翻译”。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("外观") {
                Picker("界面外观", selection: $appearanceRawValue) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.title)
                            .tag(appearance.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                Text("此设置会同时应用到菜单栏翻译面板和设置窗口。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("启动") {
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
                }

                if let errorMessage = loginItem.errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("系统语言包") {
                Text("双译使用 macOS 系统翻译。首次中英文翻译时，系统可能要求下载语言包；文本不会发送到第三方翻译服务。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("快捷键") {
                LabeledContent("立即翻译", value: "Command-Return")
                LabeledContent("交换语言", value: "Command-Shift-X")
                LabeledContent("复制译文", value: "Command-Shift-C")
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .frame(width: 460)
        .onAppear {
            loginItem.refresh()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                loginItem.refresh()
            }
        }
    }
}
