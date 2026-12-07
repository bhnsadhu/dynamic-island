import AppKit
import ImageIO
import Observation

/// A complete event from the bundled adapter. Empty payloads clear the activity.
nonisolated struct SystemMediaSnapshot: Equatable, Sendable {
    let title: String
    let artist: String
    let bundleIdentifier: String
    let playing: Bool
    let artworkData: Data?
    let enabledCommands: Set<Int>?

    static let maximumFrameBytes = 8 * 1_024 * 1_024
    static let maximumArtworkBytes = 2 * 1_024 * 1_024

    enum DecodeError: Error { case oversizedFrame, unsupportedEvent }

    static func decode(_ data: Data) throws -> Self? {
        guard data.count <= maximumFrameBytes else { throw DecodeError.oversizedFrame }
        let event = try JSONDecoder().decode(Event.self, from: data)
        guard event.type == "data", !event.diff else { throw DecodeError.unsupportedEvent }
        guard let title = event.payload.title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let bundleID = event.payload.parentApplicationBundleIdentifier ?? event.payload.bundleIdentifier,
              !bundleID.isEmpty, let playing = event.payload.playing else { return nil }
        var artwork: Data?
        if let encoded = event.payload.artworkData,
           encoded.utf8.count <= (maximumArtworkBytes * 4 / 3) + 4,
           let decoded = Data(base64Encoded: encoded), decoded.count <= maximumArtworkBytes {
            artwork = decoded
        }
        return Self(title: String(title.prefix(500)), artist: String((event.payload.artist ?? "").prefix(500)),
                    bundleIdentifier: String(bundleID.prefix(255)), playing: playing, artworkData: artwork,
                    enabledCommands: event.payload.supportedCommands.map { Set($0.filter { $0.enabled == true }.map(\.id)) })
    }

    func supports(_ command: Int) -> Bool { enabledCommands?.contains(command) ?? true }

    private struct Event: Decodable {
        let type: String
        let diff: Bool
        let payload: Payload
    }
    private struct Payload: Decodable {
        let title: String?
        let artist: String?
        let bundleIdentifier: String?
        let parentApplicationBundleIdentifier: String?
        let playing: Bool?
        let artworkData: String?
        let supportedCommands: [Command]?
    }
    private struct Command: Decodable {
        let id: Int
        let enabled: Bool?
    }
}

/// Reads event-driven system metadata without changing playback or opening players.
@MainActor @Observable
final class SystemMediaController {
    private(set) var snapshot: SystemMediaSnapshot?
    private(set) var artwork: NSImage?
    private(set) var hasReceivedState = false
    private(set) var isRunning = false
    private(set) var failure: String?
    var onChange: (() -> Void)?

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var output: FileHandle?
    @ObservationIgnored private var readTask: Task<Void, Never>?
    @ObservationIgnored private var restartTask: Task<Void, Never>?
    @ObservationIgnored private var initialStateTask: Task<Void, Never>?
    @ObservationIgnored private var buffer = Data()
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var attempts = 0
    @ObservationIgnored private var wantsRunning = false
    @ObservationIgnored private var previousArtworkData: Data?
    @ObservationIgnored private var pendingCommand: MediaAdapterCommand?

    var isAvailable: Bool { isRunning && hasReceivedState }

    func start() {
        guard !isRunning else { return }
        restartTask?.cancel()
        restartTask = nil
        wantsRunning = true
        attempts = 0
        failure = nil
        startStream()
    }

    func stop() {
        wantsRunning = false
        restartTask?.cancel()
        restartTask = nil
        closeStream()
        pendingCommand?.cancel()
        pendingCommand = nil
        failure = nil
        clear()
    }

    func send(_ command: Int) async throws {
        guard isAvailable, let snapshot, snapshot.supports(command), let paths = Self.paths() else {
            throw MediaAdapterCommand.Failure("This player does not support that control.")
        }
        let operation = MediaAdapterCommand()
        pendingCommand = operation
        defer { if pendingCommand === operation { pendingCommand = nil } }
        try await operation.run(arguments: [paths.script.path, paths.framework.path, "send", String(command)])
    }

