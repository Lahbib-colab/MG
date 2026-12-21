#!/usr/bin/env python3
"""Génère MG_EHS_Tracker.xcodeproj/project.pbxproj (sans ouvrir Xcode).
Cibles : l'app MG_EHS_Tracker et l'extension WidgetKit MG_EHS_Widgets (activité en direct de recharge).
Usage : python3 scripts/gen_pbxproj.py   (à relancer après l'ajout d'un fichier .swift)"""
import hashlib, os, glob

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = "MG_EHS_Tracker"
NAME = "MG_EHS_Tracker"
WSRC = "MG_EHS_Widgets"
WNAME = "MG_EHS_Widgets"
BUNDLE_ID = "com.lahbib.mgehstracker"
W_BUNDLE_ID = BUNDLE_ID + ".widgets"
VERSION = "1.63.0"
BUILD = "101"
SHARED = ["ChargeActivity.swift", "WidgetSnapshot.swift"]   # compilé aussi dans l'extension


def uid(s):
    return hashlib.sha1(s.encode()).hexdigest()[:24].upper()


swift = sorted(os.path.basename(p) for p in glob.glob(os.path.join(ROOT, SRC, "*.swift")))
wswift = sorted(os.path.basename(p) for p in glob.glob(os.path.join(ROOT, WSRC, "*.swift")))
refs = {f: uid("ref" + f) for f in swift}
builds = {f: uid("build" + f) for f in swift}
wrefs = {f: uid("wref" + f) for f in wswift}
wbuilds = {f: uid("wbuild" + f) for f in wswift}
sbuilds = {f: uid("wsharedbuild" + f) for f in SHARED}
assets_ref, assets_build = uid("refassets"), uid("buildassets")
plist_ref, w_plist_ref = uid("refplist"), uid("wrefplist")
app_ref, appex_ref = uid("refapp"), uid("refappex")
grp_main, grp_src, grp_w, grp_prod = uid("grpmain"), uid("grpsrc"), uid("grpw"), uid("grpprod")
tgt, w_tgt, proj = uid("target"), uid("wtarget"), uid("project")
ph_src, ph_fw, ph_res = uid("phsrc"), uid("phfw"), uid("phres")
w_ph_src, w_ph_fw, w_ph_res = uid("wphsrc"), uid("wphfw"), uid("wphres")
embed_ph, embed_build = uid("embedph"), uid("embedbuild")
dep, proxy = uid("dep"), uid("proxy")
cl_proj, cl_tgt, w_cl_tgt = uid("clproj"), uid("cltgt"), uid("wcltgt")
cfg = {k: uid(k) for k in ("pd", "pr", "td", "tr", "wtd", "wtr")}

o = []
w = o.append
T = "\t"


def section(name, lines):
    w(f"/* Begin {name} section */")
    for l in lines:
        w(l)
    w(f"/* End {name} section */\n")


w("// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 56;\n\tobjects = {\n")

# --- PBXBuildFile
L = []
for f in swift:
    L.append(f"\t\t{builds[f]} /* {f} in Sources */ = {{isa = PBXBuildFile; fileRef = {refs[f]} /* {f} */; }};")
L.append(f"\t\t{assets_build} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {assets_ref} /* Assets.xcassets */; }};")
for f in wswift:
    L.append(f"\t\t{wbuilds[f]} /* {f} in Sources */ = {{isa = PBXBuildFile; fileRef = {wrefs[f]} /* {f} */; }};")
for f in SHARED:
    L.append(f"\t\t{sbuilds[f]} /* {f} in Sources (widgets) */ = {{isa = PBXBuildFile; fileRef = {refs[f]} /* {f} */; }};")
L.append(f"\t\t{embed_build} /* {WNAME}.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {appex_ref} /* {WNAME}.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};")
section("PBXBuildFile", L)

# --- PBXContainerItemProxy
section("PBXContainerItemProxy", [
    f"\t\t{proxy} /* PBXContainerItemProxy */ = {{\n\t\t\tisa = PBXContainerItemProxy;\n\t\t\tcontainerPortal = {proj} /* Project object */;\n\t\t\tproxyType = 1;\n\t\t\tremoteGlobalIDString = {w_tgt};\n\t\t\tremoteInfo = {WNAME};\n\t\t}};"])

# --- PBXCopyFilesBuildPhase
section("PBXCopyFilesBuildPhase", [
    f"\t\t{embed_ph} /* Embed Foundation Extensions */ = {{\n\t\t\tisa = PBXCopyFilesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tdstPath = \"\";\n\t\t\tdstSubfolderSpec = 13;\n\t\t\tfiles = (\n\t\t\t\t{embed_build} /* {WNAME}.appex in Embed Foundation Extensions */,\n\t\t\t);\n\t\t\tname = \"Embed Foundation Extensions\";\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};"])

# --- PBXFileReference
L = []
for f in swift:
    L.append(f"\t\t{refs[f]} /* {f} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {f}; sourceTree = \"<group>\"; }};")
