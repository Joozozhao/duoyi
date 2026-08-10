import SwiftUI

struct MenuBarIcon: View {
    var body: some View {
        Image(systemName: "character.bubble")
            .symbolRenderingMode(.monochrome)
            .font(.system(size: 14, weight: .medium))
            .accessibilityLabel("双译")
    }
}
