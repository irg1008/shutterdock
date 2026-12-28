import CameraKit
import SwiftUI

func dayTitle(_ date: Date) -> String {
    if Calendar.current.isDateInToday(date) { return "Today" }
    if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
    return date.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
}

/// Everything shown for one connected camera.
@MainActor @Observable
final class GalleryModel {
    enum Phase: Equatable {
        case connecting(String)
        case checkCamera
        case failed(String)
        case ready
    }

    enum Filter: String, CaseIterable {
        case all = "Everything", new = "Not downloaded", raw = "With RAW", video = "Videos"
    }

    struct Day: Identifiable {
        let id: Date
        var shots: [Shot]
        /// The GX8 doesn't say when its photos were taken.
        var title: String {
            id == .distantPast ? "Newest first" : dayTitle(id)
        }
    }

    struct Transfer: Equatable {
        var number: Int
        var count: Int
        var fraction: Double
        /// In bytes per second. Nil when the camera doesn't say how big the file is.
        var speed: Double?
    }

    struct Notice: Equatable {
        let text: String
        let isError: Bool
    }

    let camera: CameraID
    private(set) var phase = Phase.connecting("Reaching the camera…")
    private(set) var shots: [Shot] = []
    private(set) var days: [Day] = []
    private(set) var reachedEnd = false
    private(set) var transfer: Transfer?
    private(set) var downloaded: Set<String>
    private(set) var details: [String: ShotDetails] = [:]
    var notice: Notice?
    var selection: Set<String> = []
    var isSelecting = false {
        didSet { if !isSelecting { selection = [] } }
    }
    var filter = Filter.all {
        didSet { regroup() }
    }

    private var session: (any CameraSession)?
    private var downloadTask: Task<Void, Never>?
    private let thumbnails = NSCache<NSString, UIImage>()
    private let previews = NSCache<NSString, NSData>()
    private var downloadedKey: String { "downloaded-\(camera.rawValue)" }

    init(camera: CameraID) {
        self.camera = camera
        previews.countLimit = 12
        downloaded = Set(UserDefaults.standard.stringArray(forKey: "downloaded-\(camera.rawValue)") ?? [])
    }

    var selectedShots: [Shot] { shots.filter { selection.contains($0.id) } }

    // MARK: - Connection

    func connect() async {
        guard session == nil else { return }
        let session = ShutterDockApp.session(for: camera)
        self.session = session
        phase = .connecting("Reaching the camera…")
        shots = []
        days = []
        reachedEnd = false
        do {
            try await session.connect { [weak self] step in
                Task { @MainActor in self?.show(step) }
            }
            let first = try await session.nextShots(30)
            guard self.session === session else { return }
            append(first)
            phase = .ready
            // The connection dies when the iPhone locks itself.
            UIApplication.shared.isIdleTimerDisabled = true
        } catch {
            guard self.session === session else { return }
            await session.disconnect()
            self.session = nil
            phase = .failed(error is CancellationError ? "Connecting was stopped." : error.localizedDescription)
        }
    }

    func disconnect() async {
        downloadTask?.cancel()
        UIApplication.shared.isIdleTimerDisabled = false
        let old = session
        session = nil
        await old?.disconnect()
    }

    private func show(_ step: ConnectionStep) {
        switch phase {
        case .connecting, .checkCamera: break
        case .failed, .ready: return
        }
        switch step {
        case .reaching: phase = .connecting("Reaching the camera…")
        case .waitingForCamera: phase = .checkCamera
        case .preparing: phase = .connecting("Reading the photos…")
        }
    }

    private func check(_ error: any Error) {
        guard error as? CameraError == .connectionLost, phase == .ready else { return }
        let old = session
        session = nil
        UIApplication.shared.isIdleTimerDisabled = false
        phase = .failed(error.localizedDescription)
        Task { await old?.disconnect() }
    }

    // MARK: - Photos

    func loadMore() async {
        guard let session, !reachedEnd else { return }
        do {
            append(try await session.nextShots(30))
        } catch {
            check(error)
        }
    }

    private func append(_ more: [Shot]) {
        reachedEnd = more.isEmpty
        let known = Set(shots.map(\.id))
        shots += more.filter { !known.contains($0.id) }
        regroup()
    }

    private func regroup() {
        var days: [Day] = []
        for shot in shots where matches(shot) {
            let day = shot.date.map(Calendar.current.startOfDay) ?? .distantPast
            if let index = days.lastIndex(where: { $0.id == day }) {
                days[index].shots.append(shot)
            } else {
                days.append(Day(id: day, shots: [shot]))
            }
        }
        self.days = days
    }

    private func matches(_ shot: Shot) -> Bool {
        switch filter {
        case .all: true
        case .new: !downloaded.contains(shot.id)
        case .raw: shot.raw != nil
        case .video: shot.video != nil
        }
    }

    func cachedThumbnail(_ shot: Shot) -> UIImage? { thumbnails.object(forKey: shot.id as NSString) }

    func thumbnail(_ shot: Shot) async -> UIImage? {
        if let known = cachedThumbnail(shot) { return known }
        guard let session else { return nil }
        do {
            guard let image = await decode(try await session.thumbnail(of: shot)) else { return nil }
            thumbnails.setObject(image, forKey: shot.id as NSString)
            return image
        } catch {
            check(error)
            return nil
        }
    }

