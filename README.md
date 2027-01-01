# AirPunch

Native macOS motion instrument by Sylwester Digital. **v0.2.12 — Refined Gaze build fix**.

AirPunch turns a webcam or local video into a playable surface. A finger is a virtual stick; crossing a circular pad triggers an original synthesized one-shot. It uses Metal for native video presentation, Apple Vision for on-device hand landmarks, AppKit for native UI, AVFoundation for source and session video, and AVAudioEngine for polyphonic sound.

## Live instrument

1. Choose a built-in, USB, or other macOS-exposed camera from **Input**, or open an upright local movie.
2. Turn on **Edit pads** to drag and resize circles. Assign an individual finger and sound to each of up to twelve pads.
3. Disable Edit pads and strike a circle with an assigned fingertip. The mapped finger applies to either hand.
4. Turn on **Mouse demo** to test with a pointer rather than a camera. Use **Audition** to test a voice. Output adjusts the synthesizer level.

Ten original procedural voices: kick, click, bell, zap, wood, snare, Reese bass, FM bass, acid stab and metallic hit.

## 3D Gaze & Bubble Playground (v0.2.7)

- **Pads**: existing drum/pad instrument. **Air String**: touch two index fingertips to produce a luminous oscillator string. **Hybrid**: play pads and string together.
- **Soap Bubble**: a translucent iridescent bubble travels across the video viewport and reflects from its four boundaries. Both index fingers are moving circular colliders; impacts transfer directional velocity using relative-velocity reflection and swept contact. Wall/finger bounces have quiet procedural bell/wood tones. Mouse demo simulates a fingertip. Select a source or Mouse demo to start the bubble moving.
- **Air Frame**: touch the two index fingertips together and the two thumb tips together simultaneously. Four corners form a freely deformable quadrilateral. Pull them apart, tilt and reshape it. The top, right, bottom and left edges independently control sine, FM glass, dark bass and triangle oscillators. Each voice has its own smooth stereo pan driven by the visible midpoint of that side (screen center = 0, left = -1, right = +1). Edge labels show pan direction and magnitude. Air String pans by its midpoint as well. The mirror setting is respected, and stereo headphones/speakers make the effect audible. Past the maximum projected span it pops, releases all four voices, and can be recreated by retouching both pairs. Mouse demo anchors one edge and moves the opposite edge with the pointer.

- **Bubble Mouth Catch**: open your mouth and move into the bouncing bubble (or guide it using an index finger). An open-mouth landmark ellipse collides with the bubble, increments the score, plays a procedural sound and respawns the bubble elsewhere. Closed or untracked mouths cannot catch.
- **Bubble Blink Laser**: two visible aim guides project from eye landmarks in the direction from the nose toward the eye midpoint. Tilt and move your head to align the guides with the bubble, then blink or wink. Each open-to-closed eye gesture fires once; a ray intersection pops and respawns the bubble. This is 2D head-directed aiming, not gaze tracking. The face games require live camera or video tracking rather than Mouse demo; face detection works with the skeleton overlay disabled.

- **3D Gaze Laser**: a separate alternative to Bubble Blink Laser. Uses Vision head yaw, pitch and roll (landmark fallback if missing), plus each visible pupil's offset in the eye. A virtual pinhole camera back-projects each eye, rotates its forward direction, and projects a 3D beam toward a foreground target plane. Aim the endpoint reticle at the bubble; blink/wink to fire. Scoring uses a virtual 3D ray/sphere intersection, not just overlapping 2D line segments. The last reliable open-eye pupil sample is retained across a blink. When pupil landmarks are missing, head aim remains available. Head and eye origins, rays and mirroring are coordinated; the brighter firing pulse widens toward the foreground. The webcam supplies approximate facial pose and 2D pupil landmarks, **not calibrated 3D gaze, eye depth, or measured world-space bubble distance**. The target plane is a virtual scene in front of the estimated head depth.
- **Bubble Mouth Loop**: exactly one bubble, initially held at the mouth. Close your mouth, then open to release it from your mouth with a gentle head-steered launch. It rebounds off the video edges. Close/reopen and move your mouth into the flying bubble to catch and hold that same bubble; close/open again to release. Catching is disabled during the initial departure and while the face is lost. No automatic respawn or duplicate bubbles.
- **Bubble Head Bounce**: only the head is the active collider. Vision face bounding box, cheek/chin contour and roll fit a visible rotated head ellipse (the forehead arc is estimated). Moving the head sweeps this oval through the virtual ball; contact reflects relative velocity and transfers directional impulse. Head hits have a separate count and procedural kick sound; the video walls still reflect the bubble. Tracking loss clears the collider. Mouth Loop and Head Bounce pause hand inference unless Skeleton + face is enabled.

