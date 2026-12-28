import CoreGraphics
import CoreImage
import CoreText
import Foundation

/// A border around the photo, with room for how it was taken. It adds to the photo and never cuts anything off.
public struct Frame: Codable, Equatable, Sendable {
    public enum Color: String, Codable, CaseIterable, Sendable { case white, black }

    public struct Caption: Codable, Equatable, Sendable {
        public let title: String
        public let line: String

        public init(title: String, line: String) {
            self.title = title
            self.line = line
        }
    }

    /// Nil for no frame.
    public var color: Color?
    /// Width divided by height, with the border. Nil follows the photo.
    public var aspect: Double?
    public var caption: Caption?

    public init() {}

    public func apply(to photo: CIImage) -> CIImage {
        guard let color else { return photo }
        let size = photo.extent.size
        let unit = (size.width + size.height) / 2
        let margin = (unit * 0.05).rounded()
        let text = caption.flatMap { Self.picture(of: $0, unit: unit, widest: size.width, isDark: color == .white) }
        let textRoom = text.map { $0.extent.height + (margin * 0.7).rounded() } ?? 0
        let block = CGSize(width: size.width, height: size.height + textRoom)
        var canvas = CGSize(width: block.width + 2 * margin, height: block.height + 2 * margin)
        if let aspect {
            canvas.width = max(canvas.width, canvas.height * aspect)
            canvas.height = canvas.width / aspect
        }
        canvas = CGSize(width: canvas.width.rounded(), height: canvas.height.rounded())
        let whole = CGRect(origin: .zero, size: canvas)
        let left = ((canvas.width - size.width) / 2).rounded(.down)
        let bottom = ((canvas.height - block.height) / 2).rounded(.down)
        var result = photo
            .transformed(by: CGAffineTransform(translationX: left - photo.extent.minX, y: bottom + textRoom - photo.extent.minY))
            .composited(over: CIImage(color: color == .white ? .white : .black))
        if let text {
            let start = ((canvas.width - text.extent.width) / 2).rounded(.down)
            result = text.transformed(by: CGAffineTransform(translationX: start, y: bottom)).composited(over: result)
        }
        return result.cropped(to: whole)
    }

    private static func picture(of caption: Caption, unit: Double, widest: Double, isDark: Bool) -> CIImage? {
        let ink: Double = isDark ? 0.11 : 1
        func line(_ text: String, _ size: Double, _ type: CTFontUIFontType, _ strength: Double) -> CTLine? {
            guard !text.isEmpty, let font = CTFontCreateUIFontForLanguage(type, size, nil) else { return nil }
            let color = CGColor(srgbRed: ink, green: ink, blue: ink, alpha: strength)
            func make(_ font: CTFont) -> CTLine {
                let attributes: [CFString: Any] = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: color]
                return CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary))
            }
            let line = make(font)
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            // A narrow photo gets smaller text, never text that is cut off.
            return width <= widest ? line : make(CTFontCreateCopyWithAttributes(font, size * widest / width * 0.98, nil, nil))
        }
        let lines = [
            line(caption.title, unit * 0.032, .emphasizedSystem, 1), line(caption.line, unit * 0.027, .system, 0.65),
        ].compactMap(\.self)
        guard !lines.isEmpty else { return nil }
        let measured = lines.map { line in
            var (up, down): (CGFloat, CGFloat) = (0, 0)
            let width = CTLineGetTypographicBounds(line, &up, &down, nil)
            return (line: line, width: width, up: up, down: down)
        }
        let gap = unit * 0.008
        let width = Int((measured.map(\.width).max() ?? 0).rounded(.up)) + 2
        let height = Int((measured.map { $0.up + $0.down }.reduce(0, +) + gap * Double(lines.count - 1)).rounded(.up))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        var top = Double(height)
        for item in measured {
            context.textPosition = CGPoint(x: (Double(width) - item.width) / 2, y: top - item.up)
            CTLineDraw(item.line, context)
            top -= item.up + item.down + gap
        }
        return context.makeImage().map { CIImage(cgImage: $0) }
    }
}
