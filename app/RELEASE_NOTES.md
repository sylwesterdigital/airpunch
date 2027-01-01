# AirPunch 0.2.12 — Refined Gaze universal-build fix

- Addresses the x86_64 Swift compiler type-check timeout reported in the synthetic iris smoke-test closure. Uses explicitly typed Double arithmetic, squared distances and named luminance callbacks. The iris fixture thresholds and all native smoke tests are preserved; no test is skipped.
- Simplifies similar BGRA pixel-reading arithmetic and synthetic verification expressions without changing the runtime luminance formula, calibration or tracking behavior. Adds a source regression check for the explicit types.
- Supersedes failed v0.2.11/build 13 with v0.2.12/build 14. Watcher 1.2.0, signing, notarization and Sparkle configuration remain unchanged. Native compilation and camera accuracy still require the target Mac.

# AirPunch 0.2.11 — Refined Gaze build fix

- Fixes the macOS optimized Swift compiler type-check timeout in the CSV writer reported for v0.2.10. Uses explicitly typed string arrays and sequential appends; all 28 CSV columns, their order, values and blank legacy fields are unchanged.
- Adds a source regression check and native CSV schema/value checks. All refined gaze measurements, calibration, verification, heatmap and study features are unchanged.
- Supersedes failed v0.2.10/build 12 with v0.2.11/build 13. Watcher 1.2.0, signing and Sparkle configuration are unchanged. Native compilation and camera accuracy must still be verified on the Mac.

# AirPunch 0.2.10 — Refined Gaze Engine

- Camera requests 1080p when supported (720p fallback). Study-only, original-frame visible-light iris measurement uses rectified eye-corner coordinates, masked eye contours, a multi-radius dark-disk contrast fit, eye-pixel resolution and binocular agreement. No pre-trained model or infrared precision claim; unreliable/under-resolved eyes do not silently switch to Vision pupil landmarks.
- 17-point per-display guided calibration, fresh-frame fixation stability gate, live readiness line, per-target progress ring and five independent check targets per display. Eye-first regularized candidate models selected using whole-training-target cross-validation; verification targets are never fitted. Report actual mean/p90 error and coverage, with optional white-target/orange-estimate overlay. Experimental recordings after poor verification require explicit confirmation.
- Adaptive fresh-measurement cursor smoothing with raw prediction retained, no interpolation across blinks, display/state changes or missing eye data. Large seating translation/scale changes invalidate the gaze estimate. Head-only estimates remain separately labelled and excluded from default heatmap. New optional JSON/CSV study metadata records confidence, raw and filtered positions and independent verification targets; older packages are readable.
- Added native synthetic eye-image, BGRA crop, calibration, verification, smoothing and compatibility tests. Offline project checks and archive validation do not replace an Xcode build or real webcam accuracy evaluation. Higher camera resolution may increase capture load; motion modes otherwise unchanged. Watcher 1.2.0, signing, Sparkle and package workflow unchanged.

# AirPunch 0.2.9 — Eye Tracking Pro build fix

- Fixes the macOS AppKit compiler errors reported for v0.2.8: both raw RGBA bitmap initializers explicitly declare non-planar (`isPlanar: false`) pixel layout, matching their interleaved four-byte pixel storage. This also addresses the cascading PNG type-inference error.
- Adds a source regression check for raw bitmap initialization. Existing Eye Tracking Pro features, study format, watcher 1.2.0, signing and Sparkle configuration are unchanged.
- Supersedes failed 0.2.8/build 10 with 0.2.9/build 11. Native compilation and smoke tests must run on the Mac.

# AirPunch 0.2.8 — Eye Tracking Pro

- Dedicated native usability study workspace with explicit selected-monitor static screenshot capture (ScreenCaptureKit on macOS 14+; manual screenshot import on macOS 13), local camera face/pupil observations, and a virtual pointer that never moves the operating-system mouse.
- Nine-point per-display calibration covering center, corners and edges; combined global desktop coordinates, separate regularized pupil-assisted and head-only mappings, held-out target error, optional keyboard posture reference. Head/pupil/offscreen/blink/lost states are estimates, not physical retinal tracking.
- Explicit record/stop with AirPunch windows hidden and visible menu-bar Stop Eye Study control. Best-effort 20 Hz timestamped feature and predicted position samples; no camera video, mic, keystroke, cursor events or continuous screen recording. Up to 30 minutes.
- Dwell-weighted heatmap (head-only excluded by default), scrub/play virtual cursor, gaze/pupil/head traces and state timeline; PNG export. Local .airpunchgaze package with static screenshots, study.json and samples.csv; Finder reopening and no overwrite of existing study files.
- Added native deterministic tests and offline project checks; native compilation and actual webcam/screenshot permissions/accuracy remain Mac acceptance checks. Existing live instruments, Session Studio, watcher 1.2.0 and Sparkle deployment unchanged.

