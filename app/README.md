# AirPunch native developer workflow

## Local app without Apple distribution credentials

Requires macOS 13 or later, Xcode (recommended 16+), Python 3.10+, and a Metal device. First launch Xcode to finish installation of its components. In an empty temporary directory, extract the source ZIP; then:

```sh
cd /path/to/extracted/source
./watch-updates.sh --check-zip /path/to/AIRPUNCH_RELEASE_v0.2.1.zip
./app/scripts/build-release.sh --development --output "$PWD/local-build"
open "$PWD/local-build/AirPunch.app"
```

The build script runs offline Python archive/Git tests, builds for the host architecture, signs ad hoc and invokes the executable's `--self-test` before copying the app. This is not a notarized distributable. If you already have Xcode open, build/run `app/AirPunch.xcodeproj`, scheme AirPunch.

### On-device acceptance checklist

- Select camera and confirm permission changes are handled.
- Show the palms, then index tips of both hands; verify sticks follow landmarks including with Mirror on/off.
- Drag and resize pads in Edit mode, then disable editing. Check one hit on entry, no repetition while holding, re-trigger after leaving, correct finger assignment and velocity response.
- Test Mouse demo without a source, all six voices and overlapping hits.
- Select a landscape H.264 video file, confirm it loops silently with tracking.
- Quit/reopen, confirm mapping persisted; disconnect/reconnect camera, refresh and select it again.
- Check CPU/GPU usage and latency on your specific Mac. Tracking is best-effort; this version is not calibrated for musical performance or physical-depth collisions.

## Session Studio acceptance checklist (v0.2.1)

- Start Mouse demo with no camera; open Studio, uncheck Record video, and record several strikes. Stop; verify per-pad timeline lanes and hit velocities. Replay with Play video off and no camera.
- Record a short take with camera and Record video enabled. Stop and wait for the writer. Confirm the raw video preview runs alongside the recorded hits; saved video is silent and original orientation.
- Save a session to a new .airpunch package; open it and check replay, video and saved pad data. Save drums only to another filename; reopen the event-only package.
- Change playback sound on one lane and verify the same hit timing with a different voice. Original recorded voices remain intact.
- Set the BPM/grid, enable Quantized playback, and vary Strength. Raw event markers remain present while adjusted markers move; turn it off for original timing.
- Turn on Metronome before record or play; confirm accents every four beats and that metronome is excluded from recorded hit counts.
- Seek via the ruler and slider, pause/resume, and replay a session; verify no events from the live camera are accidentally triggered during replay.
- Quit with unsaved recording to check the discard warning; verify Save session never overwrites an existing package. Save under a new filename for revisions.
- Test camera/video writer on both Mac architectures when possible. Dropped frame counts are reported. The native test includes synthetic frame encoding, but does not exercise real camera permission or performance.

## Repository / release watcher

Use the existing clone at:

```sh
cd /Users/smielniczuk/Documents/works/airpunch
git status
git remote -v
```

Use a clean main branch with origin pointing to `git@github.com:sylwesterdigital/airpunch.git`. The initial watcher allows an existing bare README headed **# airpunch**; other unmanaged files will not be overwritten. Do not extract the entire ZIP into the clone: staging, ownership, and version validation belong to the watcher.

Copy the provided standalone watcher to the repository root (on first use, extract that exact member if only the release ZIP is available):

```sh
ZIP="$HOME/Downloads/AIRPUNCH_RELEASE_v0.2.1.zip"
unzip -p "$ZIP" watch-updates.sh > watch-updates.sh
chmod +x watch-updates.sh
./watch-updates.sh --check-zip "$ZIP"
```

For distribution, have a valid Developer ID Application certificate/private key, Apple notarization credentials, and authenticated GitHub CLI with repository write permission.

```sh
gh auth status --hostname github.com
./watch-updates.sh --configure --profile AirPunchNotary
mkdir -p updates
cp "$ZIP" updates/
./watch-updates.sh --once
```

If you have an existing working notarization credential profile from Error, you may specify that profile instead; the watcher stores only the certificate fingerprint and profile name in local state. It does not store passwords in source.

For subsequent releases, reuse the existing configured watcher; do not recreate its signing profile or copy another watcher over it. Start the watcher continuously with `./watch-updates.sh --watch`; or install a login LaunchAgent using `./watch-updates.sh --install-agent`. Stop the foreground watcher with Ctrl-C. Use only one watcher at a time.

Sequence: validate the ZIP manifest and hashes; confirm main and remote/tag state; stage source; run offline/native tests; build universal arm64/x86_64; verify identity and architecture; sign app with hardened runtime/camera entitlement; notarize and staple app and DMG; commit managed source; push main/tag atomically; publish verified assets to a GitHub draft release and then publish it; archive the processed source ZIP.

The installable output is `dist/AirPunch-X.Y.Z-universal.dmg` with checksum, plus a GitHub Release. The watcher leaves failed ZIPs and logs intact under `.airpunch-release/`. Use `./watch-updates.sh --status` and inspect build.log in the job's artifacts. After correcting an environment issue run `./watch-updates.sh --once --retry`. Published version tags and assets are never overwritten.

## Future releases

Edit `app/Version.xcconfig`, increasing both MARKETING_VERSION and CURRENT_PROJECT_VERSION, update `app/RELEASE_NOTES.md`, and run offline tests:

```sh
python3 -B -m unittest discover -s app/tests -v
python3 app/scripts/package-update.py --output /path/to/outgoing
./watch-updates.sh --check-zip /path/to/outgoing/AIRPUNCH_RELEASE_v0.3.0.zip
```

Move the new ZIP atomically into updates/ on the Mac (e.g. copy to a temporary filename and rename). The manifest checks integrity, not publisher identity: process only trusted source ZIPs from your own workflow. The update executes native builds, tests and local release commands.

## Architecture

- VideoSource: AVFoundation camera/movie capture; serial Vision worker, skipping analysis frames while busy.
- VideoRenderer: MetalKit quad rendering through CVMetalTextureCache; aspect-fit and mirror.
- Stage: native AppKit overlay, circles, finger sticks, dragging and hit flash.
- HitEngine: normalized pad geometry; swept-segment overlap; per-finger/pad contacts; motion velocity, cooldown, exit margin and missing-sample reset.
- Synth: 16 player nodes and six deterministic precomputed one-shot AVAudioPCMBuffer voices.
- SessionData: versioned package metadata, immutable raw hit and landmark streams, quantization and playback overrides, event cursor, validated safe package reads/writes.
- SessionVideoRecorder: bounded asynchronous H.264 MOV encoding (raw source only), timestamp offset and dropped-frame count.
- SessionStudio / SessionTimeline: detachable recorder and transport, read-only hit lanes, seek, tempo/grid/strength, per-pad voice overrides, raw video preview, portable package or drums-only copy.
- NativeSmokeTest: geometry, finger mapping, swept collision, exit/reacquire, waveform sample bounds, Metal pipeline setup, recording metadata round-trip, transport cursor, quantization, and synthetic video encoding. No camera permission or audio playback required.
