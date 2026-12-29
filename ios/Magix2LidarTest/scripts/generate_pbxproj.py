#!/usr/bin/env python3
"""Régénère project.pbxproj à partir des fichiers présents. Optionnel pour Sébastien."""

from __future__ import annotations

from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PBX = ROOT / "Magix2LidarTest.xcodeproj" / "project.pbxproj"


def collect() -> list[tuple[str, str]]:
    files: list[tuple[str, str]] = []
    for path in sorted((ROOT / "Magix2LidarTest").rglob("*.swift")):
        files.append((path.relative_to(ROOT).as_posix(), "sourcecode.swift"))
    for module in ("Magix2Safety", "Magix2Perception", "Magix2World", "Magix2Planning", "Magix2Recording"):
        for path in sorted((ROOT / "Sources" / module).rglob("*.swift")):
            files.append((path.relative_to(ROOT).as_posix(), "sourcecode.swift"))
    files.append(("Magix2LidarTest/Assets.xcassets", "folder.assetcatalog"))
    files.append(("Magix2LidarTest/Preview Content/Preview Assets.xcassets", "folder.assetcatalog"))
    files.append(("Magix2LidarTest/Info.plist", "text.plist.xml"))
    files.append(("Models/YOLOXNano.mlpackage", "folder.mlpackage"))
    files.append(("Models/LICENSE-YOLOX.txt", "text"))
    return files


def hid(n: int) -> str:
    return f"A11D1DA2{n:016X}"


