#!/usr/bin/env python3
"""Génère MG_EHS_Tracker.xcodeproj/project.pbxproj (sans ouvrir Xcode).
Usage : python3 scripts/gen_pbxproj.py   (à relancer après l'ajout d'un fichier .swift)"""
import hashlib, os, glob

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = "MG_EHS_Tracker"
NAME = "MG_EHS_Tracker"
BUNDLE_ID = "com.lahbib.mgehstracker"
VERSION = "1.9.1"
BUILD = "12"

def uid(s):
    return hashlib.sha1(s.encode()).hexdigest()[:24].upper()

swift = sorted(os.path.basename(p) for p in glob.glob(os.path.join(ROOT, SRC, "*.swift")))
refs = {f: uid("ref" + f) for f in swift}
builds = {f: uid("build" + f) for f in swift}
assets_ref, assets_build = uid("refassets"), uid("buildassets")
plist_ref = uid("refplist")
app_ref = uid("refapp")
grp_main, grp_src, grp_prod = uid("grpmain"), uid("grpsrc"), uid("grpprod")
tgt, proj = uid("target"), uid("project")
ph_src, ph_fw, ph_res = uid("phsrc"), uid("phfw"), uid("phres")
cl_proj, cl_tgt = uid("clproj"), uid("cltgt")
cfg = {k: uid(k) for k in ("pd", "pr", "td", "tr")}

o = []
w = o.append
w("// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 56;\n\tobjects = {\n")
w("/* Begin PBXBuildFile section */")
for f in swift:
    w(f"\t\t{builds[f]} /* {f} in Sources */ = {{isa = PBXBuildFile; fileRef = {refs[f]} /* {f} */; }};")
w(f"\t\t{assets_build} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {assets_ref} /* Assets.xcassets */; }};")
w("/* End PBXBuildFile section */\n")
w("/* Begin PBXFileReference section */")
for f in swift:
    w(f"\t\t{refs[f]} /* {f} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {f}; sourceTree = \"<group>\"; }};")