# AirPunch 0.2.7 — 3D Gaze & Bubble Playground

- Separate 3D Gaze Laser mode: head yaw, pitch and roll, optional pupil offsets, per-eye camera-space forward vectors and perspective-projected tapered beams. Endpoint reticles indicate aim. Blink/wink fires using the last reliable open-eye pupil estimate; virtual 3D ray/sphere collision pops and scores. Conventional 2D Bubble Blink Laser retained. Webcam gaze and depth are approximate, not calibrated eye tracking.
- Bubble Mouth Loop: single held/flying bubble, open-to-release gesture, departure guard, close/reopen to catch, held state, and re-release of the same bubble. Moving-mouth sweep and tracking-loss guard. No duplicate or automatic respawn.
- Bubble Head Bounce: moving, rotated face oval fitted to the visible face contour and bounding box, swept elliptical collision, directional head impulse and separate head score; no fingertip collisions. Forehead arc approximated rather than hair segmentation.
- Pause hand inference in the two head/mouth-only modes unless the skeleton overlay needs it. Retain original procedural one-shots, Metal video, AppKit overlays, Studio schema, watcher 1.2.0, notarization and Sparkle.
- Added native deterministic checks and offline project tests. Actual Mac build, camera performance, gaze accuracy and audio still require on-device acceptance. Non-Pads modes are live-only.

# AirPunch 0.2.6 — Spatial Motion & Face Arcade

- Independent, smoothly controlled stereo pan for each Air Frame oscillator according to its edge midpoint, and midpoint stereo for Air String. Pan readouts on the frame.
- Adaptive depth estimates relative projection from palm geometry and inter-eye distance; compensates reach, fingertip contact tolerance and pitch. Calibrate at 15 cm for approximate physical reach. Optional fixed projection; no true 3D measurement on a standard webcam.
- Bubble Mouth Catch: opening the mouth enables a landmark collision target; catch, score, burst and respawn.
- Bubble Blink Laser: eye guides follow 2D head orientation. Blink/wink to fire individual rays, pop and score on intersection. Reopening re-arms each eye; held closures do not fire repeatedly.
- Face-only tracking accelerates during face games and does not require enabling the skeleton overlay. Temporary loss disables face interactions. Existing index-finger bubble physics and procedural audio remain.
- Native smoke checks added for stereo geometry, compensated reach, blink edges, laser hits and mouth catches. Real camera, audio and macOS build acceptance still required. Non-Pads modes remain live-only; watcher 1.2.0, Sparkle, signing and Studio data schema unchanged.

# AirPunch 0.2.5 — Motion Playground

- Addresses the missed fingertip contact shown in the user's v0.2.4 screenshot: distal-bone contact extension, visibly padded colliders and adjustable Touch sensitivity; swept index contact and short dropout grace.
- Default string Reach grows from 25% to 62.5% of the short image edge (2.5×). Longer range (up to 200%) and projected 15 cm calibration scaled to 37.5 cm.
- Soap Bubble: native iridescent animated bubble, four viewport wall reflections and moving index-finger collisions using swept contact and relative-velocity impulse. Bounded speed and procedural bounce sounds.
- Air Frame: touch both index tips and both thumb tips, create a four-corner instrument, stretch each side independently to play four oscillator voices. Pop when the largest projected corner span exceeds Reach; calibrate for approximate 50 cm. Recreate by retouching both pairs.
- Adds triangle oscillator and four separate native varispeed voice paths. Mouse demos for both new modes. No depth guarantee; webcam pose detection is approximate.
- Pads/Studio session schema, Metal video, skeleton/face overlay, Dock icon, watcher and Sparkle distribution retained. Non-Pads modes remain live-only. Native smoke checks exercise contact geometry, swept intersections, short dropout, frame latch/pop, wall reflection and directional finger impacts.

# AirPunch 0.2.4 — Motion Lab

