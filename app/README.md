# AirPunch native developer workflow

## Local app without Apple distribution credentials

Requires macOS 13 or later, Xcode (recommended 16+), Python 3.10+, and a Metal device. First launch Xcode to finish installation of its components. In an empty temporary directory, extract the source ZIP; then:

```sh
cd /path/to/extracted/source
./watch-updates.sh --check-zip /path/to/AIRPUNCH_RELEASE_v0.2.12.zip
./app/scripts/build-release.sh --development --output "$PWD/local-build"
open "$PWD/local-build/AirPunch.app"
```

The build script runs offline Python archive/Git tests, builds for the host architecture, signs ad hoc and invokes the executable's `--self-test` before copying the app. This is not a notarized distributable. If you already have Xcode open, build/run `app/AirPunch.xcodeproj`, scheme AirPunch.

### On-device acceptance checklist

- Select camera and confirm permission changes are handled.
- Show the palms, then index tips of both hands; verify sticks follow landmarks including with Mirror on/off.
- Drag and resize pads in Edit mode, then disable editing. Check one hit on entry, no repetition while holding, re-trigger after leaving, correct finger assignment and velocity response.
- Test Mouse demo without a source, all ten voices and overlapping hits.
- Select a landscape H.264 video file, confirm it loops silently with tracking.
- Quit/reopen, confirm mapping persisted; disconnect/reconnect camera, refresh and select it again.
- Check CPU/GPU usage and latency on your specific Mac. Tracking is best-effort; this version is not calibrated for musical performance or physical-depth collisions.

## Session Studio acceptance checklist (v0.2.12)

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

Stop the running watcher first (Ctrl-C for a foreground watcher, uninstall the LaunchAgent first if using one). If watcher 1.2.0 is already installed, keep it; otherwise install the exact watcher from the v0.2.12 ZIP once. Do not stage or commit the script manually; the watcher accepts the exact checksum matching the incoming release, and manages the release commit:

```sh
ZIP="$HOME/Downloads/AIRPUNCH_RELEASE_v0.2.12.zip"
mkdir -p updates
unzip -p "$ZIP" watch-updates.sh > updates/watch-updates.new
bash -n updates/watch-updates.new
chmod +x updates/watch-updates.new
mv updates/watch-updates.new watch-updates.sh
./watch-updates.sh --check-zip "$ZIP"
./watch-updates.sh --version
```

For distribution, have a valid Developer ID Application certificate/private key, Apple notarization credentials, and authenticated GitHub CLI with repository write permission. Sparkle's current feed needs publicly downloadable releases; run `gh repo view sylwesterdigital/airpunch --json visibility` to verify. A private repository is not changed automatically; an alternative authenticated or public artifact feed would need to be designed intentionally.

```sh
gh auth status --hostname github.com
# Only for first-ever setup; skip if AirPunchNotary is already configured:
# ./watch-updates.sh --configure --profile AirPunchNotary
mkdir -p updates
cp "$ZIP" updates/.incoming-v0.2.12.zip
mv updates/.incoming-v0.2.12.zip "updates/$(basename "$ZIP")"
./watch-updates.sh --once --retry
```

If you have an existing working notarization credential profile from Error, you may specify that profile instead; the watcher stores only the certificate fingerprint and profile name in local state. It does not store passwords in source.

For subsequent releases, reuse watcher 1.2.0+ and the existing signing profile. The watcher installs later verified watcher changes as part of their source release. Start the watcher continuously with `./watch-updates.sh --watch`; or install a login LaunchAgent using `./watch-updates.sh --install-agent`. Stop the foreground watcher with Ctrl-C. Use only one watcher at a time.

Sequence: validate the ZIP manifest and hashes; confirm main and remote/tag state; stage source; run offline/native tests; build universal arm64/x86_64; verify identity and architecture; sign app with hardened runtime/camera entitlement; notarize and staple app and DMG; commit managed source; push main/tag atomically; publish verified assets to a GitHub draft release and then publish it; archive the processed source ZIP.