    func preview(_ shot: Shot) async -> UIImage? {
        do {
            guard let data = try await previewData(shot) else { return nil }
            return await decode(data)
        } catch {
            check(error)
            return nil
        }
    }

    /// Loads the photos around this one in advance, the next one first.
    func prepareNeighbours(of shot: Shot) async {
        let all = days.flatMap(\.shots)
        guard let index = all.firstIndex(where: { $0.id == shot.id }) else { return }
        for neighbour in [index + 1, index - 1] where all.indices.contains(neighbour) {
            // Downloads come first, since the camera sends one thing at a time.
            guard transfer == nil, !Task.isCancelled else { return }
            _ = try? await previewData(all[neighbour])
        }
    }

    private func previewData(_ shot: Shot) async throws -> Data? {
        if let known = previews.object(forKey: shot.id as NSString) { return known as Data }
        guard let data = try await session?.preview(of: shot) else { return nil }
        previews.setObject(data as NSData, forKey: shot.id as NSString)
        return data
    }

    /// How the photo was taken. Its preview may already say it, which saves asking the camera.
    func loadDetails(of shot: Shot) async {
        guard shot.video == nil, details[shot.id] == nil else { return }
        if let data = previews.object(forKey: shot.id as NSString), let known = ShotDetails(data as Data),
            known.exposure != nil {
            details[shot.id] = known
            return
        }
        guard transfer == nil, !Task.isCancelled, let session else { return }
        do { details[shot.id] = ShotDetails(try await session.beginning(of: shot)) } catch { check(error) }
    }

    private func decode(_ data: Data) async -> UIImage? { await UIImage(data: data)?.byPreparingForDisplay() }

    func toggle(_ shot: Shot) {
        if selection.remove(shot.id) == nil { selection.insert(shot.id) }
    }

    func toggle(_ day: Day) {
        let ids = Set(day.shots.map(\.id))
        if ids.isSubset(of: selection) { selection.subtract(ids) } else { selection.formUnion(ids) }
    }

    // MARK: - Downloading

    func download(_ wanted: [Shot], as format: DownloadFormat) {
        guard transfer == nil, !wanted.isEmpty, let session else { return }
        transfer = Transfer(number: 1, count: wanted.count, fraction: 0)
        notice = nil
        downloadTask = Task {
            await run(wanted, format, session)
            transfer = nil
        }
    }

    func cancelDownload() { downloadTask?.cancel() }

    private func run(_ wanted: [Shot], _ format: DownloadFormat, _ session: any CameraSession) async {
        guard await PhotoLibrary.requestAccess() else {
            notice = Notice(text: "Allow \(appName) to use Photos in Settings, then download again.", isError: true)
            return
        }
        var saved = 0
        var videos = 0
        var reduced = false
        var problem: (any Error)?
        for (index, shot) in wanted.enumerated() {
            if Task.isCancelled { break }
            transfer = Transfer(number: index + 1, count: wanted.count, fraction: 0)
            do {
                reduced = try await fetch(shot, format, session) || reduced
                saved += 1
                if shot.video != nil { videos += 1 }
                selection.remove(shot.id)
                downloaded.insert(shot.id)
                UserDefaults.standard.set(Array(downloaded), forKey: downloadedKey)
            } catch is CancellationError {
                break
            } catch {
                problem = error
                check(error)
                // Later photos can still work when only this one was refused.
                if self.session == nil { break }
            }
        }
        regroup()
        finish(saved: saved, videos: videos, of: wanted.count, reduced: reduced, problem: problem)
    }

    private func finish(saved: Int, videos: Int, of count: Int, reduced: Bool, problem: (any Error)?) {
        let result = "\(countText(saved, videos: videos)) saved"
        if let problem {
            notice = Notice(text: "\(result), \(count - saved) left. \(problem.localizedDescription)", isError: true)
        } else if saved < count {
            notice = Notice(text: "Stopped. \(result).", isError: false)
        } else if reduced, camera == .x30 {
            notice = Notice(
                text: "\(result), but smaller than the originals. Turn off RESIZE IMAGE FOR SMARTPHONE on the X30.",
                isError: true
            )
        } else {
            notice = Notice(text: result, isError: false)
        }
        if saved == count { isSelecting = false }
    }

    /// Download one photo and save it to Photos. Returns whether the camera sent a smaller copy.
    private func fetch(_ shot: Shot, _ format: DownloadFormat, _ session: any CameraSession) async throws -> Bool {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = shot.files(for: format)
        var urls: [URL] = []
        var reduced = false
        for (index, file) in files.enumerated() {
            let start = ContinuousClock.now
            let result = try await session.download(file, to: folder) { [weak self] fraction in
                let seconds = (ContinuousClock.now - start) / .seconds(1)
                let speed = file.size.map { fraction * Double($0) / max(seconds, 0.001) }
                Task { @MainActor in
                    let total = (Double(index) + fraction) / Double(files.count)
                    if let known = self?.transfer?.fraction, total > known {
                        self?.transfer?.fraction = total
                        self?.transfer?.speed = speed
                    }
                }
            }
            urls.append(result.url)
            reduced = reduced || result.isReduced
        }
        try await PhotoLibrary.save(urls, from: camera.name)
        return reduced
    }
}
