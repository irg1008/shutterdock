import AppIntents

/// What the button in Control Center does. iOS needs it in the app and in the widgets, and runs it in the app.
struct ConnectIntent: OpenIntent {
    enum Place: String, AppEnum {
        case camera

        static let typeDisplayRepresentation: TypeDisplayRepresentation = "Camera"
        static let caseDisplayRepresentations: [Place: DisplayRepresentation] = [.camera: "Camera"]
    }

    static let title: LocalizedStringResource = "Connect to your camera"
    /// Only for the button: in Shortcuts, its one choice would look odd.
    static let isDiscoverable = false

    @Parameter(title: "Camera", default: .camera) var target: Place

    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET
        QuickActions.shared.pick(.lastCamera)
        #endif
        return .result()
    }
}