for f in wswift:
    L.append(f"\t\t{wrefs[f]} /* {f} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {f}; sourceTree = \"<group>\"; }};")
L.append(f"\t\t{assets_ref} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = \"<group>\"; }};")
L.append(f"\t\t{plist_ref} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; }};")
L.append(f"\t\t{w_plist_ref} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; }};")
L.append(f"\t\t{app_ref} /* {NAME}.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {NAME}.app; sourceTree = BUILT_PRODUCTS_DIR; }};")
L.append(f"\t\t{appex_ref} /* {WNAME}.appex */ = {{isa = PBXFileReference; explicitFileType = \"wrapper.app-extension\"; includeInIndex = 0; path = {WNAME}.appex; sourceTree = BUILT_PRODUCTS_DIR; }};")
section("PBXFileReference", L)


def fw_phase(i):
    return f"\t\t{i} /* Frameworks */ = {{\n\t\t\tisa = PBXFrameworksBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};"


section("PBXFrameworksBuildPhase", [fw_phase(ph_fw), fw_phase(w_ph_fw)])

# --- PBXGroup
kids = "".join(f"\t\t\t\t{refs[f]} /* {f} */,\n" for f in swift) + f"\t\t\t\t{assets_ref} /* Assets.xcassets */,\n\t\t\t\t{plist_ref} /* Info.plist */,\n"
wkids = "".join(f"\t\t\t\t{wrefs[f]} /* {f} */,\n" for f in wswift) + f"\t\t\t\t{w_plist_ref} /* Info.plist */,\n"
section("PBXGroup", [
    f"\t\t{grp_main} = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n\t\t\t\t{grp_src} /* {SRC} */,\n\t\t\t\t{grp_w} /* {WSRC} */,\n\t\t\t\t{grp_prod} /* Products */,\n\t\t\t);\n\t\t\tsourceTree = \"<group>\";\n\t\t}};",
    f"\t\t{grp_src} /* {SRC} */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n{kids}\t\t\t);\n\t\t\tpath = {SRC};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};",
    f"\t\t{grp_w} /* {WSRC} */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n{wkids}\t\t\t);\n\t\t\tpath = {WSRC};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};",
    f"\t\t{grp_prod} /* Products */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n\t\t\t\t{app_ref} /* {NAME}.app */,\n\t\t\t\t{appex_ref} /* {WNAME}.appex */,\n\t\t\t);\n\t\t\tname = Products;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};",
])

# --- PBXNativeTarget
section("PBXNativeTarget", [
    f"\t\t{tgt} /* {NAME} */ = {{\n\t\t\tisa = PBXNativeTarget;\n\t\t\tbuildConfigurationList = {cl_tgt} /* Build configuration list for PBXNativeTarget \"{NAME}\" */;\n\t\t\tbuildPhases = (\n\t\t\t\t{ph_src} /* Sources */,\n\t\t\t\t{ph_fw} /* Frameworks */,\n\t\t\t\t{ph_res} /* Resources */,\n\t\t\t\t{embed_ph} /* Embed Foundation Extensions */,\n\t\t\t);\n\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n\t\t\t\t{dep} /* PBXTargetDependency */,\n\t\t\t);\n\t\t\tname = {NAME};\n\t\t\tproductName = {NAME};\n\t\t\tproductReference = {app_ref} /* {NAME}.app */;\n\t\t\tproductType = \"com.apple.product-type.application\";\n\t\t}};",
    f"\t\t{w_tgt} /* {WNAME} */ = {{\n\t\t\tisa = PBXNativeTarget;\n\t\t\tbuildConfigurationList = {w_cl_tgt} /* Build configuration list for PBXNativeTarget \"{WNAME}\" */;\n\t\t\tbuildPhases = (\n\t\t\t\t{w_ph_src} /* Sources */,\n\t\t\t\t{w_ph_fw} /* Frameworks */,\n\t\t\t\t{w_ph_res} /* Resources */,\n\t\t\t);\n\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n\t\t\t);\n\t\t\tname = {WNAME};\n\t\t\tproductName = {WNAME};\n\t\t\tproductReference = {appex_ref} /* {WNAME}.appex */;\n\t\t\tproductType = \"com.apple.product-type.app-extension\";\n\t\t}};",
])

