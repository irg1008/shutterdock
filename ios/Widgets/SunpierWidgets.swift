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

/// The last photos, and a button that connects to the camera.
struct PhotosWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "photos", intent: PickCamera.self, provider: ContentProvider()) { entry in
            SizedView(content: entry.content, picked: entry.picked).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Photos and camera")
        .description("Your last photos, and one tap to connect to your camera.")
        .supportedFamilies([.systemSmall, .systemMedium])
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

    /// A name and not an entity: iOS 26 showed a picked entity in the settings, but gave the widget the default one.
    @Parameter(title: "Camera", optionsProvider: CameraNames()) var camera: String?

    /// Nil for the one that was used last, also when the picked one was removed.
    /// The brand is enough, since the model can come later: "Nikon" turns into "Nikon D5300".
    func picked(from cameras: [WidgetContent.Camera]) -> WidgetContent.Camera? {
        cameras.first { camera?.hasPrefix($0.brand) == true }
    }
}

struct CameraNames: DynamicOptionsProvider {
    private static var last: String { String(localized: "Last used") }

    func results() async throws -> [String] { [Self.last] + WidgetContent.load().cameras.map(\.name) }

    func defaultResult() async -> String? { Self.last }
}

/// The app says when something changed, so there is nothing to plan ahead.
struct ContentProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ContentEntry { ContentEntry(date: .now) }

    func snapshot(for settings: PickCamera, in context: Context) async -> ContentEntry {
        let content = WidgetContent.load()
        return ContentEntry(date: .now, content: content, picked: settings.picked(from: content.cameras))
    }

    func timeline(for settings: PickCamera, in context: Context) async -> Timeline<ContentEntry> {
        Timeline(entries: [await snapshot(for: settings, in: context)], policy: .never)
    }
}

private struct SizedView: View {
    let content: WidgetContent
    let picked: WidgetContent.Camera?
    @Environment(\.widgetFamily) private var size

    var body: some View {
        if size == .systemSmall { SmallView(content: content, picked: picked) } else { PhotosView(content: content, picked: picked) }
    }
}

/// The last photo behind one button. A small widget has a single tap, wherever it lands.
private struct SmallView: View {
    let content: WidgetContent
    let picked: WidgetContent.Camera?
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        ZStack(alignment: .bottom) {
            if let photo = content.photos.first {
                PhotoPicture(photo: photo).privacySensitive()
            } else {
                Image(systemName: "camera")
                    .font(.system(size: 44))
                    .foregroundStyle(mode == .fullColor ? AnyShapeStyle(Color.sun) : AnyShapeStyle(.primary))
                    .padding(.bottom, 34)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Group {
                if let camera = picked ?? content.camera { Text("Connect to \(camera.model ?? camera.brand)") } else { Text("Connect") }
            }
            .modifier(ButtonLook(onPhoto: true))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .padding(12)
        }
        .widgetURL(WidgetLink.camera(picked?.id).url)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
    }

    private var label: Text {
        if let camera = picked ?? content.camera { Text("Connect to \(camera.name)") } else { Text("Connect to your camera") }
    }
}

/// The orange button of both sizes.
private struct ButtonLook: ViewModifier {
    var onPhoto = false
    @Environment(\.widgetRenderingMode) private var mode

    func body(content: Content) -> some View {
        content
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            // On a tinted Home Screen every color becomes the same one, so the button is only another shape there.
            .foregroundStyle(mode == .fullColor ? AnyShapeStyle(Color.ink) : AnyShapeStyle(.primary))
            .background(mode == .fullColor ? AnyShapeStyle(Color.sun) : onPhoto ? AnyShapeStyle(.black.opacity(0.55)) : AnyShapeStyle(.primary.opacity(0.2)), in: .capsule)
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
            PhotoPicture(photo: photo)
        }
        // Today View also shows widgets on a locked iPhone.
        .privacySensitive()
        .accessibilityLabel("Photo")
    }
}

private struct PhotoPicture: View {
    let photo: WidgetContent.Photo

    var body: some View {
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
}

private struct CameraPart: View {
    let camera: WidgetContent.Camera?
    /// Nil opens the camera that was used last, even if that changed a moment ago.
    let picked: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Spacer(minLength: 0)
            Group {
                if let camera { Text(verbatim: camera.name) } else { Text("Your camera") }
            }
            .font(.subheadline.weight(.semibold))
            Link(destination: WidgetLink.camera(picked).url) {
                Label("Connect", systemImage: "camera").modifier(ButtonLook())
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
                if let camera { Label("Connect to \(camera)", image: "boat") } else { Label("Connect", image: "boat") }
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
