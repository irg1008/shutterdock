import Foundation

/// The ways a camera can send its photos.
public enum Connection: String, CaseIterable, Identifiable, Sendable {
    case wifi = "Wifi", bluetooth = "Bluetooth"

    public var id: String { rawValue }
}

/// A brand to choose from, whether the app can connect to it yet or not.
public struct Offer: Identifiable, Sendable {
    public let name: String
    /// Nil until the app can talk to its cameras.
    public let brand: Brand?
    public var id: String { name }

    public func works(with connection: Connection) -> Bool { brand?.connections.contains(connection) ?? false }

    /// The best known brands. The ones that work come first.
    public static let all = Brand.allCases.map { Offer(name: $0.name, brand: $0) }
        + ["Canon", "Sony", "OM System", "Leica", "GoPro", "DJI"].map { Offer(name: $0, brand: nil) }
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
