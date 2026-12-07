# Dynamic Island for Mac

**A native macOS notch overlay for music, timers, voice memos, files, and live system status.**

[Build and run locally](#run-it-locally) · [Capability matrix](docs/FEATURES.md)

![Dynamic Island in dark mode with an active focus timer, pause and reset controls, and battery status](docs/screenshots/timer.png)

This app brings Mac activities to the top of your display. It does not mirror an iPhone or reproduce every iPhone Dynamic Island feature. Calls, navigation, third-party Live Activities, and system authentication are not integrated; the [capability matrix](docs/FEATURES.md) documents each boundary.

## The problem

Changing a song, checking a countdown, or moving a file between apps can pull attention away from the window you're working in. Those small tasks are spread across separate apps and menu bar controls.

Dynamic Island puts them in one compact overlay that expands when needed. **The goal is to make frequent, short actions available without replacing the user's main workspace.**

## How it works

1. **Open the island.** Hover over the notch, click the overlay, or press Control–Option–Space. On a display without a notch, it appears as a floating capsule.
2. **Choose an activity.** Control Apple Music or Spotify, start a focus timer, record a voice memo, or use the file shelf.
3. **Keep the useful part visible.** Running timers and recordings remain visible in the compact state. Pin the expanded panel when you need its controls nearby.
4. **Respond to system changes.** See battery and charging status, adjust volume, and get brief audio-output and input-activity alerts.
5. **Return to your work.** Collapse with Escape, the shortcut, or a click outside. Configure hover behavior, alerts, display choice, and launch at login from Settings.

![The compact island in dark mode keeps a running timer visible](docs/screenshots/compact-active.png)

Music controls request Automation access only after being enabled. Voice recording requests microphone access when starting a memo. The app has no account, server, or telemetry service.

## Product decisions

| Decision | Trade-off |
| --- | --- |
| Native SwiftUI views inside an AppKit panel | Gives precise window placement and platform controls, while requiring explicit management of pointer events, focus, and Spaces. |
| Integrate Music and Spotify directly | Supports real metadata and playback without a web service; other players and browser tabs need separate integrations. |
| Prefer system change notifications | Avoids recurring battery and audio queries; device capabilities and app notifications still vary. |
| Store file references instead of copies | Files stay in their original locations and removing shelf items cannot delete originals; moved files must be added again. |
| Keep timers and the shelf within an app session | Makes the initial state predictable; quitting clears these activities rather than restoring them later. |
| Match public Mac capabilities explicitly | Provides useful local activities without claiming call, authentication, or universal Live Activity access. |

## Architecture

```mermaid
flowchart TD
    subgraph Inputs["Mac activity"]
        direction LR
        Players["Music / Spotify"] ~~~ Hardware["Battery / audio"] ~~~ Local["Timer / files / mic"]
    end
    subgraph State["App state"]
        direction LR
        Services["Observable services"] --> Model["IslandModel"]
    end
    subgraph Interface["Native interface"]
        direction LR
        Panel["AppKit panel"] --> Views["SwiftUI activities"]
    end
    Inputs --> State --> Interface
```

Everything runs on the Mac. [IslandCore](Sources/IslandCore) contains the independently tested timer, shelf, and screen geometry. [Services](Sources/DynamicIsland/Services) translate system events into observable state; [App](Sources/DynamicIsland/App) coordinates presentation and window behavior.

## Hard problems

**A timer must survive sleep correctly.** Decrementing a counter would miss time while the Mac sleeps. [FocusSession](Sources/IslandCore/FocusSession.swift) stores a deadline and derives the remaining time. A test advances a 1,500-second session by 2,000 seconds and verifies completion happens once; pause/resume tests preserve the remaining duration.

**The overlay must fit different screen coordinates.** Notch geometry comes from the screen's safe areas, while positioning uses that display's full frame. [Geometry tests](Tests/IslandCoreTests/IslandGeometryTests.swift) cover the camera gap and a second display whose origin is negative. Pointer handling limits interaction to the visible island instead of its larger transparent hosting window.

**Player automation can stall or fail.** Playback uses an asynchronous, owned `osascript` process. [MediaController](Sources/DynamicIsland/Services/MediaController.swift) handles denied access and failures, cancels work when disabled, and stops a stalled child after 30 seconds. Manual probes exercised success, script errors, cancellation, and the timeout path.

**System monitoring must stay quiet when idle.** A live sample exposed an audio-listener registration loop. [AudioMonitor](Sources/DynamicIsland/Services/AudioMonitor.swift) now keeps system observers alive and changes device observers only when their identities change. An isolated five-second probe recorded **zero new registrations and zero callbacks** after initialization. Input indicators use process-level recording state, rather than treating headset playback as microphone use.

## Results

| Check | Observed result |
| --- | --- |
| Core behavior | **15 Swift test functions across 4 suites passed**, including parameterized duration and formatting cases. |
| Timer coverage | Deadline expiry, completion once, pause/resume, reset, invalid transitions, clock rollback, and bounded input. |
| Shelf coverage | Remote/missing-file rejection, path normalization, duplicate removal, capacity, and removing items to make room. |
| Display coverage | Notch spacing and placement on an external screen with a negative origin. |
| Release packaging | The release executable built, the `.app` bundle was assembled, and its ad-hoc signature passed verification. |
| Overlay regressions | Passive expansion preserves keyboard focus; replacement alerts still collapse after their final timeout. |
| Manual interface checks | Started, paused, resumed, and reset a timer; added and cleared a repository file; opened via keyboard shortcut and dismissed with Escape. |
| App startup | The bundled app's smoke launch exited with status **0**. |
| Service probes | Read the Mac's actual audio output; exercised scripting success, error, cancellation, and timeout recovery. |

The [CI workflow](.github/workflows/ci.yml) runs the tests and builds the app on macOS. These checks do not establish performance, energy use, or user outcomes. Playback permission flows, microphone recording, display changes, and device connections also need hands-on validation across hardware.

## How it was built

1. **Establish the native shell.** Set up a Swift package, app bundle, and pure screen geometry with notch and external-display tests.
2. **Add local activities.** Implement deadline-based focus sessions, IOKit battery updates, and a bounded file-reference shelf.
3. **Connect system services.** Add Music/Spotify metadata and control, CoreAudio output and input observation, and local microphone recording.
4. **Integrate the overlay.** Add compact and expanded views, a global shortcut, settings, activity alerts, and reproducible view captures; review focus and dismissal behavior.

## Tech stack

| Layer | Technology |
| --- | --- |
| Interface | SwiftUI, AppKit `NSPanel`, SF Symbols |
| State | Swift Observation, main-actor isolation |
| System integrations | IOKit, CoreAudio, AVFoundation, ServiceManagement, Carbon hot keys |
| Playback | Player notifications and opt-in JavaScript for Automation |
| Testing | Swift Testing; pure `IslandCore` value models |
| Build | Swift Package Manager, shell scripts, local ad-hoc code signing |
| Dependencies | Apple frameworks only; no third-party packages |

## Run it locally

Requires **macOS 14 or later** to run and a **Swift 6.2 or later** toolchain to build, such as Xcode 26. The current local build was checked with Swift 6.3.3.

```bash
# Clone the source
git clone https://github.com/bhnsadhu/dynamic-island.git
cd dynamic-island

# Run the behavior and regression tests
swift test

# Build the release app bundle and open it
./scripts/run.sh

# Build and verify the bundle without launching
./scripts/build.sh

# Optional: build and copy into your user Applications folder
./scripts/build.sh --install
```

The build outputs are `build/Dynamic Island.app` and `build/Dynamic-Island-macOS.zip`. You can also copy the app manually to `~/Applications`. The install script refuses to overwrite an existing installation. Quit the running app before replacing it.

There are no environment variables or API keys to configure. The local bundle is ad-hoc signed, not a notarized distribution. Open its menu bar icon for Settings or Quit; it does not add a Dock icon.

## Project structure

```text
Sources/
  DynamicIsland/
    App/             # Lifecycle, panel, shortcuts, preferences, captures
    Services/        # Media, audio, battery, timer, shelf, recording
    Views/           # Expanded activities, compact island, settings
  IslandCore/        # Pure timer state, shelf collection, geometry
Tests/               # Core behavior and overlay regression tests
Resources/           # App bundle metadata and permission descriptions
scripts/             # Build, run, installation, and icon generation
docs/                # Capability boundaries and interface screenshots
.github/workflows/   # macOS test and build workflow
```

## What's next

- **Current boundaries:** Music and Spotify only; no universal Live Activities, calls, Maps, Face ID, AirDrop progress, or iPhone mirroring. See the [complete matrix](docs/FEATURES.md).
- **Persistence:** Timers and shelf contents reset when the app quits. Recordings and preferences stay on the Mac; music controls are enabled per session.
- **Device coverage:** Validate display reconnection, full-screen Spaces, external audio controls, and input indicators on more hardware and supported macOS releases.
- **Distribution:** Add a notarized release process and test updates from an installed app.
- **Measurement:** Profile idle energy, memory use, and interaction responsiveness; evaluate whether the overlay reduces interruptions during real work.

[Capabilities and permissions](docs/FEATURES.md) · [Core tests](Tests/IslandCoreTests) · [Build workflow](.github/workflows/ci.yml)
