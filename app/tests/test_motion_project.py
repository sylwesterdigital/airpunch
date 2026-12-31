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

if __name__=="__main__":unittest.main()
