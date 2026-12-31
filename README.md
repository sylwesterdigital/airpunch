# AirPunch

Native macOS motion instrument by Sylwester Digital. **v0.2.3 — Studio and signed updates**.

AirPunch turns a webcam or local video into a playable surface. A finger is a virtual stick; crossing a circular pad triggers an original synthesized one-shot. It uses Metal for native video presentation, Apple Vision for on-device hand landmarks, AppKit for native UI, AVFoundation for source and session video, and AVAudioEngine for polyphonic sound.

## Live instrument

1. Choose a built-in, USB, or other macOS-exposed camera from **Input**, or open an upright local movie.
2. Turn on **Edit pads** to drag and resize circles. Assign an individual finger and sound to each of up to twelve pads.
3. Disable Edit pads and strike a circle with an assigned fingertip. The mapped finger applies to either hand.
4. Turn on **Mouse demo** to test with a pointer rather than a camera. Use **Audition** to test a voice. Output adjusts the synthesizer level.

Ten original procedural voices: kick, click, bell, zap, wood, snare, Reese bass, FM bass, acid stab and metallic hit.

## Session Studio (new)

Open **Session…** in the main window. In Studio:

- Choose whether to **Record video**, then press **Record**. Play the pads in the main window. Hit timestamps, velocities, pad and sound IDs, finger IDs, and sampled fingertip positions are stored independently from video. Mapping and source changes are locked while recording.
- **Stop** finalizes the optional silent H.264 MOV. The source video is raw (unmirrored; no overlay or mic) and is shown in Studio during replay. Camera access is not needed to replay a saved session.
- **Play**, **Pause**, **Stop**, or click the timeline/position slider to seek. Use Zoom to view a narrower time span. Clicking close to a hit displays its original timing, sound and velocity. Disable **Play video** to replay instrument events alone.
- Choose a pad and a **Playback sound** override to audition a new instrument without changing the original captured event voice.
- Set BPM, metronome, quantization grid and strength. Quantized playback never changes raw hit data. The visual timeline displays raw and adjusted positions. The metronome clicks on the transport during recording or playback; it is not recorded as a hit.
- **Save session** writes a portable `.airpunch` package with `session.json` and the optional `camera.mov`. **Save drums only** writes a separate event-only package. **Open…** restores a package and its playback settings. Use a different filename when saving a revision; an existing package is never overwritten.

The native UI uses a temporary working directory for the unsaved take. Save before discarding it or quitting. A single recording is limited to 30 minutes/120,000 hits. The original recording is kept in the package; playback overrides and quantization are metadata.

Raw video and synthesized event playback share a monotonic session timeline, but the initial transport uses timed event dispatch and best-effort video sync. It is not yet a sample-accurate DAW. Vision, 2D collisions and capture performance depend on the Mac and lighting. Live camera input remains local.

## Roadmap

- v0.2.0: recording, session files, Studio event timeline, transport, initial metronome and quantization, additional synth voices.
- v0.3.0: imported backing audio, tempo calibration, loop and count-in, deeper timeline editing and sample-accurate scheduling.
- v0.4.0: expanded procedural synthesis and modulation parameters.
- v0.5.0: detachable reactive Metal shader output and performance mapping.
- v0.6.0: MIDI and synchronized audiovisual export.

## App updates

Starting with v0.2.3, installed release builds include Sparkle and the menu items **AirPunch → Check for Updates…** and **Automatically Check for Updates**. Install the first Sparkle-enabled DMG manually; later releases can be installed from inside the app. Automatic checks are enabled by default, but updates require user approval. Save the active session, stop recording or playback, select No source, and disable Edit pads/Mouse demo before checking or installing. Session packages and local pad mappings stay separate from the application.

The update feed uses AirPunch's GitHub Releases and an AirPunch-specific EdDSA identity in the developer's login Keychain, separate from Error. Signed appcasts and signed update archives are verified; the app and DMG remain Developer ID signed and notarized. Public download access to the release assets is required. The watcher does not change repository visibility.

## Developer / updates

See [developer workflow](app/README.md). Open `app/AirPunch.xcodeproj` in Xcode. macOS 13+ on a Metal-capable Mac; universal builds target arm64 and x86_64.

Drop trusted `AIRPUNCH_RELEASE_vX.Y.Z.zip` source ZIPs into the repository's `updates/` directory. Watcher 1.2.0 validates a version bump, tests staged source, builds/signs/notarizes universal DMG and app, generates signed Sparkle assets, and publishes source, tag and verified release. Failed pre-commit ZIPs can be quarantined with `--clean-failed`; a verified higher-version ZIP automatically supersedes a safe failure. Job logs, local history and published releases are retained.
