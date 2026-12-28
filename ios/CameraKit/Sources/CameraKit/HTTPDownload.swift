import Foundation
import Synchronization

/// Streams one file to disk with progress, and fails if any byte is missing.
final class HTTPDownload: NSObject, URLSessionDataDelegate {
    private struct State {
        var continuation: CheckedContinuation<Void, any Error>?
        var output: FileHandle?
        var expected: Int64 = -1
        var received: Int64 = 0
        var failure: CameraError?
    }

    private let state = Mutex(State())
    private let name: String
    private let target: URL
    private let progress: ProgressHandler

    init(name: String, target: URL, progress: @escaping ProgressHandler) {
        self.name = name
        self.target = target
        self.progress = progress
    }

    func run(_ url: URL, configuration: URLSessionConfiguration) async throws {
        FileManager.default.createFile(atPath: target.path, contents: nil)
        let output = try FileHandle(forWritingTo: target)
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: url)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                state.withLock {
                    $0.output = output
                    $0.continuation = continuation
                }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        state.withLock {
            // Some Lumix cameras only give the size of a video in their own header.
            let size = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "X-FILE_SIZE").flatMap { Int64($0) }
            $0.expected = response.expectedContentLength >= 0 ? response.expectedContentLength : size ?? -1
            if status != 200 { $0.failure = .refused("\(status)") }
        }
        completionHandler(status == 200 ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let fraction = state.withLock { state -> Double? in
            do { try state.output?.write(contentsOf: data) } catch { state.failure = .incomplete(name) }
            state.received += Int64(data.count)
            return state.expected > 0 ? Double(state.received) / Double(state.expected) : nil
        }
        if let fraction { progress(fraction) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (continuation, failure) = state.withLock { state -> (CheckedContinuation<Void, any Error>?, (any Error)?) in
            try? state.output?.close()
            defer { state.continuation = nil }
            if let failure = state.failure { return (state.continuation, failure) }
            if (error as? URLError)?.code == .cancelled { return (state.continuation, CancellationError()) }
            // Also when the connection dropped, since some of the file may be missing.
            if error != nil { return (state.continuation, CameraError.connectionLost) }
            if state.expected >= 0, state.received != state.expected {
                return (state.continuation, CameraError.incomplete(name))
            }
            return (state.continuation, nil)
        }
        if let failure { continuation?.resume(throwing: failure) } else { continuation?.resume() }
    }
}
