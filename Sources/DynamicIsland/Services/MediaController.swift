import AppKit
import Observation

/// Music and Spotify publish track changes without an Automation permission prompt.
/// Scripting is used only after the user enables playback controls.
@MainActor @Observable
final class MediaController {
    private(set) var enabled = false
    private(set) var title = "Nothing playing"
    private(set) var artist = "Play something in Music or Spotify"
    private(set) var isPlaying = false
    private(set) var sourceName = "Music"
    private(set) var isBusy = false
    var error: String?

    var hasTrack: Bool { !trackTitle.isEmpty }
    var canControl: Bool { enabled && selectedPlayer != nil && !isBusy }

    @ObservationIgnored private var trackTitle = ""
    @ObservationIgnored private var selectedPlayer: Player?
    @ObservationIgnored private var snapshots: [Player: TrackSnapshot] = [:]
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var distributedObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []

    init() {
        for player in Player.allCases {
            let token = DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(player.notificationName), object: nil, queue: .main
            ) { [weak self] notification in
                let payload = NotificationSnapshot(notification.userInfo)
                Task { @MainActor [weak self] in self?.receive(payload, from: player) }
            }
            distributedObservers.append(token)
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let token = NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.runningApplicationsChanged() }
            }
            workspaceObservers.append(token)
        }
    }

    func enable() {
        enabled = true
        error = nil
        refresh()
    }

    func disable() {
        enabled = false
        generation += 1
        operation?.cancel()
        operation = nil
        isBusy = false
        error = nil
    }

    func refresh() {
        guard enabled, !isBusy else { return }
        let running = Player.allCases.filter { $0.isRunning }
        guard !running.isEmpty else { clear(); return }
        run { [weak self] in
            guard let self else { return }
            for player in running {
                let output = try await ScriptJob.execute(player.snapshotScript)
                guard !Task.isCancelled else { return }
                let snapshot = try JSONDecoder().decode(TrackSnapshot.self, from: Data(output.utf8))
                snapshots[player] = snapshot
            }
            selectTrack()
        }
    }

    func playPause() { command("playpause") }
    func previous() { command("previousTrack") }
    func next() { command("nextTrack") }

    func openPlayer() {
        let player = selectedPlayer ?? (Player.spotify.isRunning ? .spotify : .music)
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.rawValue) else {
            error = "Install Music or Spotify to use playback controls."
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func stop() {
        disable()
        distributedObservers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        distributedObservers.removeAll()
        workspaceObservers.removeAll()
    }

    private func command(_ command: String) {
        guard canControl, let player = selectedPlayer, player.isRunning else { return }
        run { [weak self] in
            guard let self else { return }
            _ = try await ScriptJob.execute("const app = Application('\(player.rawValue)'); if (app.running()) app.\(command)();")
            guard !Task.isCancelled else { return }
            let output = try await ScriptJob.execute(player.snapshotScript)
            guard !Task.isCancelled else { return }
            snapshots[player] = try JSONDecoder().decode(TrackSnapshot.self, from: Data(output.utf8))
            selectTrack(preferred: player)
        }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        generation += 1
        let currentGeneration = generation
        isBusy = true
        error = nil
        operation = Task { [weak self] in
            do { try await action() }
            catch is CancellationError { }
            catch {
                guard let self, generation == currentGeneration else { return }
                self.error = (error as? ScriptJob.Failure)?.message ?? "Could not read the player. Try refreshing."
            }
            guard let self, generation == currentGeneration else { return }
            isBusy = false
            operation = nil
        }
    }

    private func receive(_ notification: NotificationSnapshot, from player: Player) {
        guard player.isRunning else { return }
        snapshots[player] = TrackSnapshot(title: notification.title, artist: notification.artist, playing: notification.playing)
        selectTrack(preferred: notification.playing ? player : nil)
    }

    private func selectTrack(preferred: Player? = nil) {
        let running = Player.allCases.filter { $0.isRunning }
        snapshots = snapshots.filter { running.contains($0.key) }
        let selected = preferred.flatMap { snapshots[$0]?.title.isEmpty == false ? $0 : nil }
            ?? running.first { snapshots[$0]?.playing == true }
            ?? selectedPlayer.flatMap { snapshots[$0]?.title.isEmpty == false ? $0 : nil }
            ?? running.first { snapshots[$0]?.title.isEmpty == false }
        guard let selected, let snapshot = snapshots[selected] else { clear(); return }
        selectedPlayer = selected
        trackTitle = snapshot.title
        title = snapshot.title
        artist = snapshot.artist.isEmpty ? selected.displayName : snapshot.artist
        isPlaying = snapshot.playing
        sourceName = selected.displayName
    }

    private func runningApplicationsChanged() {
        selectTrack()
        if enabled { refresh() }
    }

    private func clear() {
        selectedPlayer = nil
        trackTitle = ""
        title = "Nothing playing"
        artist = "Play something in Music or Spotify"
        isPlaying = false
        sourceName = "Music"
    }

    private enum Player: String, CaseIterable, Sendable {
        case music = "com.apple.Music"
        case spotify = "com.spotify.client"

        var displayName: String { self == .music ? "Apple Music" : "Spotify" }
        var notificationName: String { self == .music ? "com.apple.Music.playerInfo" : "com.spotify.client.PlaybackStateChanged" }
        var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
        var snapshotScript: String {
            """
            const app = Application('\(rawValue)');
            let result = {title: '', artist: '', playing: false};
            if (app.running()) {
                const state = app.playerState();
                if (state !== 'stopped') {
                    const track = app.currentTrack();
                    result = {title: (track.name() || '').slice(0, 500), artist: (track.artist() || '').slice(0, 500), playing: state === 'playing'};
                }
            }
            JSON.stringify(result);
            """
        }
    }

    private struct TrackSnapshot: Decodable {
        let title: String
        let artist: String
        let playing: Bool
    }

    private nonisolated struct NotificationSnapshot: Sendable {
        let title: String
        let artist: String
        let playing: Bool

        init(_ info: [AnyHashable: Any]?) {
            title = String((info?["Name"] as? String ?? "").prefix(500))
            artist = String((info?["Artist"] as? String ?? "").prefix(500))
            playing = (info?["Player State"] as? String)?.lowercased() == "playing"
        }
    }
}

