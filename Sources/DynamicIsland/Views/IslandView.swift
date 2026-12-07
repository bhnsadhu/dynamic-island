import AppKit
import SwiftUI

struct IslandView: View {
    static let expandedWidth: CGFloat = 440
    static let expandedHeight: CGFloat = 330

    @Bindable var model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var isDropTarget = false

    private var width: CGFloat { model.presentationWidth }
    private var height: CGFloat { model.presentationHeight }
    private var accent: Color { .orange }
    private var motion: Animation? {
        reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 1)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.isExpanded {
                expandedContent
                    .transition(.opacity)
            } else if let toast = model.toast {
                HStack(spacing: 12) {
                    Image(systemName: toast.symbol)
                        .font(.system(size: 23, weight: .medium)).foregroundStyle(accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(toast.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(toast.subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 22)
                .frame(height: 72)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(width: width, height: height, alignment: .top)
        .background(.black)
        .clipShape(islandShape)
        .overlay {
            islandShape.strokeBorder(
                isDropTarget ? Color.orange : Color.white.opacity(contrast == .increased ? 0.45 : 0.1),
                lineWidth: isDropTarget ? 2 : 0.5
            )
        }
        .shadow(color: .black.opacity(model.isExpanded ? 0.3 : 0.12), radius: 16, y: 7)
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .font(.system(size: 12))
        .animation(motion, value: model.isExpanded)
        .animation(motion, value: model.toast)
        .opacity(model.isPresented ? 1 : 0)
        .allowsHitTesting(model.isPresented)
        .accessibilityHidden(!model.isPresented)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: model.isPresented)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            model.renderedSize = size
            model.onLayoutChange?()
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.expand()
            model.selectedTab = .shelf
            return model.shelf.add(urls: urls) > 0
        } isTargeted: { targeted in
            isDropTarget = targeted
            if targeted {
                model.expand()
                model.selectedTab = .shelf
            }
        }
        .onExitCommand(perform: model.collapse)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var islandShape: UnevenRoundedRectangle {
        model.islandShape
    }

    private var header: some View {
        Button(action: model.toggleExpanded) {
            HStack(spacing: 0) {
                HStack(spacing: 7) {
                    headerLeading
                    if model.recorder.isActive && model.timer.isActive {
                        Image(systemName: "timer")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(accent)
                    } else if (model.recorder.isActive || model.timer.isActive) && model.media.isPlaying {
                        Image(systemName: "waveform")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.mint)
                    }
                }
                    .frame(maxWidth: .infinity)
                Color.clear.frame(width: model.notchWidth)
                    .accessibilityHidden(true)
                headerTrailing
                    .frame(maxWidth: .infinity)
            }
            .frame(height: model.isExpanded ? max(38, model.topInset) : model.compactHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Dynamic Island")
        .accessibilityValue(compactDescription)
        .accessibilityHint(model.isExpanded ? "Collapse activities" : "Expand activities")
        .help(model.isExpanded ? "Click to collapse" : "Hover or click to expand")
    }

    @ViewBuilder private var headerLeading: some View {
        if model.recorder.isActive {
            Image(systemName: model.recorder.isPaused ? "pause.fill" : "mic.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.red)
        } else if model.timer.isActive || (model.timer.isComplete && model.isExpanded) {
            Image(systemName: model.timer.isComplete ? "checkmark.circle.fill" : "timer")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(model.timer.isComplete ? Color.green : accent)
        } else if model.media.isPlaying {
            mediaArtwork(size: 20)
        } else if model.audio.isMicrophoneInUse {
            Image(systemName: "mic.fill").foregroundStyle(.orange)
        } else {
            Image(systemName: "circle.hexagongrid.fill")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
        }
    }

    @ViewBuilder private var headerTrailing: some View {
        if model.recorder.isActive {
            Text(model.recorder.formattedElapsed)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.red)
        } else if model.timer.isActive {
            Text(model.timer.formattedRemaining)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(accent)
        } else if model.timer.isComplete && model.isExpanded {
            Text("Done").font(.system(size: 11, weight: .semibold)).foregroundStyle(.green)
        } else if model.media.isPlaying {
            Image(systemName: "waveform")
                .font(.system(size: 16, weight: .medium)).foregroundStyle(.mint)
        } else if model.audio.isMicrophoneInUse {
            Text("Mic").font(.system(size: 11, weight: .medium)).foregroundStyle(.orange)
        } else if let percent = model.battery.percent {
            HStack(spacing: 3) {
                if model.battery.isCharging { Image(systemName: "bolt.fill").font(.system(size: 8)) }
                Text("\(percent)%").monospacedDigit()
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(model.battery.isCharging ? Color.green : .white.opacity(0.8))
        } else {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.65))
        }
    }

    private var compactDescription: String {
        if model.recorder.isActive { return "Voice recording, \(model.recorder.formattedElapsed)" }
        if model.timer.isActive { return "Timer, \(model.timer.formattedRemaining) remaining" }
        if model.timer.isComplete && model.isExpanded { return "Timer complete" }
        if model.media.isPlaying { return "\(model.media.title), \(model.media.artist)" }
        if model.audio.isMicrophoneInUse { return "Microphone in use" }
        return model.battery.statusText
    }

    private var expandedContent: some View {
        VStack(spacing: 0) {
            tabBar
                .padding(.bottom, 14)

            Group {
                if let toast = model.toast {
                    toastContent(toast)
                } else {
                    switch model.selectedTab {
                    case .media: mediaContent
                    case .timer: timerContent
                    case .shelf: shelfContent
                    case .recording: RecorderView(recorder: model.recorder)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            footer
                .padding(.top, 12)
        }
        .padding(.horizontal, 24)
        .padding(.top, 7)
        .padding(.bottom, 20)
    }

    private var tabBar: some View {
        HStack(spacing: 5) {
            tabButton("Now Playing", symbol: "music.note", tab: .media)
            tabButton("Timer", symbol: "timer", tab: .timer)
            tabButton("Shelf", symbol: "tray", tab: .shelf)
            tabButton("Record", symbol: "mic", tab: .recording)
            Spacer(minLength: 0)
            Button {
                model.isPinned.toggle()
            } label: {
                Image(systemName: model.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 28, height: 28)
                    .foregroundStyle(model.isPinned ? accent : .white.opacity(0.55))
            }
            .buttonStyle(IslandButtonStyle())
            .accessibilityLabel(model.isPinned ? "Unpin island" : "Keep island expanded")
            .help(model.isPinned ? "Unpin" : "Keep open")
        }
    }

    private func tabButton(_ title: String, symbol: String, tab: IslandTab) -> some View {
        Button {
            model.selectedTab = tab
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                Text(title).font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(model.selectedTab == tab ? .white : .white.opacity(0.55))
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(model.selectedTab == tab ? Color.white.opacity(0.12) : .clear, in: Capsule())
        }
        .buttonStyle(IslandButtonStyle())
        .accessibilityAddTraits(model.selectedTab == tab ? .isSelected : [])
    }

    @ViewBuilder private var mediaContent: some View {
        if model.media.hasTrack {
            VStack(spacing: 16) {
                HStack(spacing: 14) {
                    mediaArtwork(size: 64)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(model.media.title)
                            .font(.system(size: 16, weight: .semibold))
                            .lineLimit(2)
                            .help(model.media.title)
                        Text(model.media.artist)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                        Button(action: model.media.openPlayer) {
                            HStack(spacing: 4) {
                                Text(model.media.sourceName)
                                Image(systemName: "arrow.up.right").font(.system(size: 7, weight: .bold))
                            }
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.mint)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 18) {
                    HStack(spacing: 24) {
                        iconButton("Previous track", symbol: "backward.fill", action: model.media.previous)
                        Button(action: model.media.playPause) {
                            Image(systemName: model.media.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.black)
                                .frame(width: 46, height: 46)
                                .background(.white, in: Circle())
                        }
                        .buttonStyle(IslandButtonStyle())
                        .accessibilityLabel(model.media.isPlaying ? "Pause playback" : "Play")
                        iconButton("Next track", symbol: "forward.fill", action: model.media.next)
                    }
                    .disabled(!model.media.canControl)
                    .opacity(model.media.canControl ? 1 : 0.4)
                    if !model.media.enabled || model.media.needsAuthorization {
                        Button(model.media.enabled ? "Allow controls" : "Enable controls") {
                            if model.media.enabled { model.media.requestAccess() } else { model.media.enable() }
                        }
                            .buttonStyle(IslandPillButtonStyle(tint: .white))
                            .help("Allow playback controls for Apple Music and Spotify")
                    }
                }
                if let error = model.media.error {
                    statusMessage(error)
                }
            }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "music.note")
                    .font(.system(size: 27, weight: .light))
                    .foregroundStyle(.mint)
                    .accessibilityHidden(true)
                Text(model.media.needsAuthorization ? "Connect your music once" : "Your music, within reach")
                    .font(.system(size: 16, weight: .semibold))
                Text(model.media.error ?? model.media.systemMediaError ?? (model.media.needsAuthorization ? "Allow access to pick up what’s already playing." : "Play in your browser, Music, or Spotify. It appears here automatically."))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                Button(model.media.needsAuthorization ? "Allow music access" : model.media.enabled ? "Refresh players" : "Enable music") {
                    if model.media.needsAuthorization { model.media.requestAccess() }
                    else if model.media.enabled { model.media.refreshFromUser() }
                    else { model.media.enable() }
                }
                .buttonStyle(IslandPillButtonStyle(tint: .white))
                .padding(.top, 2)
                if model.media.needsAuthorization {
                    Text("macOS may ask to allow playback controls.")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .padding(.horizontal, 10)
        }
    }

    private func mediaArtwork(size: CGFloat) -> some View {
        Group {
            if let artwork = model.media.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.white.opacity(0.1)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.42, weight: .medium))
                            .foregroundStyle(.mint)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size < 30 ? 5 : 14))
        .accessibilityHidden(true)
    }

    private var timerContent: some View {
        VStack(spacing: 14) {
            HStack(alignment: .center, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(timerHeading)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                    Text(model.timer.formattedRemaining)
                        .font(.system(size: 46, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .tracking(-1.5)
                        .foregroundStyle(model.timer.isComplete ? Color.green : accent)
                        .accessibilityLabel("\(model.timer.formattedRemaining) remaining")
                }
                Spacer()
                ZStack {
                    Circle().stroke(Color.white.opacity(0.12), lineWidth: 4)
                    Circle().trim(from: 0, to: max(0.005, model.timer.progress))
                        .stroke(model.timer.isComplete ? Color.green : accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: model.timer.isComplete ? "checkmark" : "timer")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(model.timer.isComplete ? Color.green : accent)
                }
                .frame(width: 66, height: 66)
                .accessibilityHidden(true)
            }

            if !model.timer.isActive && !model.timer.isComplete {
                HStack(spacing: 7) {
                    ForEach([5, 15, 25, 45], id: \.self) { minutes in
                        Button {
                            model.timer.selectedMinutes = minutes
                        } label: {
                            Text("\(minutes) min")
                                .font(.system(size: 11, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .frame(height: 28)
                                .background(model.timer.selectedMinutes == minutes ? accent.opacity(0.2) : .white.opacity(0.07), in: Capsule())
                                .foregroundStyle(model.timer.selectedMinutes == minutes ? accent : .white.opacity(0.65))
                        }
                        .buttonStyle(IslandButtonStyle())
                        .accessibilityAddTraits(model.timer.selectedMinutes == minutes ? .isSelected : [])
                    }
                }
            }

            HStack(spacing: 10) {
                if model.timer.isActive || model.timer.isComplete {
                    Button("Reset", action: model.timer.reset)
                        .buttonStyle(IslandPillButtonStyle(tint: .white, filled: false))
                }
                Button(action: timerPrimaryAction) {
                    Label(timerActionTitle, systemImage: timerActionSymbol)
                        .frame(minWidth: 85)
                }
                .buttonStyle(IslandPillButtonStyle(tint: accent))
                Spacer()
                if model.timer.isActive {
                    Text("Stay in your flow.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.4))
                }
            }
        }
    }

    private var timerHeading: String {
        if model.timer.isComplete { return "A little space to reset." }
        if model.timer.isPaused { return "PAUSED" }
        return model.timer.isRunning ? "FOCUS IN PROGRESS" : "MAKE TIME FOR ONE THING"
    }

    private var timerActionTitle: String {
        if model.timer.isRunning { return "Pause" }
        if model.timer.isPaused { return "Resume" }
        return model.timer.isComplete ? "Start again" : "Start focus"
    }

    private var timerActionSymbol: String { model.timer.isRunning ? "pause.fill" : "play.fill" }

    private func timerPrimaryAction() {
        if model.timer.isRunning { model.timer.pause() }
        else if model.timer.isPaused { model.timer.resume() }
        else { model.timer.start(minutes: model.timer.selectedMinutes) }
    }

    private var shelfContent: some View {
        VStack(spacing: 9) {
            HStack {
                Text(model.shelf.items.isEmpty ? "A place between places." : "\(model.shelf.items.count) of 12 files")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
                if !model.shelf.items.isEmpty {
                    Button("Clear", action: model.shelf.clear)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                        .buttonStyle(.plain)
                        .help("Remove files from the shelf. Originals stay in place.")
                }
                Button(action: chooseFiles) {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(.white.opacity(0.1), in: Circle())
                }
                .buttonStyle(IslandButtonStyle())
                .accessibilityLabel("Add files to shelf")
                .help("Choose files")
            }

            if model.shelf.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(isDropTarget ? accent : .white.opacity(0.6))
                    Text(isDropTarget ? "Let go to keep it here" : "Drop files here")
                        .font(.system(size: 14, weight: .medium))
                    Text("Drag them out when you need them.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(.white.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            } else {
                ScrollView(.vertical) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 10) {
                        ForEach(model.shelf.items) { item in
                            shelfItem(item)
                        }
                    }
                    .padding(.vertical, 3)
                }
                .scrollIndicators(.hidden)
            }
            if let error = model.shelf.error { statusMessage(error) }
        }
    }

    private func shelfItem(_ item: ShelfItem) -> some View {
        Button { model.shelf.open(item) } label: {
            VStack(spacing: 6) {
                Image(nsImage: item.icon)
                    .resizable().interpolation(.high)
                    .frame(width: 34, height: 34)
                    .accessibilityHidden(true)
                Text(item.name)
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity)
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 5)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(IslandButtonStyle())
        .draggable(item.url)
        .help(item.url.path)
        .accessibilityLabel("Open \(item.name)")
        .contextMenu {
            Button("Open") { model.shelf.open(item) }
            Button("Show in Finder") { model.shelf.reveal(item) }
            Divider()
            Button("Remove from shelf") { model.shelf.remove(id: item.id) }
        }
    }

    private func chooseFiles() {
        let wasPinned = model.isPinned
        model.isPinned = true
        let panel = NSOpenPanel()
        panel.title = "Add to Shelf"
        panel.prompt = "Add"
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            MainActor.assumeIsolated {
                if response == .OK { model.shelf.add(urls: panel.urls) }
                model.isPinned = wasPinned
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 11) {
            Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5)
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    Image(systemName: model.battery.symbolName)
                        .foregroundStyle(model.battery.isCharging ? .green : .white.opacity(0.65))
                    Text(model.battery.percent.map { "\($0)%" } ?? "AC")
                        .monospacedDigit()
                }
                .font(.system(size: 10, weight: .medium))
                .help(model.battery.statusText)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(model.battery.statusText)

                if model.audio.isMicrophoneInUse {
                    Image(systemName: "mic.fill")
                        .foregroundStyle(.orange)
                        .font(.system(size: 10))
                        .help("Audio input device is active")
                        .accessibilityLabel("Audio input device is active")
                }
                Spacer(minLength: 5)
                Button(action: model.audio.toggleMute) {
                    Image(systemName: model.audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 11))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .disabled(!model.audio.canSetVolume)
                .accessibilityLabel(model.audio.isMuted ? "Unmute audio" : "Mute audio")
                .help(model.audio.outputName)
                Slider(value: Binding(get: { model.audio.volume }, set: { model.audio.setVolume($0) }), in: 0...1)
                    .tint(.white.opacity(0.8))
                    .controlSize(.mini)
                    .frame(width: 88)
                    .disabled(!model.audio.canSetVolume)
                    .accessibilityLabel("Output volume")
                    .help(model.audio.canSetVolume ? model.audio.outputName : "Control volume on \(model.audio.outputName)")
                Button { model.openSettings?() } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(IslandButtonStyle())
                .accessibilityLabel("Open settings")
                .help("Settings")
            }
        }
    }

    private func toastContent(_ toast: IslandToast) -> some View {
        VStack(spacing: 10) {
            Image(systemName: toast.symbol)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(accent)
            Text(toast.title).font(.system(size: 19, weight: .semibold))
            Text(toast.subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .combine)
    }

    private func iconButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 36, height: 36)
        }
        .buttonStyle(IslandButtonStyle())
        .accessibilityLabel(title)
        .help(title)
    }

    private func statusMessage(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10))
            .foregroundStyle(.orange)
            .lineLimit(2)
            .help(text)
    }
}

private struct IslandButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}

private struct IslandPillButtonStyle: ButtonStyle {
    var tint: Color
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 16)
            .frame(height: 32)
            .foregroundStyle(filled ? .black : tint.opacity(0.85))
            .background(filled ? tint : Color.white.opacity(0.1), in: Capsule())
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}
