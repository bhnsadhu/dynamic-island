import AppKit
import CoreServices
import Observation

/// The system stream covers browser and native playback. Direct Music/Spotify
/// connections remain available when the system adapter cannot run.
@MainActor @Observable
final class MediaController {
    private(set) var enabled: Bool
    private(set) var title = "Nothing playing"
    private(set) var artist = "Play something in Music or Spotify"
    private(set) var isPlaying = false
    private(set) var sourceName = "Music"
    private(set) var isBusy = false
    private(set) var needsAuthorization = false
    private(set) var artwork: NSImage?
    var error: String?

    var hasTrack: Bool { !trackTitle.isEmpty }
    var systemMediaError: String? { systemMedia.failure }
    var canControl: Bool {
        guard enabled, !isBusy else { return false }
        if usingSystemMedia {
            return systemMedia.isAvailable && systemMedia.snapshot != nil
        }
        return selectedPlayer.map { authorizedPlayers.contains($0) } == true
    }

    private let systemMedia = SystemMediaController()
    private var usingSystemMedia = false
    private var sourceBundleIdentifier: String?
    @ObservationIgnored private var sourceNames: [String: String] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    private var trackTitle = ""
    private var selectedPlayer: Player?
    private var authorizedPlayers: Set<Player> = []
    @ObservationIgnored private var snapshots: [Player: TrackSnapshot] = [:]
    @ObservationIgnored private var sourcePolicy = MediaSourcePolicy()
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var scheduledRefresh: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var refreshPending = false
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var distributedObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: "musicIntegrationEnabled") as? Bool ?? true
        for player in Player.allCases {
            for name in player.notificationNames {
                let token = DistributedNotificationCenter.default().addObserver(
                    forName: Notification.Name(name), object: nil, queue: .main
                ) { [weak self] notification in
                    let payload = NotificationSnapshot(notification.userInfo)
                    Task { @MainActor [weak self] in self?.receive(payload, from: player) }
                }
                distributedObservers.append(token)
            }
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let token = NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let bundleID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                guard let bundleID, Player(rawValue: bundleID) != nil else { return }
                Task { @MainActor [weak self] in self?.runningApplicationsChanged() }
            }
            workspaceObservers.append(token)
        }
        let wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.scheduleRefresh() }
        }
        workspaceObservers.append(wake)
        let activation = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
            let bundleID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            guard bundleID == Bundle.main.bundleIdentifier else { return }
            Task { @MainActor [weak self] in self?.refresh() }
        }
        workspaceObservers.append(activation)
        systemMedia.onChange = { [weak self] in self?.receiveSystemUpdate() }
        if enabled { systemMedia.start() }
        refresh()
    }

    /// Re-enables automatic monitoring without prompting for player permissions.
    func enable() {
        guard !isStopped else { return }
        enabled = true
        defaults.set(true, forKey: "musicIntegrationEnabled")
        systemMedia.start()
        refresh()
    }

    /// An explicit refresh may retry an adapter that previously failed.
    func refreshFromUser() {
        guard enabled, !isStopped else { return }
        systemMedia.start()
        refresh()
    }

    /// Only this explicit action may request the one-time Automation grant.
    func requestAccess() {
        guard enabled, !isStopped, !isBusy else { return }
        if usingSystemMedia { return }
        let running = Player.allCases.filter { $0.isRunning }
        guard !running.isEmpty else {
            error = "Open Apple Music or Spotify, then allow controls. New tracks appear automatically."
            return
        }
        refreshPlayers(selectedPlayer.map { [$0] } ?? running, allowPrompt: true)
    }

    func disable() {
        enabled = false
        defaults.set(false, forKey: "musicIntegrationEnabled")
        cancelOperation()
        systemMedia.stop()
        authorizedPlayers.removeAll()
        needsAuthorization = false
        snapshots.removeAll()
        sourcePolicy.systemDidUpdate()
        clear()
    }

    /// Safe to call from startup, wake, and app lifecycle events: never prompts.
    func refresh() {
        guard enabled, !isStopped else { return }
        guard !isBusy else { refreshPending = true; return }
        if systemMedia.isAvailable {
            selectTrack()
            updateAuthorizationState()
            if !usingSystemMedia, let selectedPlayer {
                refreshPlayers([selectedPlayer], allowPrompt: false)
            }
            return
        }
        let running = Player.allCases.filter { $0.isRunning }
        guard !running.isEmpty else {
            authorizedPlayers.removeAll()
            needsAuthorization = false
            snapshots.removeAll()
            clear()
            return
        }
        refreshPlayers(running, allowPrompt: false)
    }

    func playPause() { command("playpause") }
    func previous() { command("previousTrack") }
    func next() { command("nextTrack") }

    func openPlayer() {
        if usingSystemMedia, let sourceBundleIdentifier,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: sourceBundleIdentifier) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        let player = selectedPlayer ?? (Player.spotify.isRunning ? .spotify : .music)
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.rawValue) else {
            error = "Install Music or Spotify to use playback controls."
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func stop() {
        isStopped = true
        cancelOperation()
        systemMedia.stop()
        distributedObservers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        distributedObservers.removeAll()
        workspaceObservers.removeAll()
    }

    private func refreshPlayers(_ players: [Player], allowPrompt: Bool) {
        run { [weak self] in
            guard let self else { return }
            var failures: [String] = []
            for player in players {
                guard !Task.isCancelled else { return }
                guard player.isRunning else { continue }
                let permission = await Self.authorizationStatus(for: player.rawValue)
                guard !Task.isCancelled else { return }
                if permission == noErr { authorizedPlayers.insert(player) }
                else { authorizedPlayers.remove(player) }
                guard permission == noErr || allowPrompt else { continue }
                do {
                    let output = try await ScriptJob.execute(player.snapshotScript)
                    guard !Task.isCancelled else { return }
                    let snapshot = try JSONDecoder().decode(TrackSnapshot.self, from: Data(output.utf8))
                    // A read started before a system update cannot repopulate
                    // its cleared state. Fresh notifications own this fallback.
                    if !systemMedia.isAvailable { snapshots[player] = snapshot }
                    authorizedPlayers.insert(player)
                } catch is CancellationError { return }
                catch {
                    authorizedPlayers.remove(player)
                    failures.append((error as? ScriptJob.Failure)?.message ?? "Could not read \(player.displayName). Try refreshing.")
                }
            }
            selectTrack()
            updateAuthorizationState()
            if let failure = failures.first { error = failure }
        }
    }

    @concurrent private nonisolated static func authorizationStatus(for bundleID: String) async -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, false)
    }

    private func command(_ command: String) {
        guard canControl else { return }
        if usingSystemMedia {
            let identifier = switch command {
            case "previousTrack": 5
            case "nextTrack": 4
            default: systemMedia.snapshot?.supports(2) == true ? 2 : (isPlaying ? 1 : 0)
            }
            guard systemMedia.snapshot?.supports(identifier) == true else {
                error = "This player does not support that control."
                return
            }
            run { [weak self] in try await self?.systemMedia.send(identifier) }
            return
        }
        guard let player = selectedPlayer, player.isRunning else { return }
        run { [weak self] in
            guard let self else { return }
            _ = try await ScriptJob.execute("const app = Application('\(player.rawValue)'); if (app.running()) app.\(command)();")
            guard !Task.isCancelled else { return }
            let output = try await ScriptJob.execute(player.snapshotScript)
            guard !Task.isCancelled else { return }
            let snapshot = try JSONDecoder().decode(TrackSnapshot.self, from: Data(output.utf8))
            if !systemMedia.isAvailable { snapshots[player] = snapshot }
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
                self.error = (error as? ScriptJob.Failure)?.message ?? (error as? LocalizedError)?.errorDescription ?? "Could not read the player. Try refreshing."
            }
            guard let self, generation == currentGeneration else { return }
            isBusy = false
            operation = nil
            if refreshPending {
                refreshPending = false
                refresh()
            }
        }
    }

    private func cancelOperation() {
        generation += 1
        operation?.cancel()
        scheduledRefresh?.cancel()
        operation = nil
        scheduledRefresh = nil
        refreshPending = false
        isBusy = false
        error = nil
    }

    private func receive(_ notification: NotificationSnapshot, from player: Player) {
        guard enabled, !isStopped, player.isRunning else { return }
        snapshots[player] = TrackSnapshot(title: notification.title, artist: notification.artist, playing: notification.playing)
        sourcePolicy.directDidUpdate(bundleID: player.rawValue, playing: notification.playing, hasTitle: !notification.title.isEmpty)
        error = nil
        selectTrack(preferred: notification.playing ? player : nil)
        updateAuthorizationState()
        if !usingSystemMedia, selectedPlayer != nil, !authorizedPlayers.contains(player) { scheduleRefresh() }
    }

    private func selectTrack(preferred: Player? = nil) {
        let choice = sourcePolicy.choice(systemAvailable: systemMedia.isAvailable, hasSystemTrack: systemMedia.snapshot != nil)
        if choice == .none { clear(); return }
        if choice == .system {
            guard let snapshot = systemMedia.snapshot else { clear(); return }
            usingSystemMedia = true
            selectedPlayer = nil
            sourceBundleIdentifier = snapshot.bundleIdentifier
            trackTitle = snapshot.title
            title = snapshot.title
            artist = snapshot.artist.isEmpty ? sourceName(for: snapshot.bundleIdentifier) : snapshot.artist
            isPlaying = snapshot.playing
            sourceName = sourceName(for: snapshot.bundleIdentifier)
            artwork = systemMedia.artwork
            return
        }
        usingSystemMedia = false
        sourceBundleIdentifier = nil
        artwork = nil
        let running = Player.allCases.filter { $0.isRunning }
        snapshots = snapshots.filter { player, snapshot in
            running.contains(player) && (!systemMedia.isAvailable || (snapshot.playing && sourcePolicy.isFreshPlayingPlayer(player.rawValue)))
        }
        authorizedPlayers = authorizedPlayers.filter { running.contains($0) }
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

    private func updateAuthorizationState() {
        if systemMedia.isAvailable && (usingSystemMedia || selectedPlayer == nil) {
            needsAuthorization = false
            return
        }
        let running = Player.allCases.filter { $0.isRunning }
        if let selectedPlayer {
            needsAuthorization = enabled && !authorizedPlayers.contains(selectedPlayer)
        } else {
            needsAuthorization = enabled && running.contains { !authorizedPlayers.contains($0) }
        }
    }

    private func runningApplicationsChanged() {
        guard !isStopped else { return }
        selectTrack()
        updateAuthorizationState()
        scheduleRefresh()
    }

    private func scheduleRefresh() {
        guard enabled, !isStopped else { return }
        scheduledRefresh?.cancel()
        scheduledRefresh = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    private func receiveSystemUpdate() {
        guard enabled, !isStopped else { return }
        snapshots.removeAll()
        sourcePolicy.systemDidUpdate()
        selectTrack()
        updateAuthorizationState()
        if systemMedia.isAvailable { error = nil }
        else { refresh() }
    }

    private func sourceName(for bundleID: String) -> String {
        if let cached = sourceNames[bundleID] { return cached }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let bundle = url.flatMap(Bundle.init(url:))
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url?.deletingPathExtension().lastPathComponent
            ?? "Now Playing"
        sourceNames[bundleID] = name
        return name
    }

    private func clear() {
        usingSystemMedia = false
        sourceBundleIdentifier = nil
        artwork = nil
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
        var notificationNames: [String] {
            self == .music ? ["com.apple.Music.playerInfo", "com.apple.iTunes.playerInfo"] : ["com.spotify.client.PlaybackStateChanged"]
        }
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
