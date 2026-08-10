# 双译

一个原生 macOS 菜单栏中英互译器。点击菜单栏的气泡图标即可展开双栏翻译面板。

## 已实现

- 中文与英文双向翻译，默认按输入内容在中英文间自动判断方向
- 使用 Apple Translation 框架，不需要 API Key，也不把文本交给第三方翻译服务
- 首次使用时由 macOS 请求下载所需语言包
- 输入后 350ms 自动翻译；也可按 Command-Return 手动翻译
- 交换语言、复制、朗读、分享、清空和独立设置窗口
- 设置中可选择跟随系统／浅色／深色，并可配置登录此 Mac 后自动启动
- 菜单栏使用原生模板图标，会在浅色／深色菜单栏中自动保持清晰对比

## 运行

要求 macOS 15 或更新版本。

    ./script/build_and_run.sh

也可以在 Codex 的 Run 按钮中启动。可运行的构建产物在 `~/Applications/Duoyi.app`；项目目录还会生成 `dist/Duoyi.app`（指向运行版的别名）和可传递的 `dist/Duoyi.app.zip`。登录时启动应继续使用 Applications 中的版本。
