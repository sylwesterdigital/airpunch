"""Offline release wiring and session document metadata (no macOS SDK required)."""
import plistlib
import re
import unittest
from pathlib import Path
from xml.etree import ElementTree

APP=Path(__file__).resolve().parents[1]

class StudioProjectTests(unittest.TestCase):
    def test_all_swift_sources_registered(self):
        project=(APP/"AirPunch.xcodeproj/project.pbxproj").read_text()
        refs=dict(re.findall(r'\s([AB][A-F0-9]{23}) = \{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = ([^;]+);',project))
        sources={p.name for p in (APP/"AirPunch/Sources").glob("*.swift")}
        self.assertEqual(sources,set(refs.values()))
        phase=re.search(r'isa = PBXSourcesBuildPhase;.*?files = \(([^)]+)\)',project).group(1).split(",")
        build=dict(re.findall(r'\s([AB][A-F0-9]{23}) = \{isa = PBXBuildFile; fileRef = ([AB][A-F0-9]{23});',project))
        self.assertEqual(set(refs),{build[i] for i in phase})
    def test_session_document_type(self):
        info=plistlib.loads((APP/"AirPunch/Info.plist").read_bytes())
        uti=info["UTExportedTypeDeclarations"][0]
        self.assertEqual(uti["UTTypeIdentifier"],"com.sylwesterdigital.airpunch.session")
        self.assertIn("com.apple.package",uti["UTTypeConformsTo"])
        self.assertEqual(uti["UTTypeTagSpecification"]["public.filename-extension"],["airpunch"])
        self.assertIn(uti["UTTypeIdentifier"],info["CFBundleDocumentTypes"][0]["LSItemContentTypes"])
    def test_native_scheme_and_version(self):
        project=APP/"AirPunch.xcodeproj"
        scheme=ElementTree.parse(project/"xcshareddata/xcschemes/AirPunch.xcscheme")
        self.assertTrue(all(x.attrib["BuildableName"]=="AirPunch.app" for x in scheme.iter("BuildableReference")))
        text=(APP/"Version.xcconfig").read_text()
        self.assertRegex(text,r"MARKETING_VERSION = [0-9]+\.[0-9]+\.[0-9]+")
        self.assertIn("PRODUCT_BUNDLE_IDENTIFIER = com.sylwesterdigital.airpunch",text)
