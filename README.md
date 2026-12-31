# AirPunch

Native macOS motion instrument by Sylwester Digital. **v0.1.0 / POC**.

AirPunch turns a webcam or local video into a playable surface. A finger is a virtual stick; crossing a circular pad triggers an original synthesized one-shot. No samples, web server, Python runtime, or external ML model are needed by the installed application.

## Play

1. Choose a built-in, USB, or other macOS-exposed video capture camera in **Input**. Grant Camera permission when prompted. Alternatively select an upright local movie; it loops silently.
2. Turn on **Edit pads** and drag the circles to positions in the video. Select a pad with the pointer or the Pad menu; change its Sound, Finger, and Radius. Add or remove up to twelve pads. Changes are saved locally.
3. Disable **Edit pads**, hold a hand in view and move an assigned fingertip across a ring. Both hands are tracked; the mapping applies to that finger on either hand. The default mapping is index.
4. Hit indicators, velocity-style meters, a hit count and elapsed time show the performance. **Mirror** changes the displayed coordinate system and resets active collisions. **Audition** plays a selected pad. **Mouse demo** lets you test hits with a mouse without camera access.
5. Only the collision synthesizer produces audio. Use Output to adjust its volume.

The app uses Metal for native video presentation, Apple Vision for on-device hand landmarks, AppKit for native pad editing and UI, AVFoundation for video and AVAudioEngine for polyphonic playback.

This is a 2D image-plane POC, not depth tracking. Clear lighting and unobstructed fingers are helpful. Camera tracking latency and reliability should be tested on the target Mac. Video input currently expects an upright, supported movie; rotated metadata, network streams, capture-card-specific SDKs, MIDI, recording, and in-app updates are future work. No camera recording is performed.

## Developer

See [developer workflow](app/README.md). Open `app/AirPunch.xcodeproj` in Xcode to run locally. The macOS 13+ build is intended to support Apple Silicon and Intel Metal-capable Macs.

The repository is `git@github.com:sylwesterdigital/airpunch.git`. Drop trusted source release ZIPs named `AIRPUNCH_RELEASE_vX.Y.Z.zip` into its `updates/` folder. The watcher validates a version bump, runs the staged tests and builds/signs/notarizes a universal DMG before publishing the source commit, tag and release. Nothing is auto-published from the app itself. No Sparkle or in-app update feed in v0.1.0.
