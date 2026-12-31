import Photos
import SwiftUI

/// The app's icon, what it may use, help, and what it is made of.
struct SettingsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(LibraryModel.self) private var library
    @Environment(LookStore.self) private var looks
    @Environment(ProStore.self) private var pro
    @State private var wanted: ProRequest?
    @State private var isRefunding = false
    /// Of the version. Enough of them open a secret look.
    @State private var taps = 0

    /// The website sends each of these on to where it lives, so that can change without a new version of the app.
    private static let website = "https://sunpier.app"
    private static let support = "help@sunpier.app"

    var body: some View {
        NavigationStack {
            Form {
                #if TRYOUT
                Section { Toggle(isOn: Bindable(pro).isLocking) { Text(verbatim: "Try the Pro lock") } }
                #endif
                if pro.isLocking {
                    Section {
                        if pro.isOwned {
                            Label {
                                Text("You have Pro")
                                switch pro.plan {
                                case .forever: Text("Paid once, yours forever")
                                case .yearly(let until, true): Text("Renews on \(until.formatted(date: .long, time: .omitted))")
                                case .yearly(let until, false): Text("Ends on \(until.formatted(date: .long, time: .omitted))")
                                case nil: EmptyView()
                                }
                            } icon: {
                                Image(systemName: "checkmark.seal.fill")
                            }
                            // Locks Pro again, to try buying it once more.
                            if pro.isTest, let purchase = pro.purchase {
                                Button { isRefunding = true } label: { Text(verbatim: "Refund this test purchase") }
                                    .refundRequestSheet(for: purchase, isPresented: $isRefunding)
                            }
                        } else {
                            Button { wanted = ProRequest {} } label: {
                                Label { Text("Get Pro") } icon: { ProBadge() }
                            }
                        }
                    }
                }
                Section("App icon") { AppIconPicker() }
                Section {
                    LabeledContent("Photos") { Text(photos) }
                    Button("Open iPhone Settings", systemImage: "gear") {
                        if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                    }
                } header: {
                    Text("Access")
                } footer: {
                    Text("Change what \(appName) may use there: Photos, and the local network to reach your cameras.")
                }
                Section("Help") {
                    if let email {
                        Link(destination: email) {
                            // The address too, for iPhones without a mail app.
                            Label {
                                Text("Contact support")
                                Text(verbatim: Self.support)
                            } icon: {
                                Image(systemName: "envelope")
                            }
                        }
                        .contextMenu { Button("Copy", systemImage: "document.on.document") { UIPasteboard.general.string = Self.support } }
                    }
                    link("What's new", "sparkles", "/new")
                    link("Which cameras work", "camera", "/cameras")
                    link("Tell us about your camera", "checkmark.seal", "/camera-report")
                    link("Report a problem", "ladybug", "/problem")
                }
                Section {
                    Label("Your photos stay on your iPhone", systemImage: "hand.raised")
                } header: {
                    Text("Privacy")
                } footer: {
                    if ProStore.isIncluded {
                        Text("\(appName) has no account, no ads and no tracking. It only talks to your cameras, over their own wifi, and to Apple if you buy something. Photos leave your iPhone only when you share them.")
                    } else {
                        Text("\(appName) has no account, no ads and no tracking. It only talks to your cameras, over their own wifi. Photos leave your iPhone only when you share them.")
                    }
                }
                Section {
                    link("Source code and license", "chevron.left.forwardslash.chevron.right", "/source")
                } header: {
                    Text("About")
                } footer: {
                    Text("Camera and brand names belong to their owners, who have no part in this app.")
                }
                Section {
                    Button(action: tapVersion) {
                        VStack(spacing: 6) {
                            Text(version)
                            if taps >= Self.tapsToUnlock { Text("🌈 You found a secret look: Rainbow. It's in All looks.").multilineTextAlignment(.center) }
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                }
                .sensoryFeedback(trigger: taps) { _, taps in taps == Self.tapsToUnlock ? .success : taps > 3 && taps < Self.tapsToUnlock ? .selection : nil }
            }
            .proSheet($wanted)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", role: .close) { dismiss() } } }
        }
    }

    private static let tapsToUnlock = 7

    private func tapVersion() {
        withAnimation(.bouncy) { taps += 1 }
        if taps == Self.tapsToUnlock { looks.unlock(.rainbow) }
    }

    private var photos: LocalizedStringKey {
        switch library.access {
        case .authorized: "All photos"
        case .limited: "Some photos"
        case .notDetermined: "Not asked yet"
        default: "Off"
        }
    }

    /// An email with what support always has to ask for. People see it before they send it.
    private var email: URL? {
        var machine = utsname()
        uname(&machine)
        let model = withUnsafeBytes(of: &machine.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        var email = URLComponents()
        email.scheme = "mailto"
        email.path = Self.support
        email.queryItems = [
            URLQueryItem(name: "subject", value: appName),
            URLQueryItem(name: "body", value: "\n\n\n\(version), \(model), iOS \(UIDevice.current.systemVersion)"),
        ]
        return email.url
    }

    private var version: String {
        let about = Bundle.main.infoDictionary
        return "\(pro.edition) \(about?["CFBundleShortVersionString"] ?? "") (\(about?["CFBundleVersion"] ?? ""))"
    }

    @ViewBuilder private func link(_ title: LocalizedStringKey, _ symbol: String, _ path: String) -> some View {
        if let page = URL(string: Self.website + path) {
            Link(destination: page) { Label(title, systemImage: symbol) }
        }
    }
}