/// The process does its work asynchronously. Files avoid a full pipe blocking an exit.
@MainActor
private final class ScriptJob {
    struct Failure: Error {
        let message: String
    }

    private let process = Process()
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private var outputHandle: FileHandle?
    private var errorHandle: FileHandle?
    private var continuation: CheckedContinuation<String, any Error>?
    private var timeout: Task<Void, Never>?
    private var wasCancelled = false
    private var timedOut = false

    static func execute(_ script: String) async throws -> String {
        let job = ScriptJob()
        defer { job.cleanup() }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await job.start(script)
        } onCancel: {
            Task { @MainActor in job.cancel() }
        }
    }

    private func start(_ script: String) async throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let outputURL = directory.appendingPathComponent("output")
        let errorURL = directory.appendingPathComponent("error")
        FileManager.default.createFile(atPath: outputURL.path, contents: nil)
        FileManager.default.createFile(atPath: errorURL.path, contents: nil)
        outputHandle = try FileHandle(forWritingTo: outputURL)
        errorHandle = try FileHandle(forWritingTo: errorURL)
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script]
        process.standardOutput = outputHandle
        process.standardError = errorHandle
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            Task { @MainActor in self?.finish(status: status) }
        }
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            do {
                try process.run()
                timeout = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(30))
                    guard !Task.isCancelled, let self, process.isRunning else { return }
                    timedOut = true
                    kill(process.processIdentifier, SIGKILL)
                }
            } catch { complete(.failure(error)) }
        }
    }

    private func cancel() {
        wasCancelled = true
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }

    private func finish(status: Int32) {
        if wasCancelled { complete(.failure(CancellationError())); return }
        if timedOut {
            complete(.failure(Failure(message: "The player did not respond. Allow Automation access in System Settings, then try again.")))
            return
        }
        let output = (try? String(contentsOf: directory.appendingPathComponent("output"), encoding: .utf8)) ?? ""
        let error = (try? String(contentsOf: directory.appendingPathComponent("error"), encoding: .utf8)) ?? ""
        if status == 0 { complete(.success(output.trimmingCharacters(in: .whitespacesAndNewlines))) }
        else if error.contains("1743") || error.localizedCaseInsensitiveContains("not authorized") {
            complete(.failure(Failure(message: "Allow Dynamic Island to control your player in System Settings → Privacy & Security → Automation.")))
        } else {
            complete(.failure(Failure(message: "Could not reach the player. Open Music or Spotify and try again.")))
        }
    }

    private func complete(_ result: Result<String, any Error>) {
        timeout?.cancel()
        timeout = nil
        cleanup()
        let continuation = continuation
        self.continuation = nil
        continuation?.resume(with: result)
    }

    private func cleanup() {
        try? outputHandle?.close()
        try? errorHandle?.close()
        outputHandle = nil
        errorHandle = nil
        try? FileManager.default.removeItem(at: directory)
    }
}
