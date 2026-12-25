#!/usr/bin/env python3
"""Régénère skiomigo.xcodeproj. Les sources sont prises par dossier :
ajouter un fichier .swift dans Shared, Skiomigo ou SkiomigoWatch suffit."""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
TEAM = "$(SKI_TEAM)"
BUNDLE = "$(SKI_BUNDLE)"

objects, ids = {}, {}


def oid(key):
    ids.setdefault(key, "5C10%020X" % (len(ids) + 1))
    return ids[key]


def add(key, **fields):
    objects[oid(key)] = fields
    return oid(key)


def configs(key, debug, release):
    d = add(key + "D", isa="XCBuildConfiguration", name="Debug", buildSettings=debug)
    r = add(key + "R", isa="XCBuildConfiguration", name="Release", buildSettings=release)
    if key == "project":
        for c in (d, r):
            objects[c]["baseConfigurationReference"] = oid("signing")
    return add(key + "L", isa="XCConfigurationList", buildConfigurations=[d, r],
               defaultConfigurationIsVisible=0, defaultConfigurationName="Release")


def target_settings(extra):
    return {"CODE_SIGN_STYLE": "Automatic", "DEVELOPMENT_TEAM": TEAM, "CURRENT_PROJECT_VERSION": "10",
            "MARKETING_VERSION": "1.0", "GENERATE_INFOPLIST_FILE": "YES",
            "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "PRODUCT_NAME": "$(TARGET_NAME)",
            "SWIFT_VERSION": "5.0", "SWIFT_EMIT_LOC_STRINGS": "YES",
            "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES", "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
            **extra}


def phases(key):
    kinds = (("src", "PBXSourcesBuildPhase"), ("fw", "PBXFrameworksBuildPhase"), ("res", "PBXResourcesBuildPhase"))
    return [add(key + k, isa=isa, buildActionMask=2147483647, files=[], runOnlyForDeploymentPostprocessing=0)
            for k, isa in kinds]


def serialize(value, depth=1):
    pad = "\t" * depth
    if isinstance(value, dict):
        body = "".join(f"{pad}{json.dumps(k)} = {serialize(v, depth + 1)};\n" for k, v in value.items())
        return "{\n" + body + "\t" * (depth - 1) + "}"
    if isinstance(value, list):
        return "(" + "".join(f"{serialize(v, depth + 1)}, " for v in value) + ")"
    return str(value) if isinstance(value, int) else json.dumps(value, ensure_ascii=False)


ios = target_settings({"PRODUCT_BUNDLE_IDENTIFIER": BUNDLE, "SDKROOT": "iphoneos",
                       "IPHONEOS_DEPLOYMENT_TARGET": "18.0", "INFOPLIST_FILE": "Config/iOS-Info.plist",
                       "CODE_SIGN_ENTITLEMENTS": "Config/iOS.entitlements",
                       "TARGETED_DEVICE_FAMILY": "1"})
ios["ASSETCATALOG_COMPILER_APPICON_NAME"] = "ArvesIcon"
watch = target_settings({"PRODUCT_BUNDLE_IDENTIFIER": BUNDLE + ".watchkitapp", "SDKROOT": "watchos",
                         "WATCHOS_DEPLOYMENT_TARGET": "11.0", "INFOPLIST_FILE": "Config/Watch-Info.plist",
                         "CODE_SIGN_ENTITLEMENTS": "Config/Watch.entitlements",
                         "TARGETED_DEVICE_FAMILY": "4", "SKIP_INSTALL": "YES"})

for group in ("Shared", "Skiomigo", "SkiomigoWatch", "Activity", "SkiomigoWidgets"):
    add("g" + group, isa="PBXFileSystemSynchronizedRootGroup", path=group, sourceTree="<group>")
for key, product in (("pApp", "Skiomigo.app"), ("pWatch", "SkiomigoWatch.app")):
    add(key, isa="PBXFileReference", explicitFileType="wrapper.application", includeInIndex=0,
        path=product, sourceTree="BUILT_PRODUCTS_DIR")
add("pWidgets", isa="PBXFileReference", explicitFileType="wrapper.app-extension", includeInIndex=0,
    path="SkiomigoWidgets.appex", sourceTree="BUILT_PRODUCTS_DIR")
add("signing", isa="PBXFileReference", lastKnownFileType="text.xcconfig", path="Config/Signing.xcconfig", sourceTree="<group>")
add("products", isa="PBXGroup", children=[oid("pApp"), oid("pWatch"), oid("pWidgets")], name="Products", sourceTree="<group>")
add("main", isa="PBXGroup", sourceTree="<group>",
    children=[oid("signing"), oid("gShared"), oid("gSkiomigo"), oid("gSkiomigoWatch"), oid("gActivity"), oid("gSkiomigoWidgets"), oid("products")])

