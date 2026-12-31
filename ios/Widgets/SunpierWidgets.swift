import AppIntents
import SwiftUI
import WidgetKit

@main
struct SunpierWidgets: WidgetBundle {
    var body: some Widget {
        PhotosWidget()
        ConnectControl()
    }
}

/// The last three photos, and a button that connects to the camera.
struct PhotosWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "photos", intent: PickCamera.self, provider: ContentProvider()) { entry in
            PhotosView(content: entry.content, picked: entry.picked).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Photos and camera")
        .description("Your last photos, and one tap to connect to your camera.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

struct ContentEntry: TimelineEntry {
    let date: Date
    var content = WidgetContent()
    /// Nil follows the camera that was used last.
    var picked: WidgetContent.Camera?
}

/// What Edit Widget asks.
struct PickCamera: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Photos and camera"

    @Parameter(title: "Camera") var camera: CameraChoice?
}

struct CameraChoice: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Camera"
    static let defaultQuery = CameraQuery()
    static let last = CameraChoice(id: "last", name: nil)

    let id: String
    /// Nil for the one that was used last.
    let name: String?

    var displayRepresentation: DisplayRepresentation {
        if let name { DisplayRepresentation(title: "\(name)") } else { DisplayRepresentation(title: "Last used") }
    }
}

/// For the screen tests: what iOS asked for.
private func note(_ text: String) {
    #if DEBUG
    guard let file = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.sunpier.app")?.appending(path: "asked.txt") else { return }
    let before = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    try? (before + "\(Date.now.formatted(date: .omitted, time: .standard)) \(text)\n").write(to: file, atomically: true, encoding: .utf8)
    #endif
}

struct CameraQuery: EntityQuery {
    /// A camera that was removed is missing here, so its widget goes back to the last one.
    func entities(for ids: [String]) async throws -> [CameraChoice] {
        let found = try await suggestedEntities().filter { ids.contains($0.id) }
        note("look up \(ids), found \(found.map(\.id))")
        return found
    }

    func suggestedEntities() async throws -> [CameraChoice] {
        [.last] + WidgetContent.load().cameras.map { CameraChoice(id: $0.id, name: $0.name) }
    }

    func defaultResult() async -> CameraChoice? {
        note("default")
        return .last
    }
}

/// The app says when something changed, so there is nothing to plan ahead.
struct ContentProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ContentEntry { ContentEntry(date: .now) }

    func snapshot(for settings: PickCamera, in context: Context) async -> ContentEntry {
        let content = WidgetContent.load()
        note("draw \(settings.camera?.id ?? "nothing") of \(content.cameras.map(\.id)), preview \(context.isPreview)")
        return ContentEntry(date: .now, content: content, picked: content.cameras.first { $0.id == settings.camera?.id })
    }

    func timeline(for settings: PickCamera, in context: Context) async -> Timeline<ContentEntry> {
        Timeline(entries: [await snapshot(for: settings, in: context)], policy: .never)
    }
}

private struct PhotosView: View {
    let content: WidgetContent
    let picked: WidgetContent.Camera?
    private let gap = 2.0

    var body: some View {
        GeometryReader { space in
            HStack(spacing: gap) {
                Group {
                    if let first = content.photos.first { PhotoLink(photo: first) } else { noPhotos }
                }
                .frame(width: space.size.height)
                VStack(spacing: gap) {
                    let others = content.photos.dropFirst()
                    if !others.isEmpty {
                        HStack(spacing: gap) {
                            ForEach(others, id: \.id) { PhotoLink(photo: $0) }
                        }
                        .frame(height: (space.size.height - gap) / 2)
                    }
                    CameraPart(camera: picked ?? content.camera, picked: picked?.id)
                }
            }
        }
    }

    private var noPhotos: some View {
        VStack(spacing: 8) {
            Image(systemName: "photo.on.rectangle.angled").font(.title2)
            Text("Your last photos appear here").font(.footnote).multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.fill.tertiary)
    }
}

private struct PhotoLink: View {
    let photo: WidgetContent.Photo

    var body: some View {
        Link(destination: WidgetLink.photo(photo.id).url) {
            Rectangle()
                .fill(.fill.tertiary)
                .overlay {
                    if let file = WidgetContent.folder?.appending(path: photo.file), let image = UIImage(contentsOfFile: file.path) {
                        // Without the rendering mode, a tinted Home Screen turns the photo into a plain shape.
                        Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill()
                    }
                }
                .clipped()
        }
        // Today View also shows widgets on a locked iPhone.
        .privacySensitive()
        .accessibilityLabel("Photo")
    }
}

private struct CameraPart: View {
    let camera: WidgetContent.Camera?
    /// Nil opens the camera that was used last, even if that changed a moment ago.
    let picked: String?
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer(minLength: 0)
            Group {
                if let camera { Text(verbatim: camera.name) } else { Text("Your camera") }
            }
            .font(.subheadline.weight(.semibold))
            Link(destination: WidgetLink.camera(picked).url) {
                Label("Connect", systemImage: "camera")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    // On a tinted Home Screen every color becomes the same one, so the button is only a lighter shape there.
                    .foregroundStyle(mode == .fullColor ? AnyShapeStyle(Color.ink) : AnyShapeStyle(.primary))
                    .background(mode == .fullColor ? AnyShapeStyle(Color.sun) : AnyShapeStyle(.primary.opacity(0.2)), in: .capsule)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

private extension Color {
    /// `sun` and `ink` of the brand guide.
    static let sun = Color(red: 1, green: 0.478, blue: 0.102)
    static let ink = Color(red: 0.106, green: 0.055, blue: 0.016)
}

/// For Control Center, the Lock Screen and the Action button.
struct ConnectControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "connect", provider: CameraProvider()) { camera in
            ControlWidgetButton(action: ConnectIntent()) {
                if let camera { Label("Connect to \(camera)", systemImage: "camera") } else { Label("Connect", systemImage: "camera") }
            }
        }
        .displayName("Connect to your camera")
        .description("Opens Sunpier and connects to the camera you used last.")
    }
}

/// The short name of the camera, which has to fit in a small button.
private struct CameraProvider: ControlValueProvider {
    let previewValue: String? = nil

    func currentValue() async throws -> String? {
        let camera = WidgetContent.load().camera
        return camera?.model ?? camera?.brand
    }
}
