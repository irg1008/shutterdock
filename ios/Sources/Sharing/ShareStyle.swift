import CameraKit
import Photos
import UIKit

/// How a photo looks when it's shared.
struct ShareStyle: Equatable {
    enum Size: String, CaseIterable {
        case original = "Original", post = "Post 4:5", square = "Square", story = "Story 9:16"

        /// In pixels, as Instagram and TikTok show them.
        var pixels: CGSize? {
            switch self {
            case .original: nil
            case .post: CGSize(width: 1080, height: 1350)
            case .square: CGSize(width: 1080, height: 1080)
            case .story: CGSize(width: 1080, height: 1920)
            }
        }
    }

    enum Border: String, CaseIterable { case none = "Fill", white = "White border", black = "Black border" }

    var size = Size.post
    var border = Border.none
    var showsSettings = false

    /// Draws the photo at its new size. Never leaves gaps, and never shows a stretched photo.
    nonisolated static func draw(
        _ photo: UIImage, in pixels: CGSize, border: Border, caption: (title: String, line: String)?
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: pixels, format: format).image { context in
            let background: UIColor = border == .white ? .white : .black
            background.setFill()
            context.fill(CGRect(origin: .zero, size: pixels))
            let whole = CGRect(origin: .zero, size: pixels)
            guard border != .none else {
                let scale = max(pixels.width / photo.size.width, pixels.height / photo.size.height)
                return photo.draw(in: centered(photo.size, scale, whole))
            }
            let margin = pixels.width * 0.05
            var room = whole.insetBy(dx: margin, dy: margin)
            let text = caption.map { attributed($0, width: pixels.width, on: border) }
            let textHeight = text.map { $0.size().height + margin * 0.6 } ?? 0
            room.size.height -= textHeight
            let scale = min(room.width / photo.size.width, room.height / photo.size.height)
            let frame = centered(photo.size, scale, room)
            photo.draw(in: frame)
            text?.draw(in: CGRect(x: margin, y: frame.maxY + margin * 0.6, width: room.width, height: textHeight))
        }
    }

    nonisolated private static func centered(_ size: CGSize, _ scale: CGFloat, _ room: CGRect) -> CGRect {
        let (width, height) = (size.width * scale, size.height * scale)
        return CGRect(x: room.midX - width / 2, y: room.midY - height / 2, width: width, height: height)
    }

    nonisolated private static func attributed(
        _ caption: (title: String, line: String), width: CGFloat, on border: Border
    ) -> NSAttributedString {
        let color: UIColor = border == .white ? .black : .white
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineSpacing = 6
        let text = NSMutableAttributedString(string: caption.title, attributes: [
            .font: UIFont.systemFont(ofSize: width * 0.03, weight: .semibold), .foregroundColor: color, .paragraphStyle: style,
        ])
        let line = caption.title.isEmpty || caption.line.isEmpty ? caption.line : "\n" + caption.line
        text.append(NSAttributedString(string: line, attributes: [
            .font: UIFont.systemFont(ofSize: width * 0.025), .foregroundColor: color.withAlphaComponent(0.65), .paragraphStyle: style,
        ]))
        return text
    }

    /// Files ready to share, without the place where each photo was taken. Videos stay as they are.
    @MainActor
    func files(for assets: [PHAsset], in folder: URL, progress: (Int) -> Void) async throws -> [URL] {
        var files: [URL] = []
        for (index, asset) in assets.enumerated() {
            try Task.checkCancellation()
            progress(index + 1)
            let name = PhotoLibrary.names(of: asset).first ?? "Photo"
            // Two photos can have the same name.
            let place = folder.appending(path: "\(index + 1)")
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            if asset.mediaType == .video {
                files.append(try await PhotoLibrary.export(asset, to: place.appending(path: name)))
                continue
            }
            let file = place.appending(path: (name as NSString).deletingPathExtension + ".jpg")
            if let pixels = size.pixels {
                guard let photo = await PhotoLibrary.image(of: asset, longestSide: 2400) else { throw CocoaError(.fileReadUnknown) }
                let caption = showsSettings ? await Self.caption(for: asset) : nil
                let border = border
                let data = await Task.detached {
                    Self.draw(photo, in: pixels, border: border, caption: caption).jpegData(compressionQuality: 0.92)
                }.value
                guard let data else { throw CocoaError(.fileWriteUnknown) }
                try data.write(to: file)
            } else {
                try await PhotoLibrary.writeWithoutPlace(asset, to: file)
            }
            files.append(file)
        }
        return files
    }

    static func caption(for asset: PHAsset) async -> (title: String, line: String)? {
        guard let details = await PhotoLibrary.details(of: asset.localIdentifier) else { return nil }
        return (details.camera ?? "", details.summary.joined(separator: "   "))
    }
}
