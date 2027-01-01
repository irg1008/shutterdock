import CameraKit
import Photos
import SwiftUI

func dayTitle(_ date: Date) -> String {
    if Calendar.current.isDateInToday(date) { return String(localized: "Today") }
    if Calendar.current.isDateInYesterday(date) { return String(localized: "Yesterday") }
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
            id == .distantPast ? String(localized: "Newest first") : dayTitle(id)
        }
    }

    struct Transfer: Equatable {
        var number = 1
        var count: Int
        /// Bytes of the files that are done, of the current one, and of the ones that follow.
        var finished = 0
        var current = 0
        var currentTotal = 0
        var rest = 0
        /// False while some sizes are only estimates.
        var isExact = true
        var done: Int { finished + current }
        var total: Int { finished + max(current, currentTotal) + rest }
        var fraction: Double { total > 0 ? Double(done) / Double(total) : 0 }
        /// In bytes per second. Nil when the camera doesn't say how big the file is.
        var speed: Double?
        var isReconnecting = false
    }

    /// What to get the first time, when nothing says which photos are new.
    enum Start { case latestDay, newest, everything }

    struct Notice: Equatable {
        let text: String
        let isError: Bool
        /// The ids in Photos of what was just downloaded.
        var photos: [String] = []
    }

    let brand: Brand
    /// Such as "Nikon D5300", once the camera or a photo says it.
    private(set) var cameraName: String?
    private(set) var phase = Phase.connecting(String(localized: "Reaching the camera…"))
    private(set) var shots: [Shot] = []
    private(set) var days: [Day] = []
    private(set) var reachedEnd = false
    private(set) var transfer: Transfer?
    /// How many photos the camera has listed so far, while looking for the new ones.
    private(set) var listed: Int?
    private(set) var downloaded: Set<String>
    private(set) var details: [String: ShotDetails] = [:]
    /// The newest photos when everything new was last downloaded. Empty before the first time.
    private(set) var seen: Set<String>
    /// The id in Photos of each download.
    private var saved: [String: String]
    var asksStart = false
    var notice: Notice?
    var selection: Set<String> = []
    var isSelecting = false {
        didSet { if !isSelecting { selection = [] } }
    }
    var filter = Filter.all {
        didSet { regroup() }
    }

    private var session: (any CameraSession)?
    private var sizes: [CameraFile: Int] = [:]
    /// The file being downloaded.
    private var current: CameraFile?
    private var downloadTask: Task<Void, Never>?
    private let thumbnails = NSCache<NSString, UIImage>()
    private let previews = NSCache<NSString, NSData>()
    private var pageTask: Task<Void, any Error>?
    private var downloadedKey: String { "downloaded-\(brand.rawValue)" }
    private var seenKey: String { "seen-\(brand.rawValue)" }
    private var savedKey: String { "saved-\(brand.rawValue)" }

    init(brand: Brand) {
        self.brand = brand
        previews.countLimit = 12
        let defaults = UserDefaults.standard
        downloaded = Set(defaults.stringArray(forKey: "downloaded-\(brand.rawValue)") ?? [])
        seen = Set(defaults.stringArray(forKey: "seen-\(brand.rawValue)") ?? [])
        saved = defaults.dictionary(forKey: "saved-\(brand.rawValue)") as? [String: String] ?? [:]
    }

    var title: String { cameraName ?? brand.name }
    var isBusy: Bool { transfer != nil || listed != nil }
    var selectedShots: [Shot] { shots.filter { selection.contains($0.id) } }

    // MARK: - Connection

    /// The photo on screen. Here, so that it stays open when the phone is folded.
    var opened: Shot?

    /// Returns whether it's a new connection, and not a return to this screen.
    @discardableResult
    func connect() async -> Bool {
        guard session == nil else { return false }
        let session = SunpierApp.session(for: brand)
        self.session = session
        phase = .connecting(String(localized: "Reaching the camera…"))
        shots = []
        days = []
        reachedEnd = false
        do {
            try await session.connect { [weak self] step in
                Task { @MainActor in self?.show(step) }
            }
            let first = try await session.nextShots(30)
            guard self.session === session else { return false }
            append(first)
            phase = .ready
            // The connection dies when the iPhone locks itself.
            UIApplication.shared.isIdleTimerDisabled = true
            let name = try? await session.model(from: first.first { $0.video == nil })
            guard self.session === session else { return false }
            if let name { cameraName = name }
            return true
        } catch {
            guard self.session === session else { return false }
            await session.disconnect()
            self.session = nil
            phase = .failed(error is CancellationError ? String(localized: "Connecting was stopped.") : error.localizedDescription)
            return false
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
        case .reaching: phase = .connecting(String(localized: "Reaching the camera…"))
        case .waitingForCamera: phase = .checkCamera
        case .preparing: phase = .connecting(String(localized: "Reading the photos…"))
        }
    }

    private func check(_ error: any Error, isFinal: Bool = false) {
        guard error as? CameraError == .connectionLost, phase == .ready else { return }
        // A download connects again by itself.
        guard isFinal || transfer == nil else { return }
        let old = session
        session = nil
        UIApplication.shared.isIdleTimerDisabled = false
        phase = .failed(error.localizedDescription)
        Task { await old?.disconnect() }
    }

    // MARK: - Photos

    func loadMore() async {
        do { try await loadPage() } catch { check(error) }
    }

    /// Scrolling and looking for new photos can both ask for the next page, which should come once.
    private func loadPage() async throws {
        if let pageTask { return try await pageTask.value }
        guard let session, !reachedEnd else { return }
        let known = Set(shots.map(\.id))
        let task = Task {
            var more = try await session.nextShots(30)
            // After connecting again, the camera starts from the newest photo.
            while !more.isEmpty, more.allSatisfy({ known.contains($0.id) }) { more = try await session.nextShots(30) }
            if self.session === session { append(more) }
        }
        pageTask = task
        defer { pageTask = nil }
        try await task.value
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
            let image = await decode(data)
            // Kept, a damaged one would come back every time.
            if image == nil { previews.removeObject(forKey: shot.id as NSString) }
            return image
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
            guard !isBusy, !Task.isCancelled else { return }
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
        guard !isBusy, !Task.isCancelled, let session else { return }
        do { details[shot.id] = ShotDetails(try await session.beginning(of: shot)) } catch { check(error) }
    }

    /// iOS can refuse to prepare a picture, for example when memory is short, and still show it.
    private func decode(_ data: Data) async -> UIImage? {
        guard let image = UIImage(data: data) else { return nil }
        return await image.byPreparingForDisplay() ?? image
    }

    func toggle(_ shot: Shot) {
        if selection.remove(shot.id) == nil { selection.insert(shot.id) }
    }

    func toggle(_ day: Day) {
        let ids = Set(day.shots.map(\.id))
        if ids.isSubset(of: selection) { selection.subtract(ids) } else { selection.formUnion(ids) }
    }

    // MARK: - Downloading

    func download(_ wanted: [Shot], as format: DownloadFormat) {
        guard !isBusy, !wanted.isEmpty, let session else { return }
        transfer = Transfer(count: wanted.count)
        notice = nil
        downloadTask = Task {
            _ = await run(wanted, format, session)
            transfer = nil
        }
    }

    func cancelDownload() { downloadTask?.cancel() }

    func isSaved(_ shot: Shot) -> Bool { saved[shot.id] != nil }

    /// Nil when it was never downloaded, or was deleted from Photos since.
    func savedVideo(_ shot: Shot) -> PHAsset? {
        saved[shot.id].flatMap { PHAsset.fetchAssets(withLocalIdentifiers: [$0], options: nil).firstObject }
    }

    // MARK: - Everything new

    /// The new photos listed so far, and whether that is all of them.
    var new: (shots: [Shot], isComplete: Bool) {
        let fresh = shots.before(seen)
        let unsaved = (fresh ?? shots[...]).filter { !downloaded.contains($0.id) }
        return (unsaved, fresh != nil || reachedEnd)
    }

    /// Without a start, this gets what was taken since the last time.
    func downloadNew(from start: Start? = nil, as format: DownloadFormat) {
        guard !isBusy, let session else { return }
        if start == nil, seen.isEmpty { return asksStart = true }
        notice = nil
        listed = shots.count
        downloadTask = Task { await getNew(from: start, format, session) }
    }

    private func getNew(from start: Start?, _ format: DownloadFormat, _ session: any CameraSession) async {
        let wanted: [Shot]?
        do {
            wanted = try await findNew(from: start)
            listed = nil
        } catch {
            listed = nil
            check(error)
            if !(error is CancellationError) { notice = Notice(text: error.localizedDescription, isError: true) }
            return
        }
        guard let wanted else {
            asksStart = true
            return
        }
        guard !wanted.isEmpty else {
            notice = Notice(text: String(localized: "Nothing new on the camera"), isError: false)
            rememberSeen()
            return
        }
        transfer = Transfer(count: wanted.count)
        // After a stop or a problem, the next time still offers what is missing.
        if await run(wanted, format, session) { rememberSeen() }
        transfer = nil
    }

    /// Nil when the last photos seen aren't on the card and it holds too much to download without asking.
    private func findNew(from start: Start?) async throws -> [Shot]? {
        while true {
            try Task.checkCancellation()
            guard session != nil else { throw CameraError.connectionLost }
            var found: ArraySlice<Shot>?
            switch start {
            case nil:
                found = shots.before(seen)
                if found == nil, shots.count >= 300 { return nil }
            case .latestDay:
                let day = shots.first?.date.map(Calendar.current.startOfDay)
                let end = shots.firstIndex { $0.date.map(Calendar.current.startOfDay) != day }
                found = end.map { shots[..<$0] }
            case .newest: found = shots.count >= 20 ? shots.prefix(20) : nil
            case .everything: break
            }
            if let wanted = found ?? (reachedEnd ? shots[...] : nil) {
                return wanted.filter { !downloaded.contains($0.id) }
            }
            try await loadPage()
            listed = shots.count
        }
    }

    /// Several, since the newest one may be deleted on the camera. Two cameras of a brand share the list.
    private func rememberSeen() {
        let newest = shots.prefix(50).map(\.id)
        let earlier = UserDefaults.standard.stringArray(forKey: seenKey) ?? []
        let all = Array((newest + earlier.filter { !newest.contains($0) }).prefix(500))
        seen = Set(all)
        UserDefaults.standard.set(all, forKey: seenKey)
    }

    /// Returns whether everything was saved.
    private func run(_ wanted: [Shot], _ format: DownloadFormat, _ session: any CameraSession) async -> Bool {
        guard await PhotoLibrary.requestAccess() else {
            notice = Notice(text: String(localized: "Allow \(appName) to use Photos in Settings, then download again."), isError: true)
            return false
        }
        var count = 0
        var videos = 0
        var photos: [String] = []
        var reduced = false
        var problem: (any Error)?
        let sizes = wanted.map { sized($0.files(for: format)) }
        transfer = Transfer(count: wanted.count, isExact: sizes.joined().allSatisfy { $0.size != nil })
        let background = BackgroundDownload.shared
        background.start(String(localized: "Photos from \(title)")) { [weak self] in self?.cancelDownload() }
        defer { background.finish(isComplete: count == wanted.count) }
        var index = 0
        var lost = 0
        while index < wanted.count, !Task.isCancelled {
            let shot = wanted[index]
            transfer?.number = index + 1
            background.update(
                done: transfer?.done ?? 0, total: transfer?.total ?? 0, text: String(localized: "\(index + 1) of \(wanted.count)")
            )
            let later = brand.estimate(Array(sizes[(index + 1)...].joined())).bytes
            let finished = transfer?.finished ?? 0
            do {
                reduced = try await fetch(shot, sizes[index], later: later, session) || reduced
                lost = 0
                count += 1
                if shot.video != nil { videos += 1 }
                if let id = saved[shot.id] { photos.append(id) }
                selection.remove(shot.id)
                downloaded.insert(shot.id)
                UserDefaults.standard.set(Array(downloaded), forKey: downloadedKey)
            } catch is CancellationError {
                break
            } catch {
                if error as? CameraError == .connectionLost, lost < 3 {
                    lost += 1
                    transfer?.finished = finished
                    transfer?.current = 0
                    // The same photo again, from its start.
                    if await reconnect(session) { continue }
                    if Task.isCancelled { break }
                }
                problem = error
                check(error, isFinal: true)
                // Later photos can still work when only this one was refused.
                if self.session == nil { break }
            }
            index += 1
        }
        regroup()
        finish(saved: count, videos: videos, of: wanted.count, reduced: reduced, problem: problem)
        // The Library needs access to all photos.
        if PhotoLibrary.hasFullAccess { notice?.photos = photos }
        return count == wanted.count
    }

    private func finish(saved: Int, videos: Int, of count: Int, reduced: Bool, problem: (any Error)?) {
        let result = String(localized: "\(countText(saved, videos: videos)) saved")
        if let problem {
            notice = Notice(text: String(localized: "\(result), \(count - saved) left. \(problem.localizedDescription)"), isError: true)
        } else if saved < count {
            notice = Notice(text: String(localized: "Stopped. \(result)."), isError: false)
        } else if reduced, brand == .fujifilm {
            notice = Notice(
                text: String(localized: "\(result), but smaller than the originals. Turn off RESIZE IMAGE FOR SMARTPHONE on the camera."),
                isError: true
            )
        } else if reduced, brand != .fujifilm {
            notice = Notice(
                text: String(localized: "\(result). Some are smaller copies, because this iPhone can't convert their RAW files."),
                isError: true
            )
        } else {
            notice = Notice(text: result, isError: false)
        }
        if saved == count { isSelecting = false }
    }

    /// Wifi drops for a moment when someone walks past, or the camera moves away.
    private func reconnect(_ session: any CameraSession) async -> Bool {
        transfer?.isReconnecting = true
        defer { transfer?.isReconnecting = false }
        for _ in 0..<3 {
            await session.disconnect()
            do {
                try await Task.sleep(for: .seconds(2))
                try await session.connect { _ in }
                return true
            } catch {
                if Task.isCancelled { return false }
            }
        }
        return false
    }

    /// Download one photo and save it to Photos. Returns whether the camera sent a smaller copy.
    private func fetch(
        _ shot: Shot, _ files: [CameraFile], later: Int, _ session: any CameraSession
    ) async throws -> Bool {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var urls: [URL] = []
        var reduced = false
        for (index, file) in files.enumerated() {
            transfer?.current = 0
            transfer?.currentTotal = brand.estimate([file]).bytes
            transfer?.rest = later + brand.estimate(Array(files[(index + 1)...])).bytes
            current = file
            let start = ContinuousClock.now
            let result = try await session.download(file, to: folder) { [weak self] received in
                let seconds = (ContinuousClock.now - start) / .seconds(1)
                Task { @MainActor in self?.show(received, of: file, after: seconds) }
            }
            // The converted or sent file can differ from what was announced.
            if var next = transfer {
                next.finished += max(next.current, next.currentTotal)
                next.current = 0
                next.currentTotal = 0
                transfer = next
            }
            current = nil
            urls.append(result.url)
            reduced = reduced || result.isReduced
        }
        // The file knows best: a card can hold photos from another camera.
        let camera = await PhotoLibrary.camera(of: urls[0])
        saved[shot.id] = try await PhotoLibrary.save(urls, from: camera ?? title)
        UserDefaults.standard.set(saved, forKey: savedKey)
        return reduced
    }

    private func show(_ received: Received, of file: CameraFile, after seconds: Double) {
        // News of an earlier file can arrive late.
        guard file == current, var next = transfer, received.done > next.current else { return }
        next.current = received.done
        if let total = received.total { next.currentTotal = total }
        next.speed = Double(received.done) / max(seconds, 0.001)
        transfer = next
        BackgroundDownload.shared.update(done: next.done, total: next.total, text: String(localized: "\(next.number) of \(next.count)"))
    }

    // MARK: - Sizes

    /// With the sizes asked for since the camera listed the files.
    func sized(_ files: [CameraFile]) -> [CameraFile] {
        files.map { file in file.size == nil ? sizes[file].map(file.with) ?? file : file }
    }

    /// The X30 and the GX8 list videos without their size, which is too different each time to guess.
    func loadSizes(of shots: [Shot]) async {
        for file in shots.compactMap(\.video).prefix(20) where file.size == nil && sizes[file] == nil {
            guard !isBusy, !Task.isCancelled, let session else { return }
            do { sizes[file] = try await session.size(of: file) } catch { check(error) }
        }
    }
}
