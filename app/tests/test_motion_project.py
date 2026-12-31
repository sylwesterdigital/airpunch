"""Offline checks for the new native project wiring and compiled icon payload."""
import plistlib
import re
import struct
import unittest
from pathlib import Path

APP=Path(__file__).resolve().parents[1]

class MotionProjectTests(unittest.TestCase):
    def test_native_app_icon_resource(self):
        info=plistlib.loads((APP/"AirPunch/Info.plist").read_bytes())
        self.assertEqual(info["CFBundleIconFile"],"AirPunch.icns")
        path=APP/"AirPunch/Resources/AirPunch.icns"
        data=path.read_bytes()
        self.assertEqual(data[:4],b"icns")
        self.assertEqual(struct.unpack(">I",data[4:8])[0],len(data))
        sizes=set()
        offset=8
        while offset<len(data):
            tag,length=struct.unpack(">4sI",data[offset:offset+8])
            self.assertGreater(length,8)
            self.assertLessEqual(offset+length,len(data))
            payload=data[offset+8:offset+length]
            if payload.startswith(b"\x89PNG\r\n\x1a\n"):
                sizes.add(struct.unpack(">II",payload[16:24]))
            offset+=length
        self.assertEqual(offset,len(data))
        self.assertTrue({(32,32),(128,128),(256,256),(512,512),(1024,1024)}<=sizes)
        project=(APP/"AirPunch.xcodeproj/project.pbxproj").read_text()
        ref=re.search(r"(\w{24}) = \{isa = PBXFileReference; lastKnownFileType = image.icns; path = Resources/AirPunch.icns;",project).group(1)
        build=re.search(r"(\w{24}) = \{isa = PBXBuildFile; fileRef = "+ref+r";",project).group(1)
        phase=re.search(r"isa = PBXResourcesBuildPhase;.*?files = \(([^)]*)\)",project).group(1)
        self.assertIn(build,phase.split(","))
    def test_motion_project_and_native_checks(self):
        source=APP/"AirPunch/Sources"
        main=(source/"main.swift").read_text()
        video=(source/"VideoSource.swift").read_text()
        test=(source/"NativeSmokeTest.swift").read_text()
        synth=(source/"Synth.swift").read_text()
        self.assertIn("case pads, string, hybrid",(source/"Motion.swift").read_text())
        self.assertIn("motionChecks(format:fmt)",test)
        self.assertIn("AVAudioUnitVarispeed()",synth)
        self.assertIn("options:.loops",synth)
        self.assertIn("synth.tickString()",main)
        self.assertIn("guard self.playMode == .pads",main)
        self.assertIn("poseGate.wait(timeout:.now())",video)
        self.assertIn("VNDetectFaceLandmarksRequest()",(source/"PoseDetector.swift").read_text())
        self.assertIn("VNDetectHumanBodyPoseRequest()",(source/"PoseDetector.swift").read_text())

    def test_extended_modes_wired_to_runtime_and_native_smoke_checks(self):
        source=APP/"AirPunch/Sources"
        motion=(source/"Motion.swift").read_text()
        video=(source/"VideoSource.swift").read_text()
        main=(source/"main.swift").read_text()
        stage=(source/"Stage.swift").read_text()
        synth=(source/"Synth.swift").read_text()
        native=(source/"NativeSmokeTest.swift").read_text()
        for token in ("case pads, string, hybrid, bubble, frame","var reach:Double=0.625","class FrameGesture","class BubblePhysics","func timeOfImpact","FingerContact.swept"):
            self.assertIn(token,motion)
        self.assertIn(".indexTip,.indexDIP,.indexPIP",video)
        self.assertIn(".thumbTip,.thumbIP,.thumbMP",video)
        self.assertIn("contactSlider.action=#selector(contactChanged)",main)
        self.assertIn("bubble.step(dt:dt",main)
        self.assertIn("synth.setFrame(link?.frequencies,pans:link?.pans)",main)
        self.assertIn("frame.frequencies[i]",stage)
        self.assertIn("FingerContact.disk(stick",stage)
        self.assertIn("frameVoices=(0..<4).map",synth)
        self.assertIn("try physicsChecks()",native)
        self.assertIn("Moving index adds directional impulse",native)
        self.assertIn("Overextended frame pops",native)
        self.assertIn("Screenshot-sized gap",native)

    def test_spatial_and_face_modes_wired(self):
        source=APP/"AirPunch/Sources"
        sources={p.stem:p.read_text() for p in source.glob("*.swift")}
        for token in ("class PerspectiveScale", "class FaceArcade", "struct BlinkGate", "var pans:[Double]", "let effectiveReach=reach*factor", "func catchBubble", "static func aim"):
            self.assertIn(token,sources["Motion"])
        for token in ("palmSizes.append", "faceEnabled", "fastFace", "includeBody:includeBody"):
            self.assertIn(token,sources["VideoSource"])
        for token in ("landmarks.leftEye", "landmarks.rightEye", "landmarks.innerLips", "result.faceScale"):
            self.assertIn(token,sources["PoseDetector"])
        for token in ("arcade.catchBubble", "arcade.observe", "perspective.observeHand", "perspective.observeFace", "synth.setFrame(link?.frequencies,pans:link?.pans)", "scale:scale", "popBubble(time:"):
            self.assertIn(token,sources["main"])
        for token in ("spatialMixer.pan", "channels:2", "frameVoices[i].set"):
            self.assertIn(token,sources["Synth"])
        for token in ("eyePreview", "eyeShots", "arcadeScore", "frame.pans[i]"):
            self.assertIn(token,sources["Stage"])
        self.assertIn("try spatialAndFaceChecks()",sources["NativeSmokeTest"])

    def test_face_playground_3d_and_single_bubble_wired(self):
        source=APP/"AirPunch/Sources"
        sources={p.stem:p.read_text() for p in source.glob("*.swift")}
        for token in ("case .gazeLaser", "case .mouthLoop", "case .headBounce", "struct VirtualCamera", "struct GazeRay", "func unproject", "func hit(_ center:Point", "class GazeArcade", "cachedAt", "class MouthBubbleCycle", "closedSinceRelease", "struct HeadOval", "func updateHead", "obstacle.local"):
            self.assertIn(token,sources["Motion"])
        for token in ("observation.yaw", "observation.pitch", "observation.roll", "landmarks.leftPupil", "landmarks.rightPupil", "result.faceContour"):
            self.assertIn(token,sources["PoseDetector"])
        for token in ("gazeArcade.observe", "mouthLoop.observe", "mouthLoop.catchBubble", "mouthLoop.held", "bubble.updateHead", "HeadOval.from", "headHits", "resetFaceGames"):
            self.assertIn(token,sources["main"])
        for token in ("headOval", "heldBubble", "beam.projected3D", "mode.usesLaser"):
            self.assertIn(token,sources["Stage"])
        self.assertIn("wantsHands && gate.wait",sources["VideoSource"])
        self.assertIn("try facePlaygroundChecks()",sources["NativeSmokeTest"])
        self.assertIn("Blink fires cached open-eye 3D gaze and scores",sources["NativeSmokeTest"])
        self.assertIn("Catch returns the same bubble to held state",sources["NativeSmokeTest"])
        self.assertIn("Moving tilted head transfers directional impulse",sources["NativeSmokeTest"])

if __name__=="__main__":unittest.main()
