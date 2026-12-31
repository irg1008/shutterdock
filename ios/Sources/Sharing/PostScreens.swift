import Photos
import PostKit
import SwiftUI
import UniformTypeIdentifiers

/// The logo of a social network on its own color, or a plain symbol for other places.
struct NetworkLogo: View {
    let network: Network?
    var size: CGFloat = 36

    private var back: AnyShapeStyle {
        func color(_ red: Double, _ green: Double, _ blue: Double) -> Color { Color(red: red / 255, green: green / 255, blue: blue / 255) }
        return switch network {
        case .instagram:
            AnyShapeStyle(LinearGradient(
                colors: [color(254, 200, 80), color(245, 90, 55), color(214, 36, 118), color(110, 60, 200)],
                startPoint: .bottomLeading, endPoint: .topTrailing
            ))
        case .tiktok, .threads, .x: AnyShapeStyle(.black)
        case .facebook: AnyShapeStyle(color(8, 102, 255))
        case .flickr: AnyShapeStyle(color(0, 99, 220))
        case .pinterest: AnyShapeStyle(color(189, 8, 28))
        case nil: AnyShapeStyle(.fill.secondary)
        }
    }

    var body: some View {
        Group {
            if let network {
                Image("Logo-\(network.rawValue.lowercased())").resizable().scaledToFit().padding(size * 0.23).foregroundStyle(.white)
            } else {
                Image(systemName: "link").font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.primary)
            }
        }
        .frame(width: size, height: size)
        .background(back, in: .rect(cornerRadius: size * 0.27))
        // Black logos would vanish on a dark screen.
        .overlay { RoundedRectangle(cornerRadius: size * 0.27).strokeBorder(.primary.opacity(0.12)) }
        .accessibilityHidden(true)
    }
}

/// Links photos to where they were posted, or changes such a post.
struct PostScreen: View {
    let photos: [String]
    var post: Post?
    /// Picked from the start for a new post.
    var start: Network?
    @Environment(PhotoLog.self) private var log
    @Environment(\.dismiss) private var dismiss
    @State private var network: Network?
    @State private var isOther = false
    @State private var text = ""
    /// Typed for a place that isn't in the list. Empty for the name in the link.
    @State private var name = ""
    @State private var date = Date.now
    @State private var hasCopiedLink = false
    @State private var isWrong = false

