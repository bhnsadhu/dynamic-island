# MediaRemote Adapter

Source: <https://github.com/ungive/mediaremote-adapter>

Pinned commit: `9e9dcbe4f05e322a35e818c256b3e960c3a74f28`

License: BSD 3-Clause; the original notice is in `LICENSE` and is included in the app bundle.

This directory contains the unmodified upstream Perl shim, public header, and Objective-C sources needed for playback metadata and controls. The `src/test/NowPlayingTest.h` header provides the test-client identifier used to ignore metadata created by another copy of the upstream diagnostic tool. The diagnostic implementation, test client executable sources, upstream build files, and downloaded binaries are excluded. `Info.plist` is local framework packaging metadata.

`scripts/build-media-remote.sh /path/to/Application.app` compiles these local sources with the installed Xcode toolchain for arm64 and x86_64, targeting macOS 14 or later. It needs no network access, package manager, CMake installation, or additional entitlements. It ad hoc signs the framework before the containing app is signed. A release distributor can replace the signatures with their own identity, signing the framework before the app.

The app bundles:

- `Contents/Frameworks/MediaRemoteAdapter.framework`
- `Contents/Resources/MediaRemote/mediaremote-adapter.pl`
- `Contents/Resources/MediaRemote/LICENSE`

The helper is loaded by `/usr/bin/perl`, using absolute paths:

```sh
/usr/bin/perl /path/to/mediaremote-adapter.pl /path/to/MediaRemoteAdapter.framework stream --no-diff --debounce=100
```

This uses macOS's private MediaRemote framework and the existing identity of Apple's system Perl process. It does not modify SIP, entitlements, security settings, or the system Perl binary. Apple can change or remove this behavior; it is not a supported public API or a promise of App Store compatibility. Media must be published to the Mac's system Now Playing session by the source application or browser.

`stream` emits one JSON object per line with `type`, `diff`, and `payload`. With `--no-diff`, each payload replaces the previous state, and an empty dictionary clears it. `--micros` provides integer microseconds for duration, elapsed time, and the Unix timestamp. The app must stop the helper when automatic media detection is disabled or the app exits, discard diagnostic environment variables, and handle failure without repeatedly restarting a failing helper.

Only explicit user playback actions should invoke `send` or `seek`. Commands are play `0`, pause `1`, toggle play/pause `2`, next `4`, and previous `5`. The `supportedCommands` list identifies the commands enabled by the current player. The seek argument is in microseconds. Do not use `--force` or the upstream `test` command. The latter can publish synthetic playback; its implementation and executable are intentionally absent from this build.
