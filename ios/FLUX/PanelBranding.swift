import SwiftUI
import UIKit

struct PanelBranding: Sendable {
    var name = "FLUX"
    var logo: UIImage?
    var standard: UIImage?
    var light: UIImage?
    var dark: UIImage?
    var hidesCredit = false

    func wallpaper(for scheme: ColorScheme) -> UIImage? {
        (scheme == .dark ? dark : light) ?? standard
    }
}

extension EnvironmentValues {
    @Entry var panelBranding = PanelBranding()
}

struct PanelBrandIcon: View {
    @Environment(\.panelBranding) private var branding
    @Environment(\.native) private var palette
    let size: CGFloat

    var body: some View {
        Group {
            if let image = branding.logo {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .resizable().scaledToFit()
                    .fontWeight(.semibold)
                    .foregroundStyle(LinearGradient(
                        colors: [palette.glow, palette.tint],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