- Original high-resolution macOS Dock and Finder icon with a neon two-finger waveform.
- Adds Pads, Air String and Hybrid performance modes, a luminous latched string between distinct index fingertips, and continuous pitch mapping to fingertip separation (55–440 Hz).
- Reconnect by touching again after release or break. Mouse demo supports the tether without a camera; adjustable reach and a timed 15 cm projected-distance calibration are available.
- Three original procedural loop tones: Sine, FM glass and Dark bass. Smooth pitch and gain controls use native AVAudioEngine playback and varispeed. Existing pad voices remain.
- Optional 2D body skeleton, full visible hand joints, face outline, eyes, lips, brows and nose overlay, and experimental open/closed eye and mouth indicators. No tongue recognition or trained stick detection yet; measurements are 2D approximations, not depth sensing.
- Motion Lab is live-only for now; Pads retains Studio session recording/replay, and recording in other modes is blocked to prevent incomplete takes.
- Watcher 1.2.0, Sparkle distribution, session schema and notarization identity unchanged. Native smoke checks cover string latch, geometry, release, re-arm, oscillator waveforms and icon resource. Mac compilation and actual inference/audio remain acceptance checks.

# AirPunch 0.2.3 — macOS path regression hotfix

- Reproduces the exact six offline test failures reported on the Mac with a symlinked temporary directory.
- Normalizes test fixture roots to physical paths, matching the production watcher and Sparkle distribution discovery behavior. macOS /var and /private/var refer to the same location.
- Adds regression checks for an aliased repository root, aliased Sparkle distribution and rejection of a symlinked incoming ZIP. No validation or signing checks bypassed.
- Supersedes failed 0.2.2/build 4 with 0.2.3/build 5. The watcher remains 1.2.0, byte-for-byte unchanged; existing Keychain and deployment configuration remain valid.

# AirPunch 0.2.2 — Signed updates and failure recovery

Watcher 1.2.0:
- Adds `--clean-failed` to quarantine known pre-commit failed archives and preserve transaction/build logs.
- Automatically quarantines a safe failure when a stable, valid higher-version/higher-build source ZIP is queued. Never skips a built, applying, committed, pushed or published transaction.
- Checks local/remote tags and release state before cleanup; no history or published assets are removed.
- Retains the existing Developer ID/notarytool configuration.

Native app/release:
- Adds release-only Sparkle 2.11.1 integration with Check for Updates and automatic-check preference.
- Defers update checks and relaunch while live capture, Mouse demo, editing, recording, playback, file operations or unsaved sessions are active.
- Signs and notarizes the universal app and DMG. Generates the appcast, signed update ZIP, and optional later deltas; verifies public feed publication.
- AirPunch's Keychain EdDSA identity is separate from Error. No private key in source.
- First updater-enabled DMG requires manual installation; future releases update in-app. Public GitHub release downloads are required.
- Carries forward the v0.2.1 compiler fixes and Studio features unchanged.

# AirPunch 0.2.1 — Studio compile hotfix

- Addresses the actual Xcode 16/macOS 15.2 SDK build failure reported for v0.2.0: explicitly typed playback event construction and deterministic sorting; no chained tuple inference.
- Uses native NSBezierPath fills for Studio timeline rectangles rather than the unavailable NSRectFill function.
- Extends the native test to check predictable ordering for hits snapped to the same beat.
- No session schema or feature changes. Version 0.2.1/build 3 supersedes the unpublished failed 0.2.0 package. The already-published 0.1.0 release is untouched.

Below are the Studio features introduced in the unpublished 0.2.0 source, included in this hotfix.

# AirPunch 0.2.0 — Session Studio

The POC evolves into a recordable motion instrument.

- Detached Studio window with record, play, pause, stop, zoom and seek.
- Monotonic session timestamps, independent pad hit events (raw voice, velocity, finger) and sampled hand landmarks.
- Optional raw-source H.264 MOV capture, bounded writer queue and dropped-frame count.
- Portable .airpunch package with validated JSON and optional camera.mov. Save a separate drums-only package without the video or landmarks. Existing packages are never overwritten.
- Per-pad timeline lanes and original/quantized event markers; select hits to inspect raw data.
- independent playback sound overrides, metronome, BPM, 1/4–1/32 quantization grid and strength, preserving recorded timing/voices.
- Reese bass, FM bass, acid stab and metallic procedural one-shots.
- Existing release watcher, Developer ID identity and notarization credentials unchanged.
- New native session, event cursor and synthetic video encoding checks; offline project/UTI and archive validation.

Known limitations: source preview is raw, silent and unmirrored (not an overlay capture). Session playback synthesizes events live with best-effort video sync; it is not sample accurate. Recordings capped at 30 minutes/120,000 hits. No imported backing-audio track, MIDI, detached reactive shaders or muxed audiovisual export yet. Native Xcode compile, tests, capture and signing run on the release Mac.

Previous v0.1.0: camera and movie input, Metal video, Vision fingertip tracking, circular mapper, mouse demo, six procedural percussion voices, native smoke test and notarized GitHub release workflow.
