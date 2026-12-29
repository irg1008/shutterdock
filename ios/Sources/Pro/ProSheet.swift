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
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    LookComparison(look: look)
                    if let product = pro.offered { ProTicket(product: product) }
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Every film look", systemImage: "film")
                        Label("Edit many photos at once", systemImage: "photo.stack")
                        Text("Everything else stays free.").font(.footnote).foregroundStyle(.secondary)
                    }
                    .labelStyle(ProLine())
                }
                .padding([.horizontal, .bottom])
            }
            .scrollBounceBehavior(.basedOnSize)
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
            if hasLoaded, pro.offered == nil {
                Text("The App Store can't be reached right now. Try again later.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Button {
                Task { await buy() }
            } label: {
                Group { if isBusy { ProgressView() } else { Text("Get Pro") } }.font(.headline).frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.glassProminent)
            .disabled(isBusy || pro.offered == nil)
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
    @Environment(ProStore.self) private var pro
    let product: Product

    private var isOnce: Bool { product.subscription == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isOnce ? "Launch price" : "One year").font(.caption.weight(.semibold))
                    Text(isOnce ? "Pay once, yours forever" : "Renews every year until you cancel").font(.subheadline)
                }
                Spacer()
                Text(product.displayPrice).font(.largeTitle.bold()).minimumScaleFactor(0.6).lineLimit(1)
            }
            if isOnce, let yearly = pro.yearly {
                Line().stroke(style: StrokeStyle(lineWidth: 1.5, dash: [5, 5])).frame(height: 1)
                    .overlay(alignment: .leading) { bite.offset(x: -25) }
                    .overlay(alignment: .trailing) { bite.offset(x: 25) }
                Group {
                    if let end = pro.offerEnds {
                        Text("Until \(end.formatted(date: .long, time: .omitted)). Then \(yearly.displayPrice) a year.")
                    } else {
                        Text("After the launch, \(yearly.displayPrice) a year.")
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

/// A sample photo without and with a look, with a line to drag between them. Never the user's own photo.
private struct LookComparison: View {
    @Environment(LookStore.self) private var looks
    let look: Look?
    @State private var after: CGImage?
    @State private var split = 0.5

    private var shown: Look? { look ?? looks.looks.first { $0.group == .film } }

    var body: some View {
        Color.clear
            .aspectRatio(1.4, contentMode: .fit)
            .overlay { Image(.proSample).resizable().scaledToFill() }
            .overlay {
                if let after {
                    Image(decorative: after, scale: 1).resizable().scaledToFill()
                        .mask { GeometryReader { area in Rectangle().offset(x: area.size.width * split) } }
                }
            }
            .overlay {
                GeometryReader { area in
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
            .task { after = await render() }
    }

    private func tag(_ text: Text) -> some View {
        text.font(.caption.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.black.opacity(0.55), in: .capsule)
            .padding(10)
    }

    private func render() async -> CGImage? {
        guard let shown, let cube = looks.cube(shown.id), let sample = UIImage(resource: .proSample).cgImage else { return nil }
        return await Task.detached(priority: .userInitiated) {
            let edit = PhotoEdit()
            let result = edit.apply(to: CIImage(cgImage: sample), grade: Grade(edit, look: cube))
            return CIContext().createCGImage(result, from: result.extent)
        }.value
    }
}
