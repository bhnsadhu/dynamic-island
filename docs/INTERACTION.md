# Activity behavior

Dynamic Island follows the iPhone's compact, expanded, and temporary activity pattern, adapted to a pointer and a MacBook notch.

## When it appears

| State | Presentation |
| --- | --- |
| Turned off | No overlay, hover response, or visual activity alerts. The control window still works. |
| On, nothing happening | Invisible and click-through. Normal battery level and shelf contents do not keep it visible. |
| Pointer at the notch | Opens controls after a short hover; leaving collapses them unless pinned. |
| Music playing, timer running/paused, voice memo recording/paused, or microphone input active | Compact activity indicator. Hover opens the relevant controls. |
| Power, volume, or timer completion | Brief banner; returns to the ongoing activity or disappears. It does not take keyboard focus. |
| Two activities | Primary state plus a secondary indicator, such as timer + music. |

The Mac's physical camera notch remains visible when the overlay is hidden. On a display without a notch, the hover target is the same top-center area used by the active capsule.

Turn on/off from the app's control window or menu bar. The choice survives relaunch. Turning off hides the overlay; it does not cancel timers or discard recordings. Quit stops the app and saves an active recording.

Clicking the app in Applications opens the control window again. Starting at login stays quiet. The menu bar item remains available while the app is running.

## Basis

Apple's [Live Activities guidance](https://developer.apple.com/design/human-interface-guidelines/live-activities.md) describes compact and expanded presentations, multiple concurrent activities, restrained alerts, and removing ended activities. The invisible idle state, hover target, 180 ms opening delay, 450 ms closing delay, and three-second banners are Mac-specific choices.

A desktop file shelf and app-owned focus timer are additional Mac tools. They do not claim access to AirDrop transfer progress or the macOS Clock app. See [Capabilities](FEATURES.md) for exact integration boundaries.
