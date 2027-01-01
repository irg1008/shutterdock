import CoreGraphics

/// How far a zoomed photo may move, so that it can't leave the screen.
public enum ZoomRoom {
    /// What to take away at each edge, across and along. The photo is fitted into the screen, and the empty room beside it grows with the zoom.
    public static func spare(photo: CGSize, screen: CGSize, zoom: Double) -> CGSize {
        guard photo.width > 0, photo.height > 0, screen.width > 0, screen.height > 0, zoom > 1 else { return .zero }
        let scale = min(screen.width / photo.width, screen.height / photo.height)
        // Up to the photo's edge, or while it's smaller than the screen, to where it stays in the middle.
        func spare(_ length: Double, _ room: Double) -> Double { min((room - length * scale) / 2 * zoom, room * (zoom - 1) / 2) }
        return CGSize(width: spare(photo.width, screen.width), height: spare(photo.height, screen.height))
    }
}