    private func startStream() {
        guard wantsRunning, !isRunning, attempts < 3 else { return }
        guard let paths = Self.paths() else { return }
        attempts += 1
        generation += 1
        let currentGeneration = generation
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        task.arguments = [paths.script.path, paths.framework.path, "stream", "--no-diff", "--debounce=100"]
        task.environment = Self.environment()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        let handle = pipe.fileHandleForReading
        let stream = AsyncStream<Data>(bufferingPolicy: .bufferingOldest(16)) { continuation in
            handle.readabilityHandler = { [weak self] handle in
                guard let data = try? handle.read(upToCount: 64 * 1_024), !data.isEmpty else {
                    handle.readabilityHandler = nil
                    continuation.finish()
                    return
                }
                if case .dropped = continuation.yield(data) {
                    handle.readabilityHandler = nil
                    continuation.finish()
                    Task { @MainActor [weak self] in
                        guard let self, generation == currentGeneration else { return }
                        fail("System media updates exceeded their buffer limit.")
                    }
                }
            }
        }
        task.terminationHandler = { [weak self] task in
            let status = task.terminationStatus
            Task { @MainActor [weak self] in
                self?.streamEnded(status: status, generation: currentGeneration)
            }
        }
        process = task
        output = handle
        do {
            try task.run()
            isRunning = true
            readTask = Task { [weak self] in
                for await chunk in stream {
                    guard !Task.isCancelled, let self, generation == currentGeneration else { return }
                    consume(chunk)
                }
            }
            initialStateTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled, let self, generation == currentGeneration, !hasReceivedState else { return }
                fail("System media did not respond. Music and Spotify can still use their direct connection.")
            }
        } catch {
            fail("System media could not start. Music and Spotify can still use their direct connection.")
        }
    }

    private func consume(_ data: Data) {
        guard buffer.count + data.count <= SystemMediaSnapshot.maximumFrameBytes else {
            fail("System media sent an oversized update.")
            return
        }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 10) {
            let line = Data(buffer[..<newline])
            buffer.removeSubrange(...newline)
            guard !line.isEmpty else { continue }
            do {
                let next = try SystemMediaSnapshot.decode(line)
                hasReceivedState = true
                initialStateTask?.cancel()
                initialStateTask = nil
                snapshot = next
                if next?.artworkData != previousArtworkData {
                    previousArtworkData = next?.artworkData
                    artwork = next?.artworkData.flatMap(Self.thumbnail)
                }
                onChange?()
            } catch {
                fail("System media sent an unreadable update.")
                return
            }
        }
    }

    private func streamEnded(status: Int32, generation expected: Int) {
        guard generation == expected else { return }
        closeStream()
        clear()
        // A nonzero exit is a fatal compatibility error. Retrying it can loop.
        guard wantsRunning, status == 0, attempts < 3 else {
            if wantsRunning { failure = "System media is unavailable. Direct player connections remain available." }
            onChange?()
            return
        }
        let delay = attempts == 1 ? 1 : 4
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.startStream()
        }
        onChange?()
    }

    private func fail(_ message: String) {
        closeStream()
        clear()
        failure = message
        onChange?()
    }

    private func closeStream() {
        generation += 1
        initialStateTask?.cancel()
        initialStateTask = nil
        readTask?.cancel()
        readTask = nil
        output?.readabilityHandler = nil
        try? output?.close()
        output = nil
        let oldProcess = process
        process = nil
        if let oldProcess, oldProcess.isRunning {
            oldProcess.terminate()
            Task {
                try? await Task.sleep(for: .seconds(1))
                if oldProcess.isRunning { kill(oldProcess.processIdentifier, SIGKILL) }
            }
        }
        buffer.removeAll(keepingCapacity: false)
        isRunning = false
    }

    private func clear() {
        snapshot = nil
        artwork = nil
        previousArtworkData = nil
        hasReceivedState = false
    }

    private static func thumbnail(_ data: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 160,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: false
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    fileprivate static func environment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment.filter {
            $0.key != "ADAPTER_TEST_MODE" && !$0.key.hasPrefix("MEDIAREMOTEADAPTER_")
        }
        environment["ADAPTER_TEST_MODE"] = "0"
        return environment
    }

    private static func paths() -> (script: URL, framework: URL)? {
        guard let resources = Bundle.main.resourceURL, let frameworks = Bundle.main.privateFrameworksURL else { return nil }
        let script = resources.appendingPathComponent("MediaRemote/mediaremote-adapter.pl")
        let framework = frameworks.appendingPathComponent("MediaRemoteAdapter.framework")
        guard FileManager.default.fileExists(atPath: script.path),
              FileManager.default.fileExists(atPath: framework.appendingPathComponent("MediaRemoteAdapter").path) else { return nil }
        return (script, framework)
    }
}

@MainActor
private final class MediaAdapterCommand {
    struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
    private let process = Process()
    private var continuation: CheckedContinuation<Void, any Error>?
    private var timeout: Task<Void, Never>?

    func run(arguments: [String]) async throws {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
                process.arguments = arguments
                process.environment = SystemMediaController.environment()
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                process.terminationHandler = { [weak self] process in
                    let status = process.terminationStatus
                    Task { @MainActor [weak self] in
                        self?.finish(status == 0 ? .success(()) : .failure(Failure("The player could not perform that control.")))
                    }
                }
                do {
                    try process.run()
                    timeout = Task { [weak self] in
                        try? await Task.sleep(for: .seconds(6))
                        guard !Task.isCancelled, let self else { return }
                        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                        finish(.failure(Failure("The player did not respond to the control.")))
                    }
                } catch { finish(.failure(error)) }
            }
        } onCancel: { Task { @MainActor in self.cancel() } }
    }

    func cancel() {
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        finish(.failure(CancellationError()))
    }

    private func finish(_ result: Result<Void, any Error>) {
        timeout?.cancel()
        timeout = nil
        let continuation = continuation
        self.continuation = nil
        continuation?.resume(with: result)
    }
}
