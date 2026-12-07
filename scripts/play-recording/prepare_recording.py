#!/usr/bin/env python3
"""収録用の UI テストターゲットを、取り出したソースの「コピー」にだけ足す。

使い方: python3 prepare_recording.py <取り出したソースのフォルダ>

- アプリ本体（ios/Hitofude）のファイルには一切さわらない
- project.pbxproj に PlayRecordingUITests ターゲットを足し、
  それだけを動かす PlayRecording スキームを作る
- ID は既存の A000…/B000…/C000… と重ならない E700… を使う
"""
import pathlib
import shutil
import sys
import xml.etree.ElementTree as ET

TOOLS = pathlib.Path(__file__).resolve().parent
ROOT = pathlib.Path(sys.argv[1]).resolve()
project = ROOT / "ios/Hitofude.xcodeproj/project.pbxproj"
original = project.read_text()
if "PlayRecordingUITests" in original:
    raise SystemExit("すでに収録用ターゲットがあります。新しく取り出したソースで実行してください")
if "E7000000000000000000000" in original:
    raise SystemExit("ID E700… がすでに使われています。スクリプトの ID を変えてください")

# アプリのターゲット ID（A000…0002）と、ターゲット依存の書き方は既存の単体テストと同じ。
objects = '''
 E70000000000000000000001 = {isa = PBXNativeTarget; buildConfigurationList = E70000000000000000000002; buildPhases = (E70000000000000000000005, E70000000000000000000006, E70000000000000000000007); buildRules = (); dependencies = (E70000000000000000000012); name = PlayRecordingUITests; productName = PlayRecordingUITests; productReference = E70000000000000000000008; productType = "com.apple.product-type.bundle.ui-testing";};
 E70000000000000000000002 = {isa = XCConfigurationList; buildConfigurations = (E70000000000000000000003, E70000000000000000000004); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;};
 E70000000000000000000003 = {isa = XCBuildConfiguration; name = Debug; buildSettings = {CODE_SIGNING_ALLOWED = NO; CODE_SIGNING_REQUIRED = NO; GENERATE_INFOPLIST_FILE = YES; PRODUCT_BUNDLE_IDENTIFIER = com.example.hitofude.playrecording; PRODUCT_NAME = "$(TARGET_NAME)"; TEST_TARGET_NAME = Hitofude; TARGETED_DEVICE_FAMILY = "1,2"; SWIFT_VERSION = 5.0; IPHONEOS_DEPLOYMENT_TARGET = 17.0; LD_RUNPATH_SEARCH_PATHS = "$(inherited) @executable_path/Frameworks @loader_path/Frameworks";};};
 E70000000000000000000004 = {isa = XCBuildConfiguration; name = Release; buildSettings = {CODE_SIGNING_ALLOWED = NO; CODE_SIGNING_REQUIRED = NO; GENERATE_INFOPLIST_FILE = YES; PRODUCT_BUNDLE_IDENTIFIER = com.example.hitofude.playrecording; PRODUCT_NAME = "$(TARGET_NAME)"; TEST_TARGET_NAME = Hitofude; TARGETED_DEVICE_FAMILY = "1,2"; SWIFT_VERSION = 5.0; IPHONEOS_DEPLOYMENT_TARGET = 17.0; LD_RUNPATH_SEARCH_PATHS = "$(inherited) @executable_path/Frameworks @loader_path/Frameworks";};};
 E70000000000000000000005 = {isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (E70000000000000000000011); runOnlyForDeploymentPostprocessing = 0;};
 E70000000000000000000006 = {isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;};
 E70000000000000000000007 = {isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;};
 E70000000000000000000008 = {isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = PlayRecordingUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR;};
 E70000000000000000000009 = {isa = PBXGroup; children = (E70000000000000000000010); path = PlayRecordingUITests; sourceTree = "<group>";};
 E70000000000000000000010 = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = PlayRecordingUITests.swift; sourceTree = "<group>";};
 E70000000000000000000011 = {isa = PBXBuildFile; fileRef = E70000000000000000000010;};
 E70000000000000000000012 = {isa = PBXTargetDependency; target = A00000000000000000000002; targetProxy = E70000000000000000000013;};
 E70000000000000000000013 = {isa = PBXContainerItemProxy; containerPortal = A00000000000000000000001; proxyType = 1; remoteGlobalIDString = A00000000000000000000002; remoteInfo = Hitofude;};
'''
edits = [
    ("objects = {", "objects = {" + objects),
    ("targets = (A00000000000000000000002, A00000000000000000000003)",
     "targets = (A00000000000000000000002, A00000000000000000000003, E70000000000000000000001)"),
    ("children = (A00000000000000000000005, A00000000000000000000006, A00000000000000000000007)",
     "children = (A00000000000000000000005, A00000000000000000000006, A00000000000000000000007, E70000000000000000000009)"),
    ("children = (A00000000000000000000030, A00000000000000000000031)",
     "children = (A00000000000000000000030, A00000000000000000000031, E70000000000000000000008)"),
    ("TargetAttributes = {",
     "TargetAttributes = {E70000000000000000000001 = {CreatedOnToolsVersion = 16.0; TestTargetID = A00000000000000000000002;}; "),
]
updated = original
for old, new in edits:
    if updated.count(old) != 1:
        raise SystemExit("project.pbxproj の形が想定と違います: " + old)
    updated = updated.replace(old, new, 1)
project.write_text(updated)

test_dir = ROOT / "ios/PlayRecordingUITests"
test_dir.mkdir()
shutil.copy2(TOOLS / "PlayRecordingUITests.swift", test_dir / "PlayRecordingUITests.swift")

# 既存の共有スキームを写し、テストは収録用ターゲットだけにする。
schemes = ROOT / "ios/Hitofude.xcodeproj/xcshareddata/xcschemes"
scheme = ET.parse(schemes / "Hitofude.xcscheme")
test_action = scheme.find("TestAction")
test_action.set("buildConfiguration", "Release")
test_action.set("shouldUseLaunchSchemeArgsEnv", "NO")
testables = test_action.find("Testables")
testables.clear()
ref = ET.SubElement(testables, "TestableReference", {"skipped": "NO", "parallelizable": "NO"})
ET.SubElement(ref, "BuildableReference", {
    "BuildableIdentifier": "primary", "BlueprintIdentifier": "E70000000000000000000001",
    "BuildableName": "PlayRecordingUITests.xctest", "BlueprintName": "PlayRecordingUITests",
    "ReferencedContainer": "container:Hitofude.xcodeproj",
})
scheme.write(schemes / "PlayRecording.xcscheme", encoding="utf-8", xml_declaration=True)
print("収録用の UI テストターゲットと PlayRecording スキームを足しました（アプリ本体は変更なし）")
