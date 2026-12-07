import AppKit
import AVFoundation
import Observation

@MainActor
@Observable
final class VoiceRecorder: NSObject, AVAudioRecorderDelegate {
    private(set) var isRecording = false
    private(set) var isPaused = false
    private(set) var isRequestingPermission = false
    private(set) var isSaving = false
    private(set) var permissionDenied = false
    private(set) var elapsed: TimeInterval = 0
    private(set) var lastRecording: URL?
    private(set) var error: String?
    @ObservationIgnored var onFinish: (() -> Void)?
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var permissionTask: Task<Void, Never>?

    override init() {
        if let path = UserDefaults.standard.string(forKey: "lastRecordingPath"),
           FileManager.default.fileExists(atPath: path) {
            lastRecording = URL(fileURLWithPath: path)
        }
        super.init()
    }

    isolated deinit {
        permissionTask?.cancel()
        timer?.invalidate()
        recorder?.delegate = nil
        recorder?.stop()
    }

    var isActive: Bool { isRecording || isPaused }

    var formattedElapsed: String {
        let seconds = max(0, Int(elapsed))
        let minutes = seconds / 60
        let remainder = seconds % 60
        return "\(minutes):\(remainder < 10 ? "0" : "")\(remainder)"
    }

    func start() {
        guard !isActive, !isRequestingPermission, !isSaving else { return }
        error = nil
        permissionDenied = false
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            beginRecording()
        case .notDetermined:
            isRequestingPermission = true
            permissionTask = Task { [weak self] in
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                guard let self, !Task.isCancelled else { return }
                isRequestingPermission = false
                if granted { beginRecording() }
                else { reportPermissionDenied() }
            }
        case .denied, .restricted:
            reportPermissionDenied()
        @unknown default:
            error = "Microphone access is unavailable on this Mac."
        }
    }

    func pauseOrResume() {
        guard let recorder, isActive else { return }
        if isRecording {
            elapsed = max(elapsed, recorder.currentTime)
            recorder.pause()
            isRecording = false
            isPaused = true
            stopTicking()
        } else if recorder.record() {
            error = nil
            isRecording = true
            isPaused = false
            startTicking()
        } else {
            error = "Recording could not resume. Stop to save what you have."
        }
    }

    func stop() {
        guard let recorder, isActive else { return }
        if isRecording { elapsed = max(elapsed, recorder.currentTime) }
        isRecording = false
        isPaused = false
        isSaving = true
        stopTicking()
        recorder.stop()
    }

    func shutdown() {
        permissionTask?.cancel()
        permissionTask = nil
        isRequestingPermission = false
        stop()
    }

    func revealLastRecording() {
        guard let lastRecording else { return }
        guard FileManager.default.fileExists(atPath: lastRecording.path) else {
            error = "The recording has moved or was deleted."
            self.lastRecording = nil
            UserDefaults.standard.removeObject(forKey: "lastRecordingPath")
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([lastRecording])
    }

    func openMicrophoneSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        else { return }
        NSWorkspace.shared.open(url)
    }

    private func reportPermissionDenied() {
        permissionDenied = true
        error = "Allow microphone access in System Settings, then try again."
    }

    private func beginRecording() {
        do {
            let directory = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            ).appendingPathComponent("Dynamic Island/Recordings", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
            let filename = "Recording \(formatter.string(from: Date())) \(UUID().uuidString.prefix(6)).m4a"
            let url = directory.appendingPathComponent(filename)
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 128_000,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ])
            recorder.delegate = self
            guard recorder.record() else {
                error = "The microphone could not start. Check your sound input and try again."
                return
            }
            self.recorder = recorder
            elapsed = 0
            error = nil
            isRecording = true
            isPaused = false
            startTicking()
        } catch {
            self.error = "Could not create the recording: \(error.localizedDescription)"
        }
    }

    private func startTicking() {
        stopTicking()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let recorder = self.recorder, self.isRecording else { return }
                self.elapsed = max(self.elapsed, recorder.currentTime)
            }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTicking() {
        timer?.invalidate()
        timer = nil
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.recorder === recorder else { return }
            finish(recorder: recorder, successfully: flag)
        }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: (any Error)?) {
        let detail = error?.localizedDescription ?? "An audio encoding error occurred."
        Task { @MainActor [weak self] in
            guard let self, self.recorder === recorder else { return }
            self.error = "Recording stopped: \(detail)"
            recorder.stop()
            finish(recorder: recorder, successfully: false)
        }
    }

    private func finish(recorder: AVAudioRecorder, successfully: Bool) {
        stopTicking()
        isRecording = false
        isPaused = false
        isSaving = false
        if successfully, FileManager.default.fileExists(atPath: recorder.url.path) {
            lastRecording = recorder.url
            UserDefaults.standard.set(recorder.url.path, forKey: "lastRecordingPath")
            error = nil
        } else if error == nil {
            error = "The recording could not be saved. Check available disk space and try again."
        }
        recorder.delegate = nil
        self.recorder = nil
        let completion = onFinish
        onFinish = nil
        completion?()
    }
}
