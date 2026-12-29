import Foundation

/// Cameras of a brand that belong together, by the name photographers know. CAMERAS.md has the same list.
public struct Series: Identifiable, Sendable {
    public enum Status: Equatable, Sendable {
        /// With the model that was tried for real.
        case tested(String)
        /// The app can talk to these, but nobody has confirmed one yet.
        case untried
        case soon
    }

    public let name: String
    public let status: Status
    public var id: String { name }
}

/// A brand to choose from, whether the app can connect to it yet or not.
public struct Offer: Identifiable, Sendable {
    public let name: String
    /// Nil until the app can talk to its cameras.
    public let brand: Brand?
    public let series: [Series]
    public var id: String { name }

    /// The best known brands. The ones that work come first.
    public static let all = Brand.allCases.map { Offer(name: $0.name, brand: $0, series: $0.series) } + [
        ("Canon", "EOS R, EOS, PowerShot"), ("Sony", "Alpha, RX, ZV"), ("OM System", "OM, Tough"), ("Olympus", "OM-D, PEN, Tough"), ("Leica", "M, Q, SL"), ("GoPro", "HERO, MAX"),
        ("DJI", "Osmo"),
    ].map { Offer(name: $0.0, brand: nil, series: [Series(name: $0.1, status: .soon)]) }
}

private extension Brand {
    var series: [Series] {
        switch self {
        case .fujifilm: [Series(name: "X compacts", status: .tested("X30")), Series(name: "X mirrorless", status: .untried)]
        case .nikon:
            [
                Series(name: "D series", status: .tested("D5300")), Series(name: "Nikon 1", status: .tested("1 V3")),
                Series(name: "Z series", status: .soon),
            ]
        case .panasonic: [Series(name: "Lumix G", status: .tested("GX8")), Series(name: "Lumix S", status: .soon)]
        }
    }
}

/// Files chosen together, with the RAW and the JPEG of the same photo joined.
public func joinedByName(_ files: [URL]) -> [[URL]] {
    var groups: [String: [URL]] = [:]
    var order: [String] = []
    for file in files {
        let kind = file.pathExtension.uppercased()
        // A video can have the name of a photo and still be something else.
        let isVideo = CameraFile.videoExtensions.contains(kind)
        let name = file.deletingPathExtension().path.uppercased() + (isVideo ? "." + kind : "")
        if groups[name] == nil { order.append(name) }
        groups[name, default: []].append(file)
    }
    return order.flatMap { name -> [[URL]] in
        let group = groups[name] ?? []
        let isPair = group.count == 2 && group.count(where: isJPEG) == 1
        // The JPEG first, as Photos expects.
        return isPair ? [group.sorted { isJPEG($0) && !isJPEG($1) }] : group.map { [$0] }
    }
}

private func isJPEG(_ file: URL) -> Bool { ["JPG", "JPEG"].contains(file.pathExtension.uppercased()) }
