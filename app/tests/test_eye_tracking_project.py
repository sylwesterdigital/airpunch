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
    def test_refined_image_pipeline_is_study_only(self):
        src=APP/"AirPunch/Sources"
        s={p.stem:p.read_text() for p in src.glob("*.swift")}
        for token in ("span>=22", "range>=0.095", "CVPixelBufferLockBaseAddress(buffer,.readOnly)", "CVPixelBufferGetBytesPerRow", "bestSeparation>=0.48"):
            self.assertIn(token,s["GazeEyeImage"])
        self.assertIn("includeGaze:wantsGaze",s["VideoSource"])
        self.assertIn("if includeGaze",s["PoseDetector"])
        self.assertIn("source.preciseGaze=eyeStudy.active && eyeStudy.needsFace",s["main"])
        self.assertIn(".hd1920x1080",s["VideoSource"])
        self.assertIn("pose.gazeImageEnabled",s["EyeTrackingStudio"])
        self.assertIn("try eyeImageChecks()",s["NativeSmokeTest"])
    def test_calibration_and_verification_targets_are_disjoint(self):
        s=(APP/"AirPunch/Sources/EyeTrackingStudio.swift").read_text()
        def points(name):
            text=s.split("private let "+name+":[Point]=[",1)[1].split("]",1)[0]
            return [(float(x),float(y)) for x,y in re.findall(r"Point\(x:([0-9.]+),y:([0-9.]+)\)",text)]
        training,validation=points("targets"),points("verificationTargets")
        self.assertEqual(len(set(training)),17)
        self.assertEqual(len(set(validation)),5)
        self.assertTrue(set(training).isdisjoint(validation))
        self.assertIn("run.index==trainingCount,run.model==nil",s)
        self.assertIn("model.predictFull(full)",s)
        self.assertIn("run.points.append(point)",s)
        self.assertIn("latestTime>run.start+0.65",s)
        self.assertIn("good>=9",s)
        self.assertIn("requireImage:true",s)
        self.assertIn("Record experimental",s)
    def test_validated_model_filter_and_legacy_metadata(self):
        src=APP/"AirPunch/Sources"
        data=(src/"EyeTrackingData.swift").read_text()
        studio=(src/"EyeTrackingStudio.swift").read_text()
        for token in ("GazeFeatureMode", "worstDisplayCoverage", "seatingCompatible", "imageCalibrated:Bool?", "validation:GazeValidation?", "var rawDesktop:Point?", "eye_image_confidence", "GazeMotionFilter", "stamp != measurementTime"):
            self.assertIn(token,data)
        self.assertIn("gazeFilter.apply",studio)
        self.assertIn("try refinedGazeChecks()", (src/"NativeSmokeTest.swift").read_text())
    def test_csv_row_assembly_avoids_overload_chain(self):
        data=(APP/"AirPunch/Sources/EyeTrackingData.swift").read_text()
        csv=data.split("func csv()->String {",1)[1].split("struct GazeHeatGrid",1)[0]
        for field in ("coordinates","head","eye","detail"):
            self.assertIn("let "+field+":[String]",csv)
            self.assertIn("fields.append(contentsOf:"+field+")",csv)
        self.assertIn("var fields:[String]",csv)
        self.assertIn('let row:String=fields.joined(separator:",")',csv)
        self.assertNotIn("+coordinates+head+eye+detail",csv)
        header=re.search(r'var lines=\["([^"]+)"\]',csv).group(1)
        self.assertEqual(len(header.split(",")),28)
        self.assertEqual(header.split(",")[-6:],["raw_desktop_x","raw_desktop_y","eye_image_confidence","left_eye_pixels","right_eye_pixels","image_refined"])
    def test_iris_fixture_uses_explicit_numeric_types(self):
        src=APP/"AirPunch/Sources"
        native=(src/"NativeSmokeTest.swift").read_text()
        image=(src/"GazeEyeImage.swift").read_text()
        fixture=native.split("private func eyeImageChecks()",1)[1].split("private func refinedGazeChecks()",1)[0]
        self.assertIn("let sample:(Int,Int)->Double?",fixture)
        self.assertIn("let radiusSquared:Double=irisFixtureRadiusSquared",fixture)
        self.assertIn("GazeEyeImage.locate(contour:contour,luminance:sample)",fixture)
        self.assertNotIn("hypot(Double(",fixture)
        self.assertIn("let sample:(Int,Int)->Double?",image)
        self.assertIn("let sum:Double=b+g+r",image)
        self.assertIn("try eyeImageChecks()",native)
    def test_static_capture_only(self):
        s=(APP/"AirPunch/Sources/EyeTrackingStudio.swift").read_text()
        self.assertNotIn("startCapture(",s)
        self.assertNotIn("AVAssetWriter",s)
        self.assertIn("Screen & System Audio Recording",s)
        self.assertIn("no webcam video, audio, keystrokes",s)