The installable DMG is `dist/AirPunch-X.Y.Z-universal.dmg` with checksum, plus a GitHub Release. The signed update ZIP, signed appcast, update metadata and any delta are archived under `dist/vX.Y.Z/` and published to GitHub alongside the DMG.

## Motion Playground acceptance checklist (v0.2.12)

1. Install the signed DMG/update. Confirm the AirPunch Dock and Finder icon.
2. With no camera, select Air String and Mouse demo. Hover the center dot and move outward: a wave appears, pitch drops, and the string breaks beyond Reach. Move back to the center to recreate it. Exit the stage; sound should fade. Verify all four oscillator tones and master Output.
3. Choose a camera. Disable Mouse demo. Bring two index fingertips together as in the user screenshot. The visible collision disks should overlap and the waveform should form. Tune Touch downward for false contacts or upward for missed contacts. Stretch ~2.5× farther than before. Cover a hand briefly, then longer; sustained loss must release the link. Test the 15 cm calibration, which now scales to ~37.5 cm projected string break distance.
4. Select Soap Bubble. Observe motion over the video viewport, all four wall bounces, and procedural sounds. Strike the bubble from below, above, left and right with moving index tips; verify deflection follows the impact direction and speed. Mouse demo also works. Move the pointer away or disable video; virtual fingertip disappears, no phantom bounces.
5. Select Air Frame. Bring the two index tips AND the two thumb tips together. Spread and reshape the four corners. Verify distinct colored edges and independent pitches. Stretch past Reach (calibrate at 15 cm for approximate 50 cm max projected span) to pop, release all voices, then touch both pairs again. Mouse demo starts at the center and moves the opposite edge.
6. Verify Hybrid and skeleton/face overlay in every live mode. Source changes, mirroring and mode changes must release sustained voices and reset gesture state. Switch to Pads and record/replay a session. Non-Pads recording is deliberately blocked until continuous automation is supported.
7. Stop source and Mouse demo; verify Sparkle update checks as before.

## Spatial and facial game acceptance (v0.2.12)

1. With Air Frame linked, use stereo headphones. Keep the frame centered; the top and bottom voices should be near center, with left/right edges spread independently. Translate the frame horizontally and check that the on-screen pan indicators and audible positions move smoothly. Repeat with Mirror toggled. Air String also pans by its midpoint.
2. With Adaptive depth enabled, calibrate using two index fingertips held 15 cm apart at a comfortable playing depth. Create a string or frame, keep the physical hand span roughly fixed, and move hands and head closer to the camera and then farther away. Verify the scale/status changes and the link does not pop merely because of the larger projection. Test actual overextension and re-touch. Turn the checkbox off for fixed projection and recalibrate if changing the source or the performer.
3. Choose Bubble Mouth Catch. Keep the mouth closed while it overlaps a bubble (no score), then open it and move or guide the bubble into the mouth. Verify +1, a visible burst, a procedural bell and respawn. Cover the face and verify the mouth target clears.
4. Choose Bubble Blink Laser. With eyes comfortably open, tilt the head until a guide intersects the bubble. Wink or blink; verify a brief ray, one score when intersecting, burst and respawn. Hold the eye closed: no repeated fire. Reopen and blink after a short interval. Try missing intentionally. Cover the face and verify no stale aim. Both games work with Skeleton + face unchecked.
5. Check actual camera latency and stereo output on the target Mac. Native deterministic self-tests cover projection ratios, stereo coordinates, frame reach, blink transitions, ray intersection, swept mouth catch, cooldown and stale landmarks, but not the physical camera or speaker response.

## 3D Gaze & Bubble Playground acceptance (v0.2.12)

