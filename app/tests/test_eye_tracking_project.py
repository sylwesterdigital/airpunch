"""Offline wiring checks; actual gaze calibration and geometry run in native self-test."""
import plistlib
import re
import unittest
from pathlib import Path
APP=Path(__file__).resolve().parents[1]

class EyeTrackingProjectTests(unittest.TestCase):
    def test_native_study_document(self):
        info=plistlib.loads((APP/"AirPunch/Info.plist").read_bytes())
        self.assertTrue(any("airpunchgaze" in d.get("UTTypeTagSpecification",{}).get("public.filename-extension",[]) for d in info["UTExportedTypeDeclarations"]))
        self.assertTrue(any("com.sylwesterdigital.airpunch.gazestudy" in d.get("LSItemContentTypes",[]) for d in info["CFBundleDocumentTypes"]))
    def test_study_pipeline(self):
        source=APP/"AirPunch/Sources"
        s={p.stem:p.read_text() for p in source.glob("*.swift")}
        for token in ("GazeRegression", "GazeCalibration", "GazeDesktop", "GazeQuality", "headOnly", "GazeHeatGrid", "func classify", "func csv", "func sample(at time", "crossCheckPoints"):
            self.assertIn(token,s["EyeTrackingData"])
        for token in ("SCScreenshotManager.captureImage", "CGRequestScreenCaptureAccess", "excludingApplications:excluded", "config.showsCursor=false", "GazeStudyPackage.save", "GazeStudyPackage.load", "GazeHeatGrid.build", "nextSampleTime+=0.05", "keyboardStart", "targets:[Point]", "NSStatusBar.system.statusItem", "onRecordingVisibility?(true)", "recording=false;removeStatus()"):
            self.assertIn(token,s["EyeTrackingStudio"])
        for token in ("GazeCanvas", "GazeTimeline", "GazeTargetWindow", "onSeek", "showHeat", "gazeStateColor"):
            self.assertIn(token,s["EyeTrackingViews"])
        for token in ("eyeStudy.receive(pose", "eyeStudy.tick(now:now)", "eyeStudy.needsFace", "Eye Tracking Pro", "eyeStudy.active || eyeStudy.busy || eyeStudy.dirty", "eyeStudy.openFromFinder"):
            self.assertIn(token,s["main"])
        self.assertIn("try eyeStudyChecks()",s["NativeSmokeTest"])
        self.assertNotIn("CGEventPost",s["EyeTrackingStudio"])
        self.assertNotIn("CGWarpMouseCursorPosition",s["EyeTrackingStudio"])
    def test_rgba_bitmap_layout_is_explicit(self):
        # AppKit requires isPlanar between hasAlpha and colorSpaceName.
        # Both the renderer and screenshot smoke test use interleaved RGBA.
        for name in ("EyeTrackingViews.swift", "NativeSmokeTest.swift"):
            with self.subTest(source=name):
                s=(APP/"AirPunch/Sources"/name).read_text()
                calls=re.findall(r"NSBitmapImageRep\(bitmapDataPlanes:[^)]*\)",s,re.S)
                self.assertEqual(len(calls),1)
                self.assertRegex(calls[0],r"samplesPerPixel:\s*4,\s*hasAlpha:\s*true,\s*isPlanar:\s*false,\s*colorSpaceName:")
                self.assertRegex(calls[0],r"bitsPerPixel:\s*32")
    def test_static_capture_only(self):
        s=(APP/"AirPunch/Sources/EyeTrackingStudio.swift").read_text()
        self.assertNotIn("startCapture(",s)
        self.assertNotIn("AVAssetWriter",s)
        self.assertIn("Screen & System Audio Recording",s)
        self.assertIn("no webcam video, audio, keystrokes",s)