    private var link: URL? { PostLink.find(in: text) }
    private var hasText: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty }
    private var canSave: Bool { hasText ? link != nil : network != nil || isOther }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if !hasText { pasteCard }
                    networks
                    fields
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(post == nil ? "Add post" : "Edit post")
            .navigationSubtitle(countText(photos.count, videos: 0))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
            .safeAreaBar(edge: .bottom) {
                Button(action: save) { Text(post == nil ? "Add post" : "Save").font(.headline).frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                    .disabled(!canSave)
                    .padding(.horizontal)
                    .accessibilityIdentifier("Save post")
            }
        }
        .presentationDetents([.large])
        .task {
            if let post {
                network = post.network
                isOther = network == nil
                text = post.link?.absoluteString ?? ""
                date = post.date
                if isOther, post.app != "Another app", post.app != post.link.map(PostLink.place) { name = post.app }
            } else {
                network = start
            }
            hasCopiedLink = await Self.hasCopiedLink()
        }
        .onChange(of: text) {
            guard let link else { return }
            network = Network(link: link)
            isOther = network == nil
        }
        .animation(.snappy, value: hasText)
        .animation(.snappy, value: isOther)
    }

    private var pasteCard: some View {
        VStack(spacing: 6) {
            Text(hasCopiedLink ? "You copied a link" : "Copy the link of your post").font(.headline)
            Text(isWrong ? "That wasn't a web link. Copy the link of your post first." : hasCopiedLink
                ? "Paste it, and the app sees where it's from." : "In the other app, open your post and choose Share, then Copy link.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            // Apple's own button, which pastes without iOS asking for permission.
            PasteButton(supportedContentTypes: [.url, .plainText]) { paste($0) }
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(.orange)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .background(.background.secondary, in: .rect(cornerRadius: 24))
    }

    private var networks: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(Network.allCases, id: \.self) { item in
                choice(item.rawValue, item, isOn: network == item) {
                    network = item
                    isOther = false
                }
            }
            choice("Other", nil, isOn: isOther) {
                network = nil
                isOther = true
            }
        }
        // A link already says where it's from.
        .disabled(link != nil)
    }

    private func choice(_ name: String, _ network: Network?, isOn: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            VStack(spacing: 6) {
                NetworkLogo(network: network, size: 46)
                Text(name.translated).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background { if isOn { RoundedRectangle(cornerRadius: 20).fill(.background.secondary) } }
            .overlay { if isOn { RoundedRectangle(cornerRadius: 20).strokeBorder(.tint, lineWidth: 2.5) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name.translated)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var fields: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "link").foregroundStyle(.secondary).frame(width: 24)
                TextField("Link, if you have it", text: $text)
                    .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                if hasText {
                    Button("Clear link", systemImage: "xmark.circle.fill") { text = "" }
                        .labelStyle(.iconOnly).foregroundStyle(.secondary).buttonStyle(.plain)
                }
            }
            .frame(minHeight: 52)
            if isOther {
                Divider()
                HStack(spacing: 12) {
                    Image(systemName: "tag").foregroundStyle(.secondary).frame(width: 24)
                    // The name in the link shows here until another one is typed.
                    TextField("Name of the app or site", text: $name, prompt: link.map { Text(verbatim: PostLink.place(of: $0)) })
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("Name of the post's place")
                }
                .frame(minHeight: 52)
            }
            Divider()
            HStack(spacing: 12) {
                Image(systemName: "calendar").foregroundStyle(.secondary).frame(width: 24)
                DatePicker("Posted on", selection: $date, in: ...Date.now.addingTimeInterval(60), displayedComponents: .date)
            }
            .frame(minHeight: 52)
        }
        .padding(.horizontal, 16)
        .background(.background.secondary, in: .rect(cornerRadius: 24))
    }

    private func save() {
        var saved = post ?? Post(app: "")
        let typed = isOther ? name.trimmingCharacters(in: .whitespaces) : ""
        saved.app = !typed.isEmpty ? typed : link.map(PostLink.place) ?? network?.rawValue ?? "Another app"
        saved.link = link
        saved.date = date
        log.save(saved, for: photos)
        dismiss()
    }

    private func paste(_ items: [NSItemProvider]) {
        Task {
            var found: URL?
            for item in items where found == nil {
                found = await Self.link(in: item)
            }
            isWrong = found == nil
            if let found { text = found.absoluteString }
        }
    }

    private static func link(in item: NSItemProvider) async -> URL? {
        if item.canLoadObject(ofClass: URL.self) {
            let link = await withCheckedContinuation { (continuation: CheckedContinuation<URL?, Never>) in
                _ = item.loadObject(ofClass: URL.self) { @Sendable url, _ in continuation.resume(returning: url) }
            }
            if let link = link.flatMap({ PostLink.find(in: $0.absoluteString) }) { return link }
        }
        guard item.canLoadObject(ofClass: String.self) else { return nil }
        let text = await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            _ = item.loadObject(ofClass: String.self) { @Sendable text, _ in continuation.resume(returning: text) }
        }
        return text.flatMap(PostLink.find)
    }

    /// iOS says that there is a link, but not which one, until it's pasted.
    nonisolated private static func hasCopiedLink() async -> Bool {
        await withCheckedContinuation { continuation in
            UIPasteboard.general.detectPatterns(for: [\.probableWebURL]) { @Sendable result in
                continuation.resume(returning: (try? result.get())?.isEmpty == false)
            }
        }
    }
}

/// What goes under the photos when they're posted.
struct DescriptionScreen: View {
    let photos: [String]
    /// Whose version shows first.
    var start: Network?
    @Environment(PhotoLog.self) private var log
    @Environment(\.dismiss) private var dismiss
    @State private var description = PostKit.Description()
    @State private var saved = PostKit.Description()
    /// Nil for the text that goes everywhere.
    @State private var network: Network?
    @State private var asksDiscard = false
    @FocusState private var isWriting: Bool

