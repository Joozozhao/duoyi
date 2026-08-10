import AppKit
import SwiftUI

struct WindowAppearanceSynchronizer: NSViewRepresentable {
    let appearance: AppAppearance

    func makeNSView(context: Context) -> AppearanceSyncView {
        AppearanceSyncView(appearance: appearance)
    }

    func updateNSView(_ view: AppearanceSyncView, context: Context) {
        view.appearancePreference = appearance
    }
}

final class AppearanceSyncView: NSView {
    var appearancePreference: AppAppearance {
        didSet {
            applyAppearance()
        }
    }

    init(appearance: AppAppearance) {
        appearancePreference = appearance
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyAppearance()
    }

    private func applyAppearance() {
        window?.appearance = appearancePreference.nsAppearance
    }
}
