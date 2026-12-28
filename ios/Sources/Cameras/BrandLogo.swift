import SwiftUI

/// A brand's logo on its own color. Brands without a logo here show their name instead.
struct BrandLogo: View {
    let name: String

    private struct Style {
        let back: UInt32
        let front: UInt32
        var hasLogo = true
    }

    private static let styles: [String: Style] = [
        "Fujifilm": Style(back: 0xFB0020, front: 0xFFFFFF),
        "Nikon": Style(back: 0xFFE100, front: 0x000000),
        "Panasonic": Style(back: 0x0049AB, front: 0xFFFFFF),
        "Canon": Style(back: 0xFFFFFF, front: 0xCC0000, hasLogo: false),
        "Sony": Style(back: 0x000000, front: 0xFFFFFF),
        "OM System": Style(back: 0x0B1F4B, front: 0xFFFFFF, hasLogo: false),
        "Leica": Style(back: 0xFFFFFF, front: 0xE20612),
        "GoPro": Style(back: 0x000000, front: 0xFFFFFF, hasLogo: false),
        "DJI": Style(back: 0x000000, front: 0xFFFFFF),
    ]

    var body: some View {
        let style = Self.styles[name] ?? Style(back: 0x3A3A3C, front: 0xFFFFFF, hasLogo: false)
        ZStack {
            if style.hasLogo {
                Image("Logo-\(name.lowercased())").resizable().scaledToFit()
            } else {
                Text(name).font(.system(size: 17, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.5)
            }
        }
        .foregroundStyle(Self.color(style.front))
        .padding(.horizontal, 8)
        .padding(.vertical, 9)
        .frame(width: 72, height: 48)
        .background(Self.color(style.back), in: .rect(cornerRadius: 14))
        // Black shows on dark screens and white on light ones.
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.12)) }
        .accessibilityHidden(true)
    }

    private static func color(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