def main() -> None:
    files = collect()
    file_refs = []
    build_files = []
    source_builds = []
    resource_builds = []
    groups: dict[str, list[str]] = {
        "app": [],
        "session": [],
        "views": [],
        "voice": [],
        "detection": [],
        "safety": [],
        "perception": [],
        "world": [],
        "planning": [],
        "recording": [],
        "models": [],
        "preview": [],
    }

    next_id = 0x101
    entries = []
    for rel, ftype in files:
        file_id = hid(next_id)
        next_id += 1
        build_id = hid(next_id)
        next_id += 1
        name = Path(rel).name
        entries.append((rel, ftype, name, file_id, build_id))
        file_refs.append(
            f'\t\t{file_id} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; path = "{rel}"; sourceTree = SOURCE_ROOT; }};'
        )
        if rel.endswith(".swift"):
            build_files.append(f"\t\t{build_id} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {file_id} /* {name} */; }};")
            source_builds.append(f"\t\t\t\t{build_id} /* {name} in Sources */,")
        elif rel.endswith(".xcassets") or rel.endswith(".mlpackage") or rel.endswith(".txt"):
            build_files.append(f"\t\t{build_id} /* {name} in Resources */ = {{isa = PBXBuildFile; fileRef = {file_id} /* {name} */; }};")
            resource_builds.append(f"\t\t\t\t{build_id} /* {name} in Resources */,")

        if rel.startswith("Magix2LidarTest/Session/"):
            groups["session"].append(f"\t\t\t\t{file_id} /* {name} */,")
        elif rel.startswith("Magix2LidarTest/Views/"):
            groups["views"].append(f"\t\t\t\t{file_id} /* {name} */,")
        elif rel.startswith("Magix2LidarTest/Voice/"):
            groups["voice"].append(f"\t\t\t\t{file_id} /* {name} */,")
        elif rel.startswith("Magix2LidarTest/Detection/"):
            groups["detection"].append(f"\t\t\t\t{file_id} /* {name} */,")
        elif rel.startswith("Magix2LidarTest/") and rel.endswith(".swift"):
            groups["app"].append(f"\t\t\t\t{file_id} /* {name} */,")
        elif "Magix2Safety" in rel:
            groups["safety"].append(f"\t\t\t\t{file_id} /* {name} */,")
        elif "Magix2Perception" in rel:
            groups["perception"].append(f"\t\t\t\t{file_id} /* {name} */,")
        elif "Magix2World" in rel:
            groups["world"].append(f"\t\t\t\t{file_id} /* {name} */,")
        elif "Magix2Planning" in rel:
            groups["planning"].append(f"\t\t\t\t{file_id} /* {name} */,")
        elif "Magix2Recording" in rel:
            groups["recording"].append(f"\t\t\t\t{file_id} /* {name} */,")
        elif rel.startswith("Models/"):
            groups["models"].append(f"\t\t\t\t{file_id} /* {name} */,")
        elif rel.endswith("Info.plist") or rel.endswith("Assets.xcassets"):
            if "Preview" in rel:
                groups["preview"].append(f"\t\t\t\t{file_id} /* {name} */,")
            else:
                groups["app"].append(f"\t\t\t\t{file_id} /* {name} */,")

    # Keep stable product / target ids from the original project.
    text = f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 56;
	objects = {{

/* Begin PBXBuildFile section */
{chr(10).join(build_files)}
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
		A11D1DA20000000000000006 /* Magix2LidarTest.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = Magix2LidarTest.app; sourceTree = BUILT_PRODUCTS_DIR; }};
{chr(10).join(file_refs)}
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		A11D1DA20000000000000004 /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		A11D1DA20000000000000007 = {{
			isa = PBXGroup;
			children = (
				A11D1DA20000000000000008 /* Magix2LidarTest */,
				A11D1DA2000000000000000A /* Sources */,
				A11D1DA20000000000000013 /* Models */,
				A11D1DA20000000000000009 /* Products */,
			);
			sourceTree = "<group>";
		}};
		A11D1DA20000000000000008 /* Magix2LidarTest */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(groups["app"])}
				A11D1DA2000000000000000B /* Session */,
				A11D1DA20000000000000012 /* Views */,
				A11D1DA20000000000000014 /* Voice */,
				A11D1DA20000000000000015 /* Detection */,
			);
			path = Magix2LidarTest;
			sourceTree = "<group>";
		}};
		A11D1DA2000000000000000B /* Session */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(groups["session"])}
			);
			path = Session;
			sourceTree = "<group>";
		}};
		A11D1DA20000000000000012 /* Views */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(groups["views"])}
			);
			path = Views;
			sourceTree = "<group>";
		}};
		A11D1DA20000000000000014 /* Voice */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(groups["voice"])}
			);
			path = Voice;
			sourceTree = "<group>";
		}};
		A11D1DA20000000000000015 /* Detection */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(groups["detection"])}
			);
			path = Detection;
			sourceTree = "<group>";
		}};
		A11D1DA2000000000000000A /* Sources */ = {{
			isa = PBXGroup;
			children = (
				A11D1DA20000000000000016 /* Magix2Safety */,
				A11D1DA20000000000000017 /* Magix2Perception */,
				A11D1DA20000000000000018 /* Magix2World */,
				A11D1DA20000000000000019 /* Magix2Planning */,
				A11D1DA2000000000000001A /* Magix2Recording */,
			);
			path = Sources;
			sourceTree = "<group>";
		}};
		A11D1DA20000000000000016 /* Magix2Safety */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(groups["safety"])}
			);
			path = Magix2Safety;
			sourceTree = "<group>";
		}};
		A11D1DA20000000000000017 /* Magix2Perception */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(groups["perception"])}
			);
			path = Magix2Perception;
			sourceTree = "<group>";
		}};
		A11D1DA20000000000000018 /* Magix2World */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(groups["world"])}
			);
			path = Magix2World;
			sourceTree = "<group>";
		}};
		A11D1DA20000000000000019 /* Magix2Planning */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(groups["planning"])}
			);
			path = Magix2Planning;
			sourceTree = "<group>";
		}};
		A11D1DA2000000000000001A /* Magix2Recording */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(groups["recording"])}
			);
			path = Magix2Recording;
			sourceTree = "<group>";
		}};
		A11D1DA20000000000000013 /* Models */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(groups["models"])}
			);
			path = Models;
			sourceTree = "<group>";
		}};
		A11D1DA20000000000000009 /* Products */ = {{
			isa = PBXGroup;
			children = (
				A11D1DA20000000000000006 /* Magix2LidarTest.app */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		A11D1DA20000000000000002 /* Magix2LidarTest */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = A11D1DA2000000000000000D /* Build configuration list for PBXNativeTarget "Magix2LidarTest" */;
			buildPhases = (
				A11D1DA20000000000000003 /* Sources */,
				A11D1DA20000000000000004 /* Frameworks */,
				A11D1DA20000000000000005 /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = Magix2LidarTest;
			productName = Magix2LidarTest;
			productReference = A11D1DA20000000000000006 /* Magix2LidarTest.app */;
			productType = "com.apple.product-type.application";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		A11D1DA20000000000000001 /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
				TargetAttributes = {{
					A11D1DA20000000000000002 = {{
						CreatedOnToolsVersion = 16.0;
					}};
				}};
			}};
			buildConfigurationList = A11D1DA2000000000000000C /* Build configuration list for PBXProject "Magix2LidarTest" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = fr;
			hasScannedForEncodings = 0;
			knownRegions = (
				fr,
				en,
				Base,
			);
			mainGroup = A11D1DA20000000000000007;
			productRefGroup = A11D1DA20000000000000009 /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				A11D1DA20000000000000002 /* Magix2LidarTest */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		A11D1DA20000000000000005 /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{chr(10).join(resource_builds)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		A11D1DA20000000000000003 /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{chr(10).join(source_builds)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
		A11D1DA2000000000000000E /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_TESTABILITY = YES;
				GCC_DYNAMIC_NO_PIC = NO;
				GCC_OPTIMIZATION_LEVEL = 0;
				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = iphoneos;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
				SWIFT_VERSION = 5.0;
			}};
			name = Debug;
		}};
		A11D1DA2000000000000000F /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
				SDKROOT = iphoneos;
				SWIFT_COMPILATION_MODE = wholemodule;
				SWIFT_VERSION = 5.0;
				VALIDATE_PRODUCT = YES;
			}};
			name = Release;
		}};
		A11D1DA20000000000000010 /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				DEVELOPMENT_TEAM = "";
				ENABLE_PREVIEWS = YES;
				GENERATE_INFOPLIST_FILE = YES;
				INFOPLIST_FILE = "Magix2LidarTest/Info.plist";
				INFOPLIST_KEY_CFBundleDisplayName = "Magix2 LiDAR";
				INFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.utilities";
				INFOPLIST_KEY_NSCameraUsageDescription = "Magix2 utilise la caméra et le scanner LiDAR pour afficher une carte de distance et tester le filtre de sécurité. Aucune commande n’est envoyée au fauteuil.";
				INFOPLIST_KEY_NSMicrophoneUsageDescription = "Magix2 utilise le micro uniquement pour les commandes vocales locales.";
				INFOPLIST_KEY_NSSpeechRecognitionUsageDescription = "Magix2 reconnaît des commandes vocales courtes sur l’appareil.";
				INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;
				INFOPLIST_KEY_UILaunchScreen_Generation = YES;
				INFOPLIST_KEY_UISupportedInterfaceOrientations = "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 1.0;
				PRODUCT_BUNDLE_IDENTIFIER = fr.magix2.lidartest;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = 1;
			}};
			name = Debug;
		}};
		A11D1DA20000000000000011 /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				DEVELOPMENT_TEAM = "";
				ENABLE_PREVIEWS = YES;
				GENERATE_INFOPLIST_FILE = YES;
				INFOPLIST_FILE = "Magix2LidarTest/Info.plist";
				INFOPLIST_KEY_CFBundleDisplayName = "Magix2 LiDAR";
				INFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.utilities";
				INFOPLIST_KEY_NSCameraUsageDescription = "Magix2 utilise la caméra et le scanner LiDAR pour afficher une carte de distance et tester le filtre de sécurité. Aucune commande n’est envoyée au fauteuil.";
				INFOPLIST_KEY_NSMicrophoneUsageDescription = "Magix2 utilise le micro uniquement pour les commandes vocales locales.";
				INFOPLIST_KEY_NSSpeechRecognitionUsageDescription = "Magix2 reconnaît des commandes vocales courtes sur l’appareil.";
				INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;
				INFOPLIST_KEY_UILaunchScreen_Generation = YES;
				INFOPLIST_KEY_UISupportedInterfaceOrientations = "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 1.0;
				PRODUCT_BUNDLE_IDENTIFIER = fr.magix2.lidartest;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = 1;
			}};
			name = Release;
		}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		A11D1DA2000000000000000C /* Build configuration list for PBXProject "Magix2LidarTest" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				A11D1DA2000000000000000E /* Debug */,
				A11D1DA2000000000000000F /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		A11D1DA2000000000000000D /* Build configuration list for PBXNativeTarget "Magix2LidarTest" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				A11D1DA20000000000000010 /* Debug */,
				A11D1DA20000000000000011 /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */
	}};
	rootObject = A11D1DA20000000000000001 /* Project object */;
}}
"""
    PBX.write_text(text, encoding="utf-8")
    print(f"écrit {PBX} ({len(files)} fichiers)")


if __name__ == "__main__":
    main()
