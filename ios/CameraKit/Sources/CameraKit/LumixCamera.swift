import Foundation

/// Panasonic GX8: web requests to control it, and UPnP to list the photos.
actor LumixCamera: CameraSession {
    private static let deviceID = "4D454930-0100-1000-8001-0A1B2C3D4E5F"
    /// The camera may list different files depending on which app it thinks is asking.
    private static let clients = ["LumixLink4.0", "LumixLink2.0"]
    /// The camera returns at most 50 items per request.
    private static let page = 50

    private let endpoint: Endpoint
    private let session: URLSession
    private let turn = Turnstile()
    /// Oldest first, as the camera lists them. Everything from here on is already read.
    private var remaining = 0
    private var client = clients[0]
    private var ready: [Shot] = []
    private var orientations: [String: Int] = [:]

    init(_ endpoint: Endpoint) {
        self.endpoint = endpoint
        session = URLSession(configuration: Self.configuration)
    }

    private static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.allowsCellularAccess = false
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForRequest = 30
        configuration.httpMaximumConnectionsPerHost = 1
        return configuration
    }

    func connect(step: @escaping @Sendable (ConnectionStep) -> Void) async throws {
        await turn.enter()
        defer { turn.leave() }
        step(.reaching)
        ready = []
        try await reach()
        try await askForAccess(step: step)
        step(.preparing)
        _ = try await command(["mode": "camcmd", "value": "playmode"])
        try await Task.sleep(for: .seconds(1))
        _ = try await command(["mode": "get_content_info"])
        try await chooseClient()
    }

    func nextShots(_ limit: Int) async throws -> [Shot] {
        await turn.enter()
        defer { turn.leave() }
        while ready.count < limit, remaining > 0 {
            try Task.checkCancellation()
            let start = max(0, remaining - Self.page)
            let items = try await browse(start: start, count: remaining - start).items
            remaining = start
            ready += items.reversed().compactMap(shot)
        }
        return ready.takeFirst(limit)
    }

    func thumbnail(of shot: Shot) async throws -> Data { try await small(shot.thumbnail, of: shot) }
    func preview(of shot: Shot) async throws -> Data { try await small(shot.preview ?? shot.thumbnail, of: shot) }

    func beginning(of shot: Shot) async throws -> Data {
        await turn.enter()
        defer { turn.leave() }
        try Task.checkCancellation()
        return try await start(of: shot)
    }

    private func start(of shot: Shot) async throws -> Data {
        guard let url = (shot.jpeg ?? shot.raw)?.url else { throw CameraError.refused("details") }
        var request = URLRequest(url: url)
        request.setValue("bytes=0-\(beginningLength - 1)", forHTTPHeaderField: "Range")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            // The camera may ignore the range and send everything, so stop once there is enough.
            defer { bytes.task.cancel() }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard [200, 206].contains(status) else { throw CameraError.refused("\(status)") }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count == beginningLength { break }
            }
            return data
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw CameraError.connectionLost
        }
    }

    func download(
        _ file: CameraFile, to folder: URL, progress: @escaping ProgressHandler
    ) async throws -> DownloadedFile {
        guard case .url(let url) = file.location else { throw CameraError.refused("file") }
        await turn.enter(first: true)
        defer { turn.leave() }
        try Task.checkCancellation()
        if file.isFromRAW {
            // The whole file comes first, because the camera may ignore requests for a part of it.
            let raw = CameraFile(kind: .raw, name: url.lastPathComponent, size: nil, location: file.location)
            let parts = folder.appending(path: "original")
            try FileManager.default.createDirectory(at: parts, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: parts) }
            let original = try await fetchWhole(raw, url, to: parts, progress: progress)
            let handle = try FileHandle(forReadingFrom: original)
            defer { try? handle.close() }
            return try await makeJPEG(file, to: folder, progress: { _ in }) { offset, length in
                try handle.seek(toOffset: UInt64(offset))
                return try handle.read(upToCount: length) ?? Data()
            } original: { _ in original }
        }
        return DownloadedFile(url: try await fetchWhole(file, url, to: folder, progress: progress), isReduced: false)
    }

    private func fetchWhole(
        _ file: CameraFile, _ url: URL, to folder: URL, progress: @escaping ProgressHandler
    ) async throws -> URL {
        let target = file.destination(in: folder)
        try await HTTPDownload(name: file.name, target: target, progress: progress)
            .run(url, configuration: Self.configuration)
        let handle = try FileHandle(forReadingFrom: target)
        defer { try? handle.close() }
        try file.checkStart(try handle.read(upToCount: 16) ?? Data())
        return target
    }

    func size(of file: CameraFile) async throws -> Int? {
        if let size = file.size { return size }
        guard let url = file.url else { return nil }
        await turn.enter()
        defer { turn.leave() }
        try Task.checkCancellation()
        do {
            // Only the start of the answer matters.
            let (bytes, response) = try await session.bytes(for: URLRequest(url: url))
            bytes.task.cancel()
            return (response as? HTTPURLResponse)?.statusCode == 200 ? response.fileSize.map(Int.init) : nil
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw CameraError.connectionLost
        }
    }

    func disconnect() async {
        await turn.enter()
        defer { turn.leave() }
        _ = try? await command(["mode": "camcmd", "value": "recmode"], timeout: 3)
    }

    // MARK: - Control

    private func reach() async throws {
        let deadline = ContinuousClock.now + .seconds(endpoint.patience)
        while true {
            do {
                _ = try await command(["mode": "getstate"], timeout: 5)
                return
            } catch {
                try Task.checkCancellation()
                if ContinuousClock.now > deadline { throw CameraError.unreachable }
            }
            try await Task.sleep(for: .seconds(1))
        }
    }

    private func askForAccess(step: @Sendable (ConnectionStep) -> Void) async throws {
        for attempt in 0..<60 {
            let reply = try await command([
                "mode": "accctrl", "type": "req_acc", "value": Self.deviceID, "value2": "ShutterDock",
            ])
            let code = reply.firstMatch(of: /<result>\s*(\w+)/).map { String($0.1) }
                ?? reply.split(separator: ",").first.map(String.init) ?? ""
            guard ["ok_under_research", "err_reject", "err_busy"].contains(code) else {
                // "ok,<camera>,<function>,<security>"
                let fields = reply.split(separator: ",", omittingEmptySubsequences: false)
                if fields.count > 2, fields[2].trimmingCharacters(in: .whitespaces) != "remote" {
                    throw CameraError.wrongMode(
                        String(localized: "The GX8 is in \(String(fields[2])) mode. End its wifi connection, then choose New Connection > Remote Shooting & View.", bundle: .main)
                    )
                }
                return
            }
            if attempt == 0 { step(.waitingForCamera) }
            try await Task.sleep(for: .seconds(1))
        }
        throw CameraError.notAllowed
    }

    private func command(_ query: KeyValuePairs<String, String>, timeout: Double = 15) async throws -> String {
        var parts = URLComponents()
        parts.scheme = "http"
        parts.host = endpoint.host
        parts.port = Int(endpoint.port)
        parts.path = "/cam.cgi"
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = parts.url else { throw CameraError.refused("address") }
        return String(decoding: try await fetch(URLRequest(url: url, timeoutInterval: timeout)), as: UTF8.self)
    }

    // MARK: - Photos

    /// Picks whichever client name makes the camera list the most files.
    private func chooseClient() async throws {
        var best = (client: Self.clients[0], files: -1, total: 0)
        for candidate in Self.clients {
            client = candidate
            guard let total = try? await browse(start: 0, count: 1).total else { continue }
            let start = max(0, total - Self.page)
            guard let items = try? await browse(start: start, count: total - start).items else { continue }
            let files = items.reduce(0) { $0 + $1.links.count }
            if files > best.files { best = (candidate, files, total) }
        }
        guard best.files >= 0 else { throw CameraError.connectionLost }
        client = best.client
        remaining = best.total
    }

    private func browse(start: Int, count: Int) async throws -> (items: [ListedItem], total: Int) {
        guard let url = URL(string: "http://\(endpoint.host):\(endpoint.listPort)/Server0/CDS_control") else {
            throw CameraError.refused("address")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        request.setValue(
            "\"urn:schemas-upnp-org:service:ContentDirectory:1#Browse\"", forHTTPHeaderField: "SOAPAction"
        )
        request.setValue("Panasonic Android/1 DM-CP", forHTTPHeaderField: "User-Agent")
        request.httpBody = Data(
            """
            <?xml version="1.0" encoding="utf-8"?>
            <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
            <s:Body><u:Browse xmlns:u="urn:schemas-upnp-org:service:ContentDirectory:1" xmlns:pana="urn:schemas-panasonic-com:pana">
            <ObjectID>0</ObjectID><BrowseFlag>BrowseDirectChildren</BrowseFlag><Filter>*</Filter>
            <StartingIndex>\(start)</StartingIndex><RequestedCount>\(count)</RequestedCount><SortCriteria></SortCriteria>
            <pana:X_FromCP>\(client)</pana:X_FromCP></u:Browse></s:Body></s:Envelope>
            """.utf8
        )
        let reply = ListParser.parse(try await fetch(request))
        guard let listing = reply.fields["Result"] else { throw CameraError.refused("photo list") }
        return (ListParser.parse(Data(listing.utf8)).items, Int(reply.fields["TotalMatches"] ?? "") ?? 0)
    }

    private func shot(_ item: ListedItem) -> Shot? {
        var thumbnail, preview: URL?
        var jpeg, raw, video: CameraFile?
        for link in item.links {
            // Only ever contact the camera, whatever the list says.
            guard let url = URL(string: link), url.scheme == "http", url.host() == endpoint.host else { continue }
            let name = url.lastPathComponent.uppercased()
            // The GX800 lists AVCHD videos as photos that don't exist, with 12 digits instead of 7.
            // Seen in https://github.com/klausweiss/lumix-upnp-dump.
            if name.wholeMatch(of: /D[A-Z]\d{12}\.JPG/) != nil { continue }
            if CameraFile.videoExtensions.contains(url.pathExtension.uppercased()) {
                // Like photos, the original's name starts with DO. Any other copy is only a fallback.
                if video == nil || name.hasPrefix("DO") {
                    video = CameraFile(kind: .video, name: name, size: item.sizes[link], location: .url(url))
                }
                continue
            }
            if CameraFile.rawExtensions.contains(url.pathExtension.uppercased()) {
                raw = CameraFile(kind: .raw, name: name, size: nil, location: .url(url))
            } else if name.hasPrefix("DT") {
                thumbnail = url
            } else if name.hasPrefix("DL") {
                preview = url
            } else if ["JPG", "JPEG"].contains(url.pathExtension.uppercased()) {
                jpeg = CameraFile(kind: .jpeg, name: name, size: nil, location: .url(url))
            }
        }
        guard let main = video ?? jpeg ?? raw, case .url(let fallback) = main.location else { return nil }
        let name = fallback.deletingPathExtension().lastPathComponent
        return Shot(
            id: name, name: name, date: nil, width: nil, height: nil, jpeg: jpeg, raw: raw, video: video,
            // A whole video is no thumbnail.
            thumbnail: (thumbnail ?? preview ?? (video == nil ? fallback : nil)).map { .url($0) }, preview: (preview ?? jpeg?.url).map { .url($0) }
        )
    }

    /// Only the original is sure to say how the camera was held.
    private func orientation(of shot: Shot) async throws -> Int {
        if let known = orientations[shot.id] { return known }
        var found = 1
        do { found = try await start(of: shot).exifOrientation ?? 1 } catch CameraError.refused {}
        orientations[shot.id] = found
        return found
    }

    private func small(_ location: CameraFile.Location?, of shot: Shot) async throws -> Data {
        guard case .url(let url) = location else { throw CameraError.refused("thumbnail") }
        await turn.enter()
        defer { turn.leave() }
        try Task.checkCancellation()
        let data = try await fetch(URLRequest(url: url))
        // Nothing to look up when the picture already says it was turned.
        if let known = data.exifOrientation, known > 1 { return data }
        return data.oriented(try await orientation(of: shot))
    }

    private func fetch(_ request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { throw CameraError.refused("\(status)") }
            return data
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw CameraError.connectionLost
        }
    }
}

private extension CameraFile {
    var url: URL? {
        if case .url(let url) = location { url } else { nil }
    }
}

struct ListedItem {
    var links: [String] = []
    /// In bytes, for the links where the camera says it.
    var sizes: [String: Int] = [:]
}

/// Reads both the camera's reply and the photo list inside it.
private final class ListParser: NSObject, XMLParserDelegate {
    private(set) var items: [ListedItem] = []
    private(set) var fields: [String: String] = [:]
    private var text = ""
    private var size: Int?

    static func parse(_ data: Data) -> ListParser {
        let list = ListParser()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = list
        parser.parse()
        return list
    }

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String]
    ) {
        text = ""
        if name == "res" { size = attributes["size"].flatMap { Int($0) } }
        if name == "item" { items.append(ListedItem()) }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "res", !items.isEmpty {
            let link = text.trimmingCharacters(in: .whitespacesAndNewlines)
            items[items.count - 1].links.append(link)
            items[items.count - 1].sizes[link] = size
        } else {
            fields[name] = text
        }
        text = ""
    }
}