base = {"CLANG_ENABLE_MODULES": "YES", "ENABLE_USER_SCRIPT_SANDBOXING": "YES"}
project_configs = configs(
    "project",
    {**base, "DEBUG_INFORMATION_FORMAT": "dwarf", "ONLY_ACTIVE_ARCH": "YES", "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
     "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG", "ENABLE_TESTABILITY": "YES"},
    {**base, "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "SWIFT_COMPILATION_MODE": "wholemodule"})

add("watchTarget", isa="PBXNativeTarget", name="SkiomigoWatch", productName="SkiomigoWatch",
    productReference=oid("pWatch"), productType="com.apple.product-type.application",
    buildConfigurationList=configs("watch", watch, watch), buildPhases=phases("watch"), buildRules=[],
    dependencies=[], fileSystemSynchronizedGroups=[oid("gShared"), oid("gSkiomigoWatch")])
add("proxy", isa="PBXContainerItemProxy", containerPortal=oid("root"), proxyType=1,
    remoteGlobalIDString=oid("watchTarget"), remoteInfo="SkiomigoWatch")
add("dependency", isa="PBXTargetDependency", target=oid("watchTarget"), targetProxy=oid("proxy"))
add("embedFile", isa="PBXBuildFile", fileRef=oid("pWatch"), settings={"ATTRIBUTES": ["RemoveHeadersOnCopy"]})
add("embed", isa="PBXCopyFilesBuildPhase", buildActionMask=2147483647, dstPath="$(CONTENTS_FOLDER_PATH)/Watch",
    dstSubfolderSpec=16, files=[oid("embedFile")], name="Embed Watch Content",
    runOnlyForDeploymentPostprocessing=0)
widgets = target_settings({"PRODUCT_BUNDLE_IDENTIFIER": BUNDLE + ".widgets", "SDKROOT": "iphoneos",
                           "IPHONEOS_DEPLOYMENT_TARGET": "18.0", "INFOPLIST_FILE": "Config/Widgets-Info.plist",
                           "TARGETED_DEVICE_FAMILY": "1", "SKIP_INSTALL": "YES",
                           "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks",
                                                       "@executable_path/../../Frameworks"]})
widgets.pop("ASSETCATALOG_COMPILER_APPICON_NAME")
add("widgetTarget", isa="PBXNativeTarget", name="SkiomigoWidgets", productName="SkiomigoWidgets",
    productReference=oid("pWidgets"), productType="com.apple.product-type.app-extension",
    buildConfigurationList=configs("widgets", widgets, widgets), buildPhases=phases("widgets"), buildRules=[],
    dependencies=[], fileSystemSynchronizedGroups=[oid("gActivity"), oid("gSkiomigoWidgets")])
add("wProxy", isa="PBXContainerItemProxy", containerPortal=oid("root"), proxyType=1,
    remoteGlobalIDString=oid("widgetTarget"), remoteInfo="SkiomigoWidgets")
add("wDependency", isa="PBXTargetDependency", target=oid("widgetTarget"), targetProxy=oid("wProxy"))
add("wEmbedFile", isa="PBXBuildFile", fileRef=oid("pWidgets"), settings={"ATTRIBUTES": ["RemoveHeadersOnCopy"]})
add("wEmbed", isa="PBXCopyFilesBuildPhase", buildActionMask=2147483647, dstPath="", dstSubfolderSpec=13,
    files=[oid("wEmbedFile")], name="Embed Foundation Extensions", runOnlyForDeploymentPostprocessing=0)
add("appTarget", isa="PBXNativeTarget", name="Skiomigo", productName="Skiomigo", productReference=oid("pApp"),
    productType="com.apple.product-type.application", buildConfigurationList=configs("app", ios, ios),
    buildPhases=phases("app") + [oid("embed"), oid("wEmbed")], buildRules=[],
    dependencies=[oid("dependency"), oid("wDependency")],
    fileSystemSynchronizedGroups=[oid("gShared"), oid("gSkiomigo"), oid("gActivity")])
add("root", isa="PBXProject", attributes={"LastUpgradeCheck": 2730}, buildConfigurationList=project_configs,
    developmentRegion="fr", hasScannedForEncodings=0, knownRegions=["fr", "en", "nl", "it", "de", "Base"], mainGroup=oid("main"),
    preferredProjectObjectVersion=77, productRefGroup=oid("products"), projectDirPath="", projectRoot="",
    targets=[oid("appTarget"), oid("watchTarget"), oid("widgetTarget")])

project = ROOT / "skiomigo.xcodeproj"
project.mkdir(exist_ok=True)
(project / "project.pbxproj").write_text("// !$*UTF8*$!\n" + serialize(
    {"archiveVersion": 1, "classes": {}, "objectVersion": 77, "objects": objects, "rootObject": oid("root")}) + "\n")