1. Choose 3D Gaze Laser with camera and good lighting. Look straight ahead: unlike Bubble Blink Laser, the projected beams emerge from each eye toward the foreground, not automatically toward the top. Turn left/right, raise/lower the head, and roll it. Verify the guides track orientation and the endpoint reticles move.
2. Keep the head still, then move the eyes within their sockets; when reliable pupil landmarks are available the guide positions should respond. Blink/wink with a reticle over a bubble and confirm the shot starts at the eye, widens along the projection, scores once, pops the bubble and respawns. Verify misses don't score. If pupils are unavailable, the status reads HEAD AIM and the head still steers. Toggle Mirror and check horizontal aim reverses. The virtual target plane is approximate; webcam gaze and depths are not calibrated physical tracking.
3. Choose Bubble Mouth Loop. Close/open to release exactly one bubble from the mouth. Keep the mouth open: no further spawn and no immediate self-catch. After departure, close and reopen, move into the bubble, and verify it is held at the mouth with a score and catch sound rather than replaced. Close and open again to release the same bubble. Cover the face while flying or held: no phantom catches or releases; the flying bubble keeps bouncing.
4. Choose Bubble Head Bounce. With Skeleton + face off, move the face oval toward the ball. Verify it bounces off the displayed tilted ellipse with directional velocity and scores head impacts; wall bounces don't count. The forehead curve is an approximation. Cover the face to remove the collider; hand movements must not affect the ball. Enable Skeleton + face and verify visual landmarks without enabling finger collisions in this mode.
5. Verify all old modes, mirror/source changes, score reset and pad recording. The face games remain live-only. Native deterministic tests exercise virtual projection, ray/sphere hits and misses, pre-blink pupil caching, single-bubble lifecycle, and moving/rotated oval bounces. They do not exercise actual camera inference, latency, eye-gaze accuracy or audio on hardware.

## Eye Tracking Pro acceptance (v0.2.12)

1. Start a live camera in AirPunch, then open Eye Tracking Pro. Verify the instrument is silent, the study is separate from real pointer motion, and no background recording starts. Without a live camera saved studies should still open.
2. Arrange the target app. Choose one monitor, Capture UI, grant Screen Recording permission if requested. Confirm the screenshot shows the target UI rather than AirPunch. On macOS 13 use Import screenshot for each selected display. Confirm all supplied screenshots match display aspect.
3. Check the readiness line for both eyes and their pixel widths. Calibrate+verify: follow the center and 4×4 grid (17 training dots) and then five independent dots per display. Keep your chair/camera fixed and use eye motion, not just head motion. Verify the ring fills with distinct valid binocular measurements, Escape cancels, low visibility waits/fails with guidance, and validation reports mean and p90 error plus measured count. White/orange Accuracy points should show target/estimate pairs. Repeat under different lighting or with a closer camera and compare actual validation errors; check independent validation on each selected monitor. On multiple monitors check negative origins and desktop gaps.
4. Hold your head fixed and look between the screen corners. Verify the estimate responds to eye movement, small noise is damped, larger changes respond promptly, and no interpolation bridges blink/dropout. Cover one eye, move substantially closer/farther, then return. Missing pixel observations show head-only (excluded from default heatmap); substantial seating changes require recalibration. Use Keyboard reference, look down and check the estimated keyboard state. Look beyond screen edges, blink and hide the face; these states should not accumulate screen heat.
5. Start Record study after consent. If verification is poor, the dialog must explicitly warn and require Record experimental. AirPunch windows hide; the menu bar visibly offers Stop Eye Study. Work in the same static UI. Stop via menu bar or AirPunch menu: screenshot overlay, timed virtual cursor, gaze/pupil/head graphs, state strip, scrub/seek, play/pause and trail should work. Confirm the real mouse never moves as a result of gaze estimates.
6. Toggle Heatmap and Include head-only, export PNG. Save a fresh .airpunchgaze package; verify per-display screenshots, study.json, samples.csv, and correct recorded state/time/raw head/pupil fields, raw gaze prediction, filtered position, confidence and calibration verification targets. Verify the accuracy overlay is not burned into exported heatmap PNGs. Reopen through Finder without a live camera; the prior screenshots and cursor replay should remain intact. Refuse overwrite of existing study packages.
7. Camera/display changes invalidate the live calibration; display changes during recording stop the take safely. Closing the study restores instrument operation; unsaved data blocks automatic update/quit until handled. Verify ordinary session and all motion modes still work. Native synthetic tests cover original-pixel iris movement, BGRA crop geometry, stable fixation, independent validation/coverage, adaptive filtering, seating changes, display geometry, blink/keyboard/gap states, dwell, seeking and package roundtrip; actual screen permissions, calibration performance and webcam accuracy must be tested on Mac.

