import BackgroundTasks
import UIKit

/// Lets a download go on after leaving the app. iOS shows its progress on the lock screen, where it can be stopped.
@MainActor
final class BackgroundDownload {
    static let shared = BackgroundDownload()

    /// Installers can change the app's own identifier, so this comes from the list that iOS checks.
    private let id = (Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])?.first
    private var isRegistered = false
    private var task: BGContinuedProcessingTask?
    private var stop: (() -> Void)?
    private var progress = (done: 0, total: 0, text: "")
    /// About half a minute more, for when iOS doesn't start the task.
    private var grace = UIBackgroundTaskIdentifier.invalid

    func start(_ title: String, stop: @escaping () -> Void) {
        self.stop = stop
        progress = (0, 0, String(localized: "Starting"))
        grace = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.endGrace() }
        }
        guard let id, register(id) else { return }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: title, subtitle: String(localized: "Starting"))
        // Without it the download still runs while the app is open.
        try? BGTaskScheduler.shared.submit(request)
    }

    func update(done: Int, total: Int, text: String) {
        let isNewText = progress.text != text
        progress = (done, total, text)
        guard let task else { return }
        task.progress.totalUnitCount = Int64(max(total, 1))
        task.progress.completedUnitCount = Int64(min(done, total))
        if isNewText { task.updateTitle(task.title, subtitle: text) }
    }

    func finish(isComplete: Bool) {
        stop = nil
        task?.setTaskCompleted(success: isComplete)
        task = nil
        if let id { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id) }
        endGrace()
    }

    private func register(_ id: String) -> Bool {
        if isRegistered { return true }
        isRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
            nonisolated(unsafe) let task = task
            MainActor.assumeIsolated { BackgroundDownload.shared.begin(task) }
        }
        return isRegistered
    }

    private func begin(_ started: BGTask) {
        // A short download can be over before iOS gets to this.
        guard stop != nil, let started = started as? BGContinuedProcessingTask else {
            started.setTaskCompleted(success: true)
            return
        }
        task = started
        started.expirationHandler = { @Sendable in
            Task { @MainActor in BackgroundDownload.shared.stop?() }
        }
        started.progress.totalUnitCount = Int64(max(progress.total, 1))
        started.progress.completedUnitCount = Int64(min(progress.done, progress.total))
        started.updateTitle(started.title, subtitle: progress.text)
    }

    private func endGrace() {
        guard grace != .invalid else { return }
        UIApplication.shared.endBackgroundTask(grace)
        grace = .invalid
    }
}
