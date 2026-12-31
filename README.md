# AirPunch

Native macOS motion instrument by Sylwester Digital. **v0.2.4 — Motion Lab**.

AirPunch turns a webcam or local video into a playable surface. A finger is a virtual stick; crossing a circular pad triggers an original synthesized one-shot. It uses Metal for native video presentation, Apple Vision for on-device hand landmarks, AppKit for native UI, AVFoundation for source and session video, and AVAudioEngine for polyphonic sound.

## Live instrument

1. Choose a built-in, USB, or other macOS-exposed camera from **Input**, or open an upright local movie.
2. Turn on **Edit pads** to drag and resize circles. Assign an individual finger and sound to each of up to twelve pads.
3. Disable Edit pads and strike a circle with an assigned fingertip. The mapped finger applies to either hand.
4. Turn on **Mouse demo** to test with a pointer rather than a camera. Use **Audition** to test a voice. Output adjusts the synthesizer level.

Ten original procedural voices: kick, click, bell, zap, wood, snare, Reese bass, FM bass, acid stab and metallic hit.

## Motion Lab (v0.2.4)

Use **Play mode** to choose Pads (existing instrument), Air String (continuous synth) or Hybrid (both). In Air String or Hybrid, bring two index fingertips from distinct tracked hands together. A luminous line forms; move the fingertips apart to lower its pitch from 440 Hz toward 55 Hz. Beyond Reach the line breaks and the oscillator fades out; touch again to reconnect. Lost hand tracking also releases the oscillator. Choose Sine, FM glass, or Dark bass. The master Output control affects all sounds.

Reach is measured in fractions of the short image edge, not absolute centimeters. Click **Calibrate 15 cm**, then hold index fingertips about 15 cm apart, at the intended playing depth, until the three-second countdown ends. This calibrates the screen-space break threshold for that camera framing. Recalibrate after moving toward/away from the camera or changing framing. The Reach slider is also directly adjustable, and shows the threshold as a percentage. Mouse demo uses a fixed center fingertip and the moving mouse as a second finger, so no camera is required to test the string.

Enable **Skeleton + face** to overlay visible 2D body joints, full hand joint chains, eye outlines, lips, eyebrows and nose. The most prominent detected face shows coarse eye open/closed and mouth open/closed estimates based on landmark geometry. These are experimental thresholds; not every visible face/landmark is detected. No tongue or gaze classifier is included. Body/face results run on an optional separately throttled Vision queue; hand pads can run without it.

Air String and Hybrid are live-only for now: Studio still records and replays the existing pad-event sessions. Switch to Pads before recording. Future session schema work will store continuous parameter tracks and gesture link events. All inference and audio generation occur locally. Absolute depth and real stick-tip recognition are not part of this version.

## Session Studio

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
- v0.2.4: native Dock icon, skeleton/face diagnostic overlay, Air String and Hybrid live performance modes.
- v0.3.0: imported backing audio, tempo calibration, loop and count-in, deeper timeline editing and sample-accurate scheduling.
- v0.4.0: gesture mapping, continuous automation recording, expanded procedural synthesis and modulation parameters.
- Model Lab: capture and annotate examples, import trained Core ML object detectors, track percussion-stick endpoints, add custom gestures such as tongue-out; optional depth-aware input.
- v0.5.0: detachable reactive Metal shader output and performance mapping.
- v0.6.0: MIDI and synchronized audiovisual export.

## App updates

Starting with v0.2.3, installed release builds include Sparkle and the menu items **AirPunch → Check for Updates…** and **Automatically Check for Updates**. Install the first Sparkle-enabled DMG manually; later releases can be installed from inside the app. Automatic checks are enabled by default, but updates require user approval. Save the active session, stop recording or playback, select No source, and disable Edit pads/Mouse demo before checking or installing. Session packages and local pad mappings stay separate from the application.

The update feed uses AirPunch's GitHub Releases and an AirPunch-specific EdDSA identity in the developer's login Keychain, separate from Error. Signed appcasts and signed update archives are verified; the app and DMG remain Developer ID signed and notarized. Public download access to the release assets is required. The watcher does not change repository visibility.

## Developer / updates

See [developer workflow](app/README.md). Open `app/AirPunch.xcodeproj` in Xcode. macOS 13+ on a Metal-capable Mac; universal builds target arm64 and x86_64.

Drop trusted `AIRPUNCH_RELEASE_vX.Y.Z.zip` source ZIPs into the repository's `updates/` directory. Watcher 1.2.0 validates a version bump, tests staged source, builds/signs/notarizes universal DMG and app, generates signed Sparkle assets, and publishes source, tag and verified release. Failed pre-commit ZIPs can be quarantined with `--clean-failed`; a verified higher-version ZIP automatically supersedes a safe failure. Job logs, local history and published releases are retained.
