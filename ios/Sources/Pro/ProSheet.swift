import CoreImage
import EditKit
import StoreKit
import SwiftUI

/// Something that needs Pro, and what happens once it's bought.
struct ProRequest: Identifiable {
    let id = UUID()
    /// The look that was tapped, or nil for anything else.
    var look: Look?
    let then: @MainActor () -> Void
}

extension View {
    func proSheet(_ request: Binding<ProRequest?>) -> some View { modifier(ProPresenter(request: request)) }
}

private struct ProPresenter: ViewModifier {
    @Binding var request: ProRequest?
    @State private var next: (@MainActor () -> Void)?

    func body(content: Content) -> some View {
        // Another screen can only open once this one is gone.
        content.sheet(item: $request, onDismiss: {
            next?()
            next = nil
        }) { request in
            ProSheet(look: request.look) { next = request.then }
        }
    }
}

/// What Pro adds and costs, with the look that was tapped on a sample photo.
struct ProSheet: View {
    var look: Look?
    var bought: @MainActor () -> Void = {}
    @Environment(ProStore.self) private var pro
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase
    @State private var isBusy = false
    @State private var hasLoaded = false
    @State private var message: String?

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 14) {
                    // Takes the room that is left, so that nothing stays empty.
                    LookShow(tapped: look)
                    VStack(spacing: 4) {
                        Text("\(appName) Pro").font(.title.bold()).accessibilityAddTraits(.isHeader)
                        Text("All film looks · Batch editing").foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(.horizontal)
                    if let price = pro.price { PriceRows(price: price, ends: pro.offerEnds).padding(.horizontal, 24) }
                }
                .padding(.bottom, 20)
                .frame(minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaBar(edge: .bottom) { buttons }
        .overlay(alignment: .topTrailing) {
            // The frame belongs inside the button, or only the small cross can be tapped.
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.headline).foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .padding(16)
                .accessibilityIdentifier("Close Pro")
        }
        .interactiveDismissDisabled(isBusy)
        .task {
            await pro.load()
            hasLoaded = true
        }
        .onChange(of: message) { if let message { AccessibilityNotification.Announcement(message).post() } }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            // Not an alert: in tests, one on top of this sheet closed the sheet with it.
            if let said = message ?? (hasLoaded && pro.price == nil ? String(localized: "The App Store can't be reached right now. Try again later.") : nil) {
                Text(said).font(.footnote).multilineTextAlignment(.center)
            }
            Button {
                Task { await buy() }
            } label: {
                Group {
                    if isBusy { ProgressView() } else { Text("Get Pro") }
                }
                .font(.headline).frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.glassProminent)
            .disabled(isBusy || pro.price == nil)
            HStack(spacing: 18) {
                Button("Restore purchases") { Task { await restore() } }.disabled(isBusy)
                if let terms = URL(string: "https://sunpier.app/terms") { Link("Terms", destination: terms) }
                if let privacy = URL(string: "https://sunpier.app/privacy") { Link("Privacy", destination: privacy) }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private func buy() async {
        message = nil
        isBusy = true
        defer { isBusy = false }
        if pro.offered == nil { await pro.load() }
        guard let product = pro.offered else {
            message = String(localized: "The App Store can't be reached right now. Try again later.")
            return
        }
        do {
            switch try await purchase(product) {
            case .success(let result):
                try await pro.finish(result)
                close()
            case .pending: message = String(localized: "The purchase waits for approval. Pro opens by itself once it's approved.")
            case .userCancelled: break
            @unknown default: break
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func restore() async {
        message = nil
        isBusy = true
        defer { isBusy = false }
        do {
            try await pro.restore()
            if pro.isOwned { close() } else { message = String(localized: "This Apple Account hasn't bought Pro.") }
        } catch StoreKitError.userCancelled {
            // They closed Apple's sign-in.
        } catch {
            message = error.localizedDescription
        }
    }

    private func close() {
        bought()
        dismiss()
    }
}

/// What it costs now, and after the launch offer.
private struct PriceRows: View {
    let price: ProStore.Price
    let ends: Date?

    var body: some View {
        VStack(spacing: 10) {
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(price.isOnce ? "Launch offer" : "One year").font(.headline)
                    Text(price.isOnce ? "Pay once, keep it forever" : "Renews every year until you cancel").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Text(price.text).font(.title2.bold())
            }
            if price.isOnce, let later = price.later {
                Divider()
                // Must not read like a free trial, or as if buyers of the offer pay again later.
                Group {
                    if let ends {
                        Text("Offer ends \(ends.formatted(.dateTime.month(.wide).day())). New buyers then pay \(later) a year.")
                    } else {
                        Text("Offer for the first month after launch. New buyers then pay \(later) a year.")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("Pro price")
    }
}

/// The film looks on a sample photo, with a line to drag. Never on the user's own photo, which would give the look away.
private struct LookShow: View {
    @Environment(LookStore.self) private var looks
    let tapped: Look?
    @State private var chosen: Look.ID?
    @State private var small: [Look.ID: CGImage] = [:]
    @State private var large: [Look.ID: CGImage] = [:]
    /// The newest one that is ready. It stays until the next is, so that nothing blurry comes in between.
    @State private var after: CGImage?
    @State private var split = 0.35

    private var film: [Look] { looks.looks.filter { $0.group == .film } }
    /// Without one, a look that everybody notices.
    private var shown: Look? { film.first { $0.id == chosen } ?? tapped ?? film.first { $0.name == "Matinee" } }

    var body: some View {
        VStack(spacing: 12) {
            comparison
            ScrollViewReader { row in
                ScrollView(.horizontal) {
                    HStack(spacing: 10) { ForEach(film) { look in tile(look).id(look.id) } }.padding(.horizontal)
                }
                .scrollIndicators(.hidden)
                .onAppear { row.scrollTo(shown?.id, anchor: .center) }
            }
        }
        .sensoryFeedback(.selection, trigger: chosen)
        .task {
            for look in film { small[look.id] = await render(look, size: 200) }
        }
        .task(id: shown?.id) {
            guard let shown else { return }
            if large[shown.id] == nil { large[shown.id] = await render(shown, size: 1400) }
            if !Task.isCancelled, let ready = large[shown.id] { after = ready }
        }
    }

    private func tile(_ look: Look) -> some View {
        Button { chosen = look.id } label: { PhotoTile(name: look.name, sample: small[look.id], isOn: look.id == shown?.id).frame(width: 64) }
            .buttonStyle(.plain)
            .accessibilityLabel("Try \(look.name.translated)")
    }

    private var comparison: some View {
        Color.clear
            .frame(maxWidth: .infinity, minHeight: 260, maxHeight: .infinity)
            // Along the bottom, so that taller screens show more sky and never less of the house.
            .overlay(alignment: .bottom) {
                Image(.proSample).resizable()
                    // Exactly as large as the sample, whatever its own pixels are, or the photo seems to jump.
                    .overlay { if let after { Image(decorative: after, scale: 1).resizable() } }
                    .scaledToFill()
            }
            .clipped()
            // The part without the look lies on top, up to the line.
            .overlay {
                GeometryReader { area in
                    Image(.proSample).resizable().scaledToFill()
                        .frame(width: area.size.width, height: area.size.height, alignment: .bottom)
                        .clipShape(Part(share: split))
                    Rectangle().fill(.white).frame(width: 2)
                        .overlay {
                            Image(systemName: "arrow.left.and.right").font(.footnote.bold()).foregroundStyle(.black)
                                .frame(width: 34, height: 34).background(.white, in: .circle)
                        }
                        .frame(maxHeight: .infinity)
                        .position(x: area.size.width * split, y: area.size.height / 2)
                    Color.clear.contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 4).onChanged { split = min(max($0.location.x / area.size.width, 0.04), 0.96) })
                }
            }
            .clipped()
            .accessibilityElement()
            .accessibilityLabel("Before and after")
            .accessibilityValue(shown?.name.translated ?? "")
            .accessibilityIdentifier("Pro comparison")
    }

    private struct Part: Shape {
        let share: Double
        func path(in rect: CGRect) -> Path { Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width * share, height: rect.height)) }
    }

    private func render(_ look: Look, size: Double) async -> CGImage? {
        guard let cube = looks.cube(look.id), let sample = UIImage(resource: .proSample).cgImage else { return nil }
        return await Task.detached(priority: .userInitiated) {
            let edit = PhotoEdit()
            let result = edit.apply(to: CIImage(cgImage: sample).fitted(to: size), grade: Grade(edit, look: cube))
            return CIContext().createCGImage(result, from: result.extent)
        }.value
    }
}