w(f"\t\t{assets_ref} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = \"<group>\"; }};")
w(f"\t\t{plist_ref} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; }};")
w(f"\t\t{app_ref} /* {NAME}.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {NAME}.app; sourceTree = BUILT_PRODUCTS_DIR; }};")
w("/* End PBXFileReference section */\n")
w(f"/* Begin PBXFrameworksBuildPhase section */\n\t\t{ph_fw} /* Frameworks */ = {{\n\t\t\tisa = PBXFrameworksBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n/* End PBXFrameworksBuildPhase section */\n")
w("/* Begin PBXGroup section */")
w(f"\t\t{grp_main} = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n\t\t\t\t{grp_src} /* {SRC} */,\n\t\t\t\t{grp_prod} /* Products */,\n\t\t\t);\n\t\t\tsourceTree = \"<group>\";\n\t\t}};")
kids = "".join(f"\t\t\t\t{refs[f]} /* {f} */,\n" for f in swift) + f"\t\t\t\t{assets_ref} /* Assets.xcassets */,\n\t\t\t\t{plist_ref} /* Info.plist */,\n"
w(f"\t\t{grp_src} /* {SRC} */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n{kids}\t\t\t);\n\t\t\tpath = {SRC};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};")
w(f"\t\t{grp_prod} /* Products */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n\t\t\t\t{app_ref} /* {NAME}.app */,\n\t\t\t);\n\t\t\tname = Products;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};")
w("/* End PBXGroup section */\n")
w(f"/* Begin PBXNativeTarget section */\n\t\t{tgt} /* {NAME} */ = {{\n\t\t\tisa = PBXNativeTarget;\n\t\t\tbuildConfigurationList = {cl_tgt} /* Build configuration list for PBXNativeTarget \"{NAME}\" */;\n\t\t\tbuildPhases = (\n\t\t\t\t{ph_src} /* Sources */,\n\t\t\t\t{ph_fw} /* Frameworks */,\n\t\t\t\t{ph_res} /* Resources */,\n\t\t\t);\n\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n\t\t\t);\n\t\t\tname = {NAME};\n\t\t\tproductName = {NAME};\n\t\t\tproductReference = {app_ref} /* {NAME}.app */;\n\t\t\tproductType = \"com.apple.product-type.application\";\n\t\t}};\n/* End PBXNativeTarget section */\n")
w(f"/* Begin PBXProject section */\n\t\t{proj} /* Project object */ = {{\n\t\t\tisa = PBXProject;\n\t\t\tattributes = {{\n\t\t\t\tBuildIndependentTargetsInParallel = 1;\n\t\t\t\tLastSwiftUpdateCheck = 1600;\n\t\t\t\tLastUpgradeCheck = 1600;\n\t\t\t}};\n\t\t\tbuildConfigurationList = {cl_proj} /* Build configuration list for PBXProject \"{NAME}\" */;\n\t\t\tcompatibilityVersion = \"Xcode 14.0\";\n\t\t\tdevelopmentRegion = fr;\n\t\t\thasScannedForEncodings = 0;\n\t\t\tknownRegions = (\n\t\t\t\tfr,\n\t\t\t\tBase,\n\t\t\t);\n\t\t\tmainGroup = {grp_main};\n\t\t\tproductRefGroup = {grp_prod} /* Products */;\n\t\t\tprojectDirPath = \"\";\n\t\t\tprojectRoot = \"\";\n\t\t\ttargets = (\n\t\t\t\t{tgt} /* {NAME} */,\n\t\t\t);\n\t\t}};\n/* End PBXProject section */\n")
w(f"/* Begin PBXResourcesBuildPhase section */\n\t\t{ph_res} /* Resources */ = {{\n\t\t\tisa = PBXResourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t\t{assets_build} /* Assets.xcassets in Resources */,\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n/* End PBXResourcesBuildPhase section */\n")
files = "".join(f"\t\t\t\t{builds[f]} /* {f} in Sources */,\n" for f in swift)
w(f"/* Begin PBXSourcesBuildPhase section */\n\t\t{ph_src} /* Sources */ = {{\n\t\t\tisa = PBXSourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n{files}\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n/* End PBXSourcesBuildPhase section */\n")

common = '''\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCOPY_PHASE_STRIP = NO;
\t\t\t\tGCC_NO_COMMON_BLOCKS = YES;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_VERSION = 5.0;
'''
tgt_set = f'''\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = {BUILD};
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = {SRC}/Info.plist;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = {VERSION};
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;
\t\t\t\tTARGETED_DEVICE_FAMILY = 1;
'''
def conf(i, name, body):
    return f"\t\t{i} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n{body}\t\t\t}};\n\t\t\tname = {name};\n\t\t}};"
w("/* Begin XCBuildConfiguration section */")
w(conf(cfg["pd"], "Debug", common + '\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;\n\t\t\t\tONLY_ACTIVE_ARCH = YES;\n\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";\n'))
w(conf(cfg["pr"], "Release", common + '\t\t\t\tDEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";\n\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;\n\t\t\t\tVALIDATE_PRODUCT = YES;\n'))
w(conf(cfg["td"], "Debug", tgt_set))
w(conf(cfg["tr"], "Release", tgt_set))
w("/* End XCBuildConfiguration section */\n")
w("/* Begin XCConfigurationList section */")
w(f"\t\t{cl_proj} /* Build configuration list for PBXProject \"{NAME}\" */ = {{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t{cfg['pd']} /* Debug */,\n\t\t\t\t{cfg['pr']} /* Release */,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n\t\t}};")
w(f"\t\t{cl_tgt} /* Build configuration list for PBXNativeTarget \"{NAME}\" */ = {{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t{cfg['td']} /* Debug */,\n\t\t\t\t{cfg['tr']} /* Release */,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n\t\t}};")
w("/* End XCConfigurationList section */\n\t};\n\trootObject = " + proj + " /* Project object */;\n}")

d = os.path.join(ROOT, NAME + ".xcodeproj")
os.makedirs(d, exist_ok=True)
open(os.path.join(d, "project.pbxproj"), "w").write("\n".join(o) + "\n")
print("OK", len(swift), "fichiers Swift")