# --- PBXProject
section("PBXProject", [
    f"\t\t{proj} /* Project object */ = {{\n\t\t\tisa = PBXProject;\n\t\t\tattributes = {{\n\t\t\t\tBuildIndependentTargetsInParallel = 1;\n\t\t\t\tLastSwiftUpdateCheck = 1600;\n\t\t\t\tLastUpgradeCheck = 1600;\n\t\t\t}};\n\t\t\tbuildConfigurationList = {cl_proj} /* Build configuration list for PBXProject \"{NAME}\" */;\n\t\t\tcompatibilityVersion = \"Xcode 14.0\";\n\t\t\tdevelopmentRegion = fr;\n\t\t\thasScannedForEncodings = 0;\n\t\t\tknownRegions = (\n\t\t\t\tfr,\n\t\t\t\tBase,\n\t\t\t);\n\t\t\tmainGroup = {grp_main};\n\t\t\tproductRefGroup = {grp_prod} /* Products */;\n\t\t\tprojectDirPath = \"\";\n\t\t\tprojectRoot = \"\";\n\t\t\ttargets = (\n\t\t\t\t{tgt} /* {NAME} */,\n\t\t\t\t{w_tgt} /* {WNAME} */,\n\t\t\t);\n\t\t}};"])

# --- PBXResourcesBuildPhase
section("PBXResourcesBuildPhase", [
    f"\t\t{ph_res} /* Resources */ = {{\n\t\t\tisa = PBXResourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t\t{assets_build} /* Assets.xcassets in Resources */,\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};",
    f"\t\t{w_ph_res} /* Resources */ = {{\n\t\t\tisa = PBXResourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};"])

# --- PBXSourcesBuildPhase
files = "".join(f"\t\t\t\t{builds[f]} /* {f} in Sources */,\n" for f in swift)
wfiles = "".join(f"\t\t\t\t{wbuilds[f]} /* {f} in Sources */,\n" for f in wswift) + "".join(f"\t\t\t\t{sbuilds[f]} /* {f} in Sources (widgets) */,\n" for f in SHARED)
section("PBXSourcesBuildPhase", [
    f"\t\t{ph_src} /* Sources */ = {{\n\t\t\tisa = PBXSourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n{files}\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};",
    f"\t\t{w_ph_src} /* Sources */ = {{\n\t\t\tisa = PBXSourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n{wfiles}\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};"])

# --- PBXTargetDependency
section("PBXTargetDependency", [
    f"\t\t{dep} /* PBXTargetDependency */ = {{\n\t\t\tisa = PBXTargetDependency;\n\t\t\ttarget = {w_tgt} /* {WNAME} */;\n\t\t\ttargetProxy = {proxy} /* PBXContainerItemProxy */;\n\t\t}};"])

# --- XCBuildConfiguration
common = '''\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCOPY_PHASE_STRIP = NO;
\t\t\t\tGCC_NO_COMMON_BLOCKS = YES;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_VERSION = 5.0;
'''
tgt_set = f'''\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tCODE_SIGN_ENTITLEMENTS = {SRC}/{SRC}.entitlements;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = {BUILD};
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = {SRC}/Info.plist;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t);
\t\t\t\tOTHER_LDFLAGS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"-weak_framework",
\t\t\t\t\tFoundationModels,
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = {VERSION};
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;
\t\t\t\tTARGETED_DEVICE_FAMILY = 1;
'''
w_set = f'''\t\t\t\tCODE_SIGN_ENTITLEMENTS = {WSRC}/{WSRC}.entitlements;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = {BUILD};
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = {WSRC}/Info.plist;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 18.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t\t"@executable_path/../../Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = {VERSION};
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = {W_BUNDLE_ID};
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSKIP_INSTALL = YES;
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;
\t\t\t\tTARGETED_DEVICE_FAMILY = 1;
'''


def conf(i, name, body):
    return f"\t\t{i} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n{body}\t\t\t}};\n\t\t\tname = {name};\n\t\t}};"


section("XCBuildConfiguration", [
    conf(cfg["pd"], "Debug", common + '\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;\n\t\t\t\tONLY_ACTIVE_ARCH = YES;\n\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";\n'),
    conf(cfg["pr"], "Release", common + '\t\t\t\tDEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";\n\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;\n\t\t\t\tVALIDATE_PRODUCT = YES;\n'),
    conf(cfg["td"], "Debug", tgt_set),
    conf(cfg["tr"], "Release", tgt_set),
    conf(cfg["wtd"], "Debug", w_set),
    conf(cfg["wtr"], "Release", w_set),
])


def cl(i, label, d, r):
    return f"\t\t{i} /* Build configuration list for {label} */ = {{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t{d} /* Debug */,\n\t\t\t\t{r} /* Release */,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n\t\t}};"


section("XCConfigurationList", [
    cl(cl_proj, f'PBXProject "{NAME}"', cfg["pd"], cfg["pr"]),
    cl(cl_tgt, f'PBXNativeTarget "{NAME}"', cfg["td"], cfg["tr"]),
    cl(w_cl_tgt, f'PBXNativeTarget "{WNAME}"', cfg["wtd"], cfg["wtr"]),
])
w("\t};\n\trootObject = " + proj + " /* Project object */;\n}")

d = os.path.join(ROOT, NAME + ".xcodeproj")
os.makedirs(d, exist_ok=True)
open(os.path.join(d, "project.pbxproj"), "w").write("\n".join(o) + "\n")
print("OK", len(swift), "fichiers Swift +", len(wswift), "extension")
