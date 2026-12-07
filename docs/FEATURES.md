# Capabilities

Dynamic Island is a native Mac activity overlay. It uses activity from this Mac; it does not mirror an iPhone or provide every iPhone Dynamic Island integration.

## Available

| Experience | What this app does | Boundary |
| --- | --- | --- |
| Compact and expanded activities | Fits around a MacBook notch or floats at the top of another display. Hover, click, or press Control–Option–Space to open it; pin it to keep it open. | Uses one selected display. The shortcut falls back to the menu bar if another app has registered it. |
| Now Playing | Shows title, artist, playback state, and previous/play/pause/next controls for Apple Music and Spotify. | Metadata depends on the players' notifications. Connect music to read the initial state and enable controls; macOS may request Automation permission. Browser players and other media apps are not integrated. |
| Timer | Runs one focus countdown with 5-, 15-, 25-, and 45-minute presets, pause/resume, reset, a compact countdown, and optional completion sound. | Uses its own timer, not the macOS Clock app. The deadline remains correct across sleep; the timer does not survive quitting the app. |
| Battery and charging | Shows the Mac's internal battery percentage and charging state, with power-change and low-battery alerts. | External displays and desktop Macs do not supply an internal battery. Accessory and iPhone battery levels are not monitored. |
| Audio output | Controls output volume and mute, and shows output-device and volume-change alerts. | Some HDMI, USB, or external devices require their own volume controls. The app does not replace or suppress macOS's volume display. |
| Audio input activity | Shows an indicator when CoreAudio reports a process using an input stream. | Requires the system's process-activity properties. This is input activity, not caller identity or proof of a call. The monitor does not capture audio. |
| Voice recording | Records microphone audio, pauses/resumes, saves a local `.m4a` file, and reveals the latest recording in Finder. | Requires microphone permission. It does not record screen, system audio, or phone calls. Files are stored in `~/Library/Application Support/Dynamic Island/Recordings/`. |
| File shelf | Holds up to 12 local file or folder references. Drop files in, drag them out, open them, or reveal them in Finder. | The shelf lasts for the current app session. Removing a reference never deletes its original file. Moving the original can make a reference unavailable. |

## Not integrated

| iPhone or system experience | Current status |
| --- | --- |
| Third-party Live Activities, sports, deliveries, rides | No universal Live Activity feed or per-service integration. |
| Incoming/ongoing calls, caller details, answer/end controls | No Phone, FaceTime, or conferencing-app integration. An input-activity indicator is not a call detector. |
| Maps directions and navigation progress | No navigation integration. |
| Face ID, Touch ID, Apple Pay, authentication alerts | No system authentication or payment integration. |
| AirDrop progress and transfer completion | No AirDrop transfer observation. The file shelf is separate. |
| Screen-recording and camera status | No automatic hooks into other apps' screen recordings or camera use. The Record tab captures only microphone audio. |
| Universal notifications | No access to or replacement of other apps' notifications. |
| Alarm, stopwatch, or existing system timers | No macOS Clock integration. |
| iPhone mirroring, cellular signal, hotspot state | No iPhone companion, pairing, or phone-state feed. |
| Brightness, Focus mode, silent-mode transitions | No system integration for these states. |

## Permissions and storage

Playback Automation permission is requested only after enabling music controls. Microphone permission is requested only when starting a voice memo. The menu bar, timer, battery status, file shelf, volume controls, and audio-input activity monitor do not request Accessibility or Screen Recording permission.

Display choice, hover behavior, activity alerts, timer sound, and the latest recording path are stored locally in UserDefaults. Launch at login uses macOS Login Items and may need approval in System Settings. Music controls are enabled per app session. There is no server, account, or telemetry service in this implementation.

Implementation: [services](../Sources/DynamicIsland/Services), [overlay and settings](../Sources/DynamicIsland/Views), [window and activity coordination](../Sources/DynamicIsland/App).
