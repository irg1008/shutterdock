import SwiftUI

/// A brand's logo on its own color. Brands without a logo here show their name instead.
struct BrandLogo: View {
    let name: String
    /// Nil fills the room there is.
    var width: CGFloat? = 72
    var height: CGFloat = 48

    private struct Style {
        let back: UInt32
        let front: UInt32
        var hasLogo = true
    }

    private static let styles: [String: Style] = [
        "Fujifilm": Style(back: 0xFB0020, front: 0xFFFFFF),
        "Nikon": Style(back: 0xFFE100, front: 0x000000),
        "Panasonic": Style(back: 0x0049AB, front: 0xFFFFFF),
        "Canon": Style(back: 0xFFFFFF, front: 0xCC0000),
        "Sony": Style(back: 0x000000, front: 0xFFFFFF),
        "OM System": Style(back: 0x000000, front: 0xFFFFFF),
        "Olympus": Style(back: 0x08107B, front: 0xFFFFFF),
        "Leica": Style(back: 0xFFFFFF, front: 0xE20612),
        "GoPro": Style(back: 0x000000, front: 0xFFFFFF),
        "DJI": Style(back: 0x000000, front: 0xFFFFFF),
    ]

    var body: some View {
        let style = Self.styles[name] ?? Style(back: 0x3A3A3C, front: 0xFFFFFF, hasLogo: false)
        ZStack {
            if style.hasLogo {
                Image("Logo-\(name.lowercased())").resizable().scaledToFit()
            } else {
                Text(name).font(.system(size: height * 0.36, weight: .heavy)).lineLimit(name.contains(" ") ? 2 : 1)
                    .minimumScaleFactor(0.5).multilineTextAlignment(.center)
            }
        }
        .foregroundStyle(Self.color(style.front))
        .padding(.horizontal, height * 0.24)
        .padding(.vertical, height * 0.19)
        .frame(width: width, height: height)
        .frame(maxWidth: width == nil ? .infinity : nil)
        .background(Self.color(style.back), in: .rect(cornerRadius: height * 0.3))
        // Black shows on dark screens and white on light ones.
        .overlay { RoundedRectangle(cornerRadius: height * 0.3).strokeBorder(.primary.opacity(0.12)) }
        .accessibilityHidden(true)
    }

    private static func color(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