### Contact and reach

Vision's tip landmark is an estimate of a joint, not the true skin surface. Sticks now use the distal joint (DIP, or IP for thumbs) with a proximal-joint fallback if the former is unavailable. Motion contact zones extend a small bounded distance along the last detected bone and add a visible collision radius. **Touch** adjusts contact tolerance (default 8% of the short video edge; lower it if there are false contacts, raise it if touches are missed). The string uses swept relative contact for between-frame crossing and briefly retains a link through up to 180 ms of missing landmarks. Body/pad tracking remains independent.

String default Reach is 62.5% of the short image edge (2.5 times the old 25% setting); the slider can extend to 200%. Air Frame's separate default is 84%. **Calibrate 15 cm**: hold the index fingertips about 15 cm apart at the intended playing depth for the three-second countdown. The app scales that projection to an approximate 37.5 cm string break distance or 50 cm maximum Air Frame span (largest pairwise corner distance, including diagonals). **Adaptive depth** (enabled by default) estimates relative camera projection from palm length/width and inter-eye spacing at the calibrated playing position. It adjusts reach, contact tolerance and oscillator pitch when apparent size changes. The hands are preferred when their scale differs from the face; the face provides a fallback when hand-scale measurements are missing, and the last scale is held through temporary loss. The status shows the estimated scale and source. Disable Adaptive depth for fixed screen-space behavior. Calibrate again when the camera, framing, performer or hand orientation changes substantially. A single normal webcam cannot measure actual 3D distance: out-of-plane motion, foreshortening and occlusion can still cause errors. The separate modes retain their own Reach values while the app is open.

Enable **Skeleton + face** to overlay visible 2D body joints, full hand joint chains, eye outlines, lips, eyebrows and nose. Facial open/closed estimates remain experimental. Body/face results run on a separately throttled Vision queue, with more frequent face-only requests during the facial games. Fast blinks can still be missed on some cameras; good lighting and a front-facing head help.

Non-Pads modes are live-only for now: Studio still records/replays pad events and raw video. The oscillator/physics controls use AVAudioEngine; all audio is original procedural sound. The video remains Metal-rendered with native AppKit overlays. The new physical and gesture modes are 2D, not actual contact/depth sensors.

## Eye Tracking Pro (v0.2.12)

Choose a live camera in AirPunch and open **AirPunch → Eye Tracking Pro…**. The native gaze engine uses Vision eye contours and head pose, and measures dark iris regions directly in the original camera pixels. It requests 1080p where supported, with a 720p fallback. No pretrained gaze network or external model is bundled. It is an experimental, calibrated **virtual** pointer for usability studies, not measured retinal/medical eye tracking or a system mouse controller.

