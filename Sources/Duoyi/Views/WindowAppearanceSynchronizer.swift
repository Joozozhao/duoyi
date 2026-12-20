import AppKit
import SwiftUI

struct WindowAppearanceSynchronizer: NSViewRepresentable {
    let appearance: AppAppearance
    let isPinnedWindow: Bool
    let initialFrameProvider: (() -> NSRect?)?
    let onWindowWillClose: (() -> Void)?

    init(
        appearance: AppAppearance,
        isPinnedWindow: Bool = false,
        initialFrameProvider: (() -> NSRect?)? = nil,
        onWindowWillClose: (() -> Void)? = nil
    ) {
        self.appearance = appearance
        self.isPinnedWindow = isPinnedWindow
        self.initialFrameProvider = initialFrameProvider
        self.onWindowWillClose = onWindowWillClose
    }

    func makeNSView(context: Context) -> AppearanceSyncView {
        AppearanceSyncView(
            appearance: appearance,
            isPinnedWindow: isPinnedWindow,
            initialFrameProvider: initialFrameProvider,
            onWindowWillClose: onWindowWillClose
        )
    }

    func updateNSView(_ view: AppearanceSyncView, context: Context) {
        view.appearancePreference = appearance
        view.isPinnedWindow = isPinnedWindow
        view.initialFrameProvider = initialFrameProvider
        view.onWindowWillClose = onWindowWillClose
    }
}

@MainActor
final class AppearanceSyncView: NSView {
    var appearancePreference: AppAppearance {
        didSet {
            applyAppearance()
        }
    }
    var isPinnedWindow: Bool
    var initialFrameProvider: (() -> NSRect?)?
    var onWindowWillClose: (() -> Void)?

    private weak var configuredWindow: NSWindow?
    private var closeObserver: NSObjectProtocol?

    init(
        appearance: AppAppearance,
        isPinnedWindow: Bool,
        initialFrameProvider: (() -> NSRect?)?,
        onWindowWillClose: (() -> Void)?
    ) {
        self.appearancePreference = appearance
        self.isPinnedWindow = isPinnedWindow
        self.initialFrameProvider = initialFrameProvider
        self.onWindowWillClose = onWindowWillClose
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if window !== newWindow {
            removeCloseObserver()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyAppearance()
        configurePinnedWindowIfNeeded()
    }

    private func applyAppearance() {
        window?.appearance = appearancePreference.nsAppearance
    }

    private func configurePinnedWindowIfNeeded() {
        guard isPinnedWindow, let window else { return }

        if configuredWindow !== window {
            configuredWindow = window
            window.level = .floating
            window.hidesOnDeactivate = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.isMovableByWindowBackground = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true

            for buttonType in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(buttonType)?.isHidden = true
            }

            if let initialFrame = initialFrameProvider?() {
                window.setFrame(initialFrame, display: true)
            }

            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)

            removeCloseObserver()
            closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.onWindowWillClose?()
                }
            }
        }
    }

    private func removeCloseObserver() {
        if let observer = closeObserver {
            NotificationCenter.default.removeObserver(observer)
            closeObserver = nil
        }
    }
}
