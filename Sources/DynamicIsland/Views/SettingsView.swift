import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var model: IslandModel
    let shortcutAvailable: Bool
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval
    @State private var loginError: String?

    var body: some View {
        @Bindable var preferences = model.preferences
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18).fill(.black).frame(width: 64, height: 64)
                    Capsule().fill(.white.opacity(0.15)).frame(width: 44, height: 22)
                    HStack(spacing: 20) {
                        Circle().fill(.orange).frame(width: 6, height: 6)
                        Circle().fill(.mint).frame(width: 6, height: 6)
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Dynamic Island").font(.system(size: 24, weight: .semibold))
                    Text("There when you need it.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .padding(24)
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Label(model.isEnabled ? "Island is on" : "Island is off", systemImage: model.isEnabled ? "circle.fill" : "circle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(model.isEnabled ? Color.green : Color.secondary)
                    Text(model.isEnabled ? "Appears on hover or during an activity." : "Hidden until you turn it on again.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    model.toggleEnabled()
                } label: {
                    Label(model.isEnabled ? "Turn off" : "Turn on", systemImage: "power")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(model.isEnabled ? .gray : .orange)
                .accessibilityLabel(model.isEnabled ? "Turn Dynamic Island off" : "Turn Dynamic Island on")
                .help("Turning off hides the island. Existing timers and recordings continue.")
            }
            .padding(18)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 24)
            Form {
                Section {
                    Toggle("Expand on hover", isOn: $preferences.expandOnHover)
                    Toggle("Show volume, power, and microphone alerts", isOn: $preferences.showActivityAlerts)
                    Toggle("Play a sound when a timer finishes", isOn: $preferences.playTimerSound)
                    Picker("Display", selection: $preferences.displayID) {
                        Text("Automatic (prefer built-in notch)").tag("automatic")
                        ForEach(NSScreen.screens, id: \.self) { screen in
                            Text(screen.localizedName).tag(IslandWindowController.identifier(screen))
                        }
                    }
                    Toggle("Launch at login", isOn: Binding(get: { launchAtLogin }, set: { configureLogin($0) }))
                    if let loginError {
                        Text(loginError).font(.caption).foregroundStyle(.red)
                    }
                } header: { Text("Make it yours") }
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Browser, Music & Spotify")
                            Text("Automatically follows the active player. Desktop fallback may need access.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if model.media.needsAuthorization {
                            Button("Allow access") { model.media.requestAccess() }
                        }
                        Button(model.media.enabled ? "Disable" : "Enable") {
                            if model.media.enabled { model.media.disable() } else { model.media.enable() }
                        }
                    }
                    if let error = model.media.error ?? model.media.systemMediaError {
                        Text(error).font(.caption).foregroundStyle(.secondary)
                        Button("Retry Now Playing") { model.media.refreshFromUser() }
                    }
                } header: { Text("Now Playing") }
                Section {
                    LabeledContent("Open or close the island", value: shortcutAvailable ? "⌃ ⌥ Space" : "Use the menu bar icon")
                    LabeledContent("Collapse", value: "Escape or click outside")
                    Text("Drop files onto the island to keep them close. Pin it to leave controls open. Files on the shelf stay in their original location.")
                        .font(.caption).foregroundStyle(.secondary)
                } header: { Text("At your fingertips") }
            }
            .formStyle(.grouped)
            HStack {
                Text("Dynamic Island 0.2.0 · macOS 14+")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Open island") { model.showIsland?() }
                    .buttonStyle(.borderedProminent).tint(.orange)
                    .disabled(!model.isEnabled)
                Button("Quit") { NSApp.terminate(nil) }
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
        .frame(width: 520, height: 670)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            launchAtLogin = SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval
        }
    }

    private func configureLogin(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            launchAtLogin = SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval
            if SMAppService.mainApp.status == .requiresApproval {
                loginError = "Allow Dynamic Island in System Settings → General → Login Items."
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch {
            loginError = "Could not change launch at login: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