1. Choose the primary display, another display, or All displays. Arrange the target UI and click **Capture UI**. On macOS 14+, ScreenCaptureKit takes static screenshots without AirPunch's own windows or the mouse cursor, with explicit Screen Recording permission. On macOS 13, use **Import screenshot…** with an aligned full-display screenshot for each selected monitor. The study does not record continuous desktop video. Keep the UI layout and monitor arrangement fixed for a take.
2. Check the live eye readiness line. Sit at your normal working distance with both eyes well lit. Click **Calibrate + verify → Start**. Follow the white dot without clicking; the progress ring fills only as stable, distinct binocular frames arrive. The 17 training locations are followed by five separate verification locations on each display. The eye-first regularized fit chooses among small pupil, pose, and curved mappings by leaving whole training targets out; independent verification is never fitted. The result shows mean and 90th-percentile error in logical screen points and valid-target coverage. **Accuracy points** shows white targets and orange measured positions. The experimental tolerance is at least 4/5 valid checks per display, mean error no more than 5.5% of each display diagonal, and 90th-percentile error no more than 10% of the display diagonal. Passing is not research-grade certification. Recalibrate if camera, seating, lighting or display geometry changes.
3. Optionally click **Keyboard reference**, then look at the keyboard naturally for four seconds. The reference is an approximate head-posture classifier; it does not locate the real keyboard or monitor head movements when the face is out of view.
4. Check Live preview and the accuracy points. Cursor coordinates are smoothed only on fresh confident measurements; head-only fallback and off-screen states remain separate. Click **Record study**, consent to capturing the study, and interact with the target interface. A failed independent verification requires explicitly choosing Record experimental. AirPunch windows hide and a visible **Stop Eye Study** menu-bar button is displayed. Record timestamps, estimated screen coordinates, pupil offsets, head position/orientation/scale, quality, and screen/off-screen/keyboard/blink/lost states at a best-effort 20 Hz (up to 30 minutes). The actual macOS cursor is unchanged; no webcam video, audio, keypresses or mouse events are recorded.
5. Stop; scrub or play the study over the screenshots. View projected gaze X/Y, pupil X/Y, head yaw/pitch and state strips. The heatmap weights dwell on-screen, excluding head-only estimates unless explicitly included. Export a PNG of the heatmap workspace.
6. **Save study…** creates a local .airpunchgaze package with original static PNG screenshots, study.json and samples.csv, including verification target/prediction pairs, raw and filtered gaze positions and eye-image confidence fields. Earlier study packages remain readable. Open or double-click the package to replay without a camera. Packages are never overwritten. Screenshots and observations can be sensitive; only collect the UI/participants you have permission to study.

Standard webcams provide approximate visible-light gaze estimates, not true 3D or infrared eye tracking. Blinks, eye occlusion, glasses, lighting, insufficient eye-pixel resolution, lens placement and head/eye motion affect accuracy. Image-based binocular estimates are deliberately unavailable when either eye is unreliable; the head-only estimate is excluded by default. Large changes in seating position are flagged rather than extrapolated. Keyboard, off-screen positions and head-only predictions are inferred rather than verified. No face tracking is run for a saved study unless explicitly starting a new live setup.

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
- v0.2.5: adaptive fingertip hit zones, extended string, Soap Bubble and Air Frame.
- v0.2.6: per-edge stereo, adaptive depth, mouth catch and blink laser bubble modes.
- v0.2.7: virtual 3D gaze laser, single-bubble mouth release/catch, and rotating face-oval bubble physics.
- v0.2.8: Eye Tracking Pro, per-display calibration, virtual cursor, offscreen states, dwell heatmap and saved gaze-study packages.
- v0.2.9: fixes AppKit RGBA bitmap initialization in Eye Tracking Pro heatmap rendering and the native screenshot test.
- v0.2.10: original-pixel eye measurements, readiness-guided 17+5 point calibration/verification, confidence-aware gaze and raw/filtered study exports.
- v0.2.11: fixes the Swift type-checker timeout in gaze CSV serialization, retaining the refined gaze engine and all CSV columns.
- v0.2.12: removes an x86_64 Swift type-check timeout in the synthetic iris smoke test; explicit pixel arithmetic preserves the same fixture and runtime luminance calculation.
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