## Failed release cleanup

Watcher 1.2.0 retains build and transaction logs in `.airpunch-release/jobs/` and quarantines failed source ZIPs under `updates/failed/vX.Y.Z-HASH/` (with a failure.json receipt). It does not delete source or history. If a failed version has a stable valid higher-version/higher-build source ZIP queued, the watcher can clean the lower failure automatically and continue:

```sh
./watch-updates.sh --once
```

To clean recorded failures without waiting for a successor, stop any running watcher and execute:

```sh
./watch-updates.sh --status
./watch-updates.sh --clean-failed
```

Only failures that never passed the validated pre-commit checkpoint (or failed before staging) can be quarantined. The watcher checks local tags, remote tags, release existence and transaction base/phase. Built, applying, committed, pushed or published transactions are never skipped; run `./watch-updates.sh --once --retry` to resume them. Network or state uncertainty stops cleanup. Existing release assets are never deleted or overwritten. A failed build that has been fixed locally can be retried with `--once --retry` when the same trusted ZIP is still queued; a changed source requires a new versioned package. Do not modify stage files manually.

## In-app updates (Sparkle)

The first Sparkle-enabled release must be installed from its notarized DMG once, since earlier builds cannot check for updates. Subsequent AirPunch → Check for Updates… installs from the signed GitHub appcast. Automatic checks are enabled by default and can be disabled in the app menu. Actual update installation needs user approval; checks/relaunch are deferred until no unsaved session, recording, playback, file operation, camera/file source, Edit pads or Mouse demo is active.

The release script pins Sparkle 2.11.1, downloads the official release binary and checks the published SHA-256 digest, selects the universal framework, and creates or reuses a permanent EdDSA private key in the login Keychain using account `com.sylwesterdigital.airpunch`. This key is distinct from Error's, and is never included in source or the app. The public key is recorded in local `.airpunch-release/sparkle/` and in the release bundle and metadata. Preserve the original private key securely; if a published key exists but is missing locally, the build refuses to replace it.

The release appcast URL is `https://github.com/sylwesterdigital/airpunch/releases/latest/download/appcast.xml`. The app, its Sparkle framework and helpers are signed and notarized. The update archive contains that exact stapled app; generate_appcast signs the feed and embeds release notes, then sign_update verifies the feed before assets can be published. The watcher validates asset hashes/metadata, publishes the GitHub release and verifies the public latest-feed bytes. New delta files, when available, are built from the previous exact published ZIP. A private repo cannot use this anonymous public feed; no visibility change is performed.

Local `--development` builds omit Sparkle and its Keychain operations, so they can be built offline without distribution credentials.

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
- Synth: 16 player nodes and ten deterministic precomputed one-shot AVAudioPCMBuffer voices.
- SessionData: versioned package metadata, immutable raw hit and landmark streams, quantization and playback overrides, event cursor, validated safe package reads/writes.
- SessionVideoRecorder: bounded asynchronous H.264 MOV encoding (raw source only), timestamp offset and dropped-frame count.
- SessionStudio / SessionTimeline: detachable recorder and transport, read-only hit lanes, seek, tempo/grid/strength, per-pad voice overrides, raw video preview, portable package or drums-only copy.
- Sparkle: release-only SPUStandardUpdaterController with active-session guard; signed appcast/update assets generated by the release script, not the application.
- NativeSmokeTest: geometry, finger mapping, swept collision, exit/reacquire, waveform sample bounds, Metal pipeline setup, recording metadata round-trip, transport cursor, quantization, and synthetic video encoding. No camera permission or audio playback required.