    private var hasOwn: Bool { network.map(description.networks.contains) ?? false }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                places
                TextEditor(text: Binding { description[network] } set: { description[network] = $0 })
                    .font(.title3)
                    .lineSpacing(5)
                    .scrollContentBackground(.hidden)
                    .focused($isWriting)
                    .overlay(alignment: .topLeading) {
                        if description[network].isEmpty {
                            Text("What do you want to say?")
                                .font(.title3).foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel("Description")
                    .padding(.horizontal)
                status.padding(.horizontal).padding(.bottom, 8)
            }
            .navigationTitle("Description")
            .navigationSubtitle(countText(photos.count, videos: 0))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", role: .close) { if description != saved { asksDiscard = true } else { dismiss() } }
                        .confirmationDialog("Discard your changes?", isPresented: $asksDiscard, titleVisibility: .visible) {
                            Button("Discard changes", role: .destructive) { dismiss() }
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        log.setDescription(description, for: photos)
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled(description != saved)
        .task {
            saved = log.description(for: photos) ?? PostKit.Description()
            description = saved
            network = start
            isWriting = true
        }
    }

    private var places: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                place(nil)
                ForEach(Network.allCases, id: \.self) { place($0) }
            }
            .padding(.horizontal)
        }
        .scrollIndicators(.hidden)
    }

    private func place(_ item: Network?) -> some View {
        let isOn = network == item
        return Button { network = item } label: {
            HStack(spacing: 7) {
                if let item { NetworkLogo(network: item, size: 24) } else { Image(systemName: "globe").frame(height: 24) }
                if let item { Text(verbatim: item.rawValue) } else { Text("Everywhere") }
                // A dot for a version of its own.
                if let item, description.networks.contains(item) { Circle().fill(.tint).frame(width: 6, height: 6) }
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(.background.secondary, in: .capsule)
            .overlay { if isOn { Capsule().strokeBorder(.tint, lineWidth: 2.5) } }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var status: some View {
        HStack(spacing: 12) {
            if let network {
                if hasOwn {
                    Button("Use the one for everywhere") { description.useText(on: network) }
                } else {
                    Text("Change it here for \(network.rawValue) only").foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let limit = network.limit {
                    let count = description[network].count
                    Text(verbatim: "\(count) / \(limit)").monospacedDigit().foregroundStyle(count > limit ? .red : .secondary)
                }
            } else {
                Text("Pick a network to write another version for it").foregroundStyle(.secondary)
            }
        }
        .font(.footnote)
        .frame(minHeight: 32)
    }
}

/// A text for one photo, such as a poem.
struct NoteScreen: View {
    let photo: String
    @Environment(PhotoLog.self) private var log
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var image: UIImage?
    @State private var asksDiscard = false
    @FocusState private var isWriting: Bool

    private var hasChanges: Bool { text != log.note(for: photo) ?? "" }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(.rect(cornerRadius: 18))
                        .frame(maxWidth: .infinity, maxHeight: 200)
                        .accessibilityHidden(true)
                }
                TextEditor(text: $text)
                    .font(.title3)
                    .lineSpacing(5)
                    .scrollContentBackground(.hidden)
                    .focused($isWriting)
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("Write a poem, a memory, anything")
                                .font(.title3).foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel("Note")
            }
            .padding(.horizontal)
            .navigationTitle("Note")
            .navigationSubtitle("Only you see this")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", role: .close) { if hasChanges { asksDiscard = true } else { dismiss() } }
                        .confirmationDialog("Discard your changes?", isPresented: $asksDiscard, titleVisibility: .visible) {
                            Button("Discard changes", role: .destructive) { dismiss() }
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        log.setNote(text, for: photo)
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled(hasChanges)
        .task {
            text = log.note(for: photo) ?? ""
            isWriting = true
            if let asset = PHAsset.fetchAssets(withLocalIdentifiers: [photo], options: nil).firstObject {
                image = await PhotoLibrary.image(of: asset, longestSide: 1000)
            }
        }
    }
}

/// The posts with their texts, and the note of one photo, at the top of its details.
struct RecordSections: View {
    let photo: String
    @Environment(PhotoLog.self) private var log
    @State private var adding: Place?
    @State private var editing: Post?
    @State private var describing: Place?
    @State private var isWriting = false

    /// What a sheet opens for. Nil for no network in particular.
    private struct Place: Identifiable {
        let id = UUID()
        var network: Network?
    }

    var body: some View {
        Section {
            let posts = log.posts(of: photo)
            let description = log.description(for: [photo])
            if let description, !description.text.isEmpty {
                words(description.text, for: nil).padding(.vertical, 4)
            } else {
                Button("Write a description", systemImage: "text.bubble") { describing = Place() }
            }
            ForEach(posts) { row($0, description) }
            // Written, but not posted there yet.
            ForEach(description?.networks.filter { network in !posts.contains { $0.network == network } } ?? [], id: \.self) { draft($0, description) }
            // The sheets hang on this row, since one on a section belongs to each of its rows.
            Button("Add post", systemImage: "plus") { adding = Place() }
                .sheet(item: $adding) { PostScreen(photos: [photo], start: $0.network) }
                .sheet(item: $editing) { PostScreen(photos: [photo], post: $0) }
                .sheet(item: $describing) { DescriptionScreen(photos: [photo], start: $0.network) }
        } header: {
            Text("Posts")
        }
        Section("Note") {
            let note = log.note(for: photo)
            if let note { Text(note).lineSpacing(4).padding(.vertical, 4) }
            Button(note == nil ? "Write a note" : "Edit note", systemImage: "square.and.pencil") { isWriting = true }
                .sheet(isPresented: $isWriting) { NoteScreen(photo: photo) }
        }
    }

    private func row(_ post: Post, _ description: PostKit.Description?) -> some View {
        let date = post.date.formatted(date: .abbreviated, time: .omitted) + (post.link == nil ? String(localized: ", no link") : "")
        return place(post.network, name: post.app.translated, below: date, description) {
            if let link = post.link {
                Link(destination: link) { Image(systemName: "arrow.up.right").font(.headline).frame(width: 44, height: 44) }
                    .accessibilityLabel("Open on \(post.app.translated)")
            } else {
                Button("Add link") { editing = post }.font(.subheadline.weight(.semibold))
            }
            Menu("Options for \(post.app.translated)", systemImage: "ellipsis") {
                Button("Edit post", systemImage: "pencil") { editing = post }
                if let network = post.network { Button("Edit description", systemImage: "text.bubble") { describing = Place(network: network) } }
                Button("Remove", systemImage: "trash", role: .destructive) { log.remove(post, from: photo) }
            }
            .labelStyle(.iconOnly)
            .frame(width: 32, height: 44)
        }
    }

    private func draft(_ network: Network, _ description: PostKit.Description?) -> some View {
        place(network, name: network.rawValue, below: String(localized: "Not posted yet"), description) {
            Button("Add link") { adding = Place(network: network) }.font(.subheadline.weight(.semibold))
        }
    }

    /// One network, and below it the text that only goes there.
    private func place(_ network: Network?, name: String, below: String, _ description: PostKit.Description?, @ViewBuilder buttons: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                NetworkLogo(network: network)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: name)
                    Text(verbatim: below).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                buttons()
            }
            if let network, let description, description.networks.contains(network) {
                words(description[network], for: network).font(.subheadline).padding(.bottom, 4)
            }
        }
        .buttonStyle(.borderless)
    }

    /// A tap on a text changes it.
    private func words(_ text: String, for network: Network?) -> some View {
        Button { describing = Place(network: network) } label: {
            Text(verbatim: text).lineSpacing(4).multilineTextAlignment(.leading).foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edit description")
    }
}

/// Shown after a photo went to a social network, since only the user can get the link of the post.
struct LinkOffer: View {
    let sent: Sent
    let add: () -> Void
    let close: () -> Void

    struct Sent: Identifiable, Equatable {
        let post: Post
        let photos: [String]
        var id: UUID { post.id }
    }

    var body: some View {
        HStack(spacing: 12) {
            NetworkLogo(network: sent.post.network, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text("Shared to \(sent.post.app.translated)").font(.subheadline.weight(.semibold))
                Text("Posted it? Add its link").font(.footnote).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Button("Add link", action: add).font(.subheadline.weight(.semibold)).buttonStyle(.glass)
            Button(action: close) { Image(systemName: "xmark").frame(width: 36, height: 44).contentShape(.rect) }
                .buttonStyle(.plain).accessibilityLabel("Close")
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(.horizontal)
        .padding(.bottom, 6)
    }
}
