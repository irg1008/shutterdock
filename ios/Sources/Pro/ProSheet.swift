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
        NavigationStack {
            GeometryReader { space in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // Takes the room that is left, so that nothing stays empty.
                        LookShow(tapped: look)
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Every film look", systemImage: "film")
                            Label("Edit many photos at once", systemImage: "photo.stack")
                        }
                        .labelStyle(ProLine())
                        if let price = pro.price { ProTicket(price: price, ends: pro.offerEnds) }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 12)
                    .frame(minHeight: space.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .navigationTitle("\(appName) Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", role: .close) { dismiss() } } }
            .safeAreaBar(edge: .bottom) { buttons }
        }
        .interactiveDismissDisabled(isBusy)
        .task {
            await pro.load()
            hasLoaded = true
        }
        .alert("\(appName) Pro", isPresented: Binding { message != nil } set: { _ in message = nil }) {
            Button("OK") {}
        } message: {
            Text(message ?? "")
        }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            if hasLoaded, pro.price == nil {
                Text("The App Store can't be reached right now. Try again later.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Button {
                Task { await buy() }
            } label: {
                Group {
                    if isBusy { ProgressView() } else if let price = pro.price { Text("Get Pro for \(price.text)") } else { Text("Get Pro") }
                }
                .font(.headline).frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.glassProminent)
            .disabled(isBusy || pro.offered == nil)
            Text("Everything else stays free.").font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 18) {
                Button("Restore purchases") { Task { await restore() } }.disabled(isBusy)
                if let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") { Link("Terms", destination: terms) }
                if let privacy = URL(string: "https://github.com/irg1008/shutterdock/blob/main/docs/privacy.md") { Link("Privacy", destination: privacy) }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private func buy() async {
        guard let product = pro.offered else { return }
        isBusy = true
        defer { isBusy = false }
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

/// The price, as a ticket.
private struct ProTicket: View {
    let price: ProStore.Price
    let ends: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(price.isOnce ? "Launch price" : "One year").font(.caption.weight(.semibold))
                    Text(price.isOnce ? "Pay once, yours forever" : "Renews every year until you cancel").font(.subheadline)
                }
                Spacer()
                Text(price.text).font(.largeTitle.bold()).minimumScaleFactor(0.6).lineLimit(1)
            }
            if price.isOnce, let later = price.later {
                Line().stroke(style: StrokeStyle(lineWidth: 1.5, dash: [5, 5])).frame(height: 1)
                    .overlay(alignment: .leading) { bite.offset(x: -25) }
                    .overlay(alignment: .trailing) { bite.offset(x: 25) }
                Group {
                    if let ends {
                        Text("Until \(ends.formatted(date: .long, time: .omitted)). Then \(later) a year.")
                    } else {
                        Text("Only in the first month. Then \(later) a year.")
                    }
                }
                .font(.footnote)
            }
        }
        .foregroundStyle(.black)
        .padding(16)
        .background(.orange, in: .rect(cornerRadius: 20))
        .compositingGroup()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("Pro price")
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path { Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) } }
    }

    /// Cut out of both sides of the ticket, where it would tear.
    private var bite: some View { Circle().frame(width: 18, height: 18).blendMode(.destinationOut) }
}

private struct ProLine: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon.foregroundStyle(.orange).frame(width: 28)
            configuration.title
        }
    }
}

/// The film looks on a sample photo, with a line to drag. Never on the user's own photo, which would give the look away.
private struct LookShow: View {
    @Environment(LookStore.self) private var looks
    let tapped: Look?
    @State private var chosen: Look.ID?
    @State private var small: [Look.ID: CGImage] = [:]
    @State private var large: [Look.ID: CGImage] = [:]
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
                .padding(.horizontal, -16)
                .onAppear { row.scrollTo(shown?.id, anchor: .center) }
            }
        }
        .sensoryFeedback(.selection, trigger: chosen)
        .task {
            for look in film { small[look.id] = await render(look, size: 200) }
        }
        .task(id: shown?.id) {
            guard let shown, large[shown.id] == nil else { return }
            large[shown.id] = await render(shown, size: 1400)
        }
    }

    private func tile(_ look: Look) -> some View {
        Button { chosen = look.id } label: { PhotoTile(name: look.name, sample: small[look.id], isOn: look.id == shown?.id).frame(width: 64) }
            .buttonStyle(.plain)
            .accessibilityLabel("Try \(look.name.translated)")
    }

    private var comparison: some View {
        Color.clear
            .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
            .overlay { Image(.proSample).resizable().scaledToFill() }
            .overlay {
                if let shown, let after = large[shown.id] ?? small[shown.id] {
                    Image(decorative: after, scale: 1).resizable().scaledToFill()
                }
            }
            .clipped()
            // The part without the look lies on top, up to the line.
            .overlay {
                GeometryReader { area in
                    Image(.proSample).resizable().scaledToFill()
                        .frame(width: area.size.width, height: area.size.height)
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
            .overlay(alignment: .topLeading) { tag(Text("Before")) }
            .overlay(alignment: .topTrailing) { if let shown { tag(Text(shown.name.translated)) } }
            .clipShape(.rect(cornerRadius: 20))
            .accessibilityElement()
            .accessibilityLabel("Before and after")
            .accessibilityValue(shown?.name.translated ?? "")
            .accessibilityIdentifier("Pro comparison")
    }

    private struct Part: Shape {
        let share: Double
        func path(in rect: CGRect) -> Path { Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width * share, height: rect.height)) }
    }

    private func tag(_ text: Text) -> some View {
        text.font(.caption.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.black.opacity(0.55), in: .capsule)
            .padding(10)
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
