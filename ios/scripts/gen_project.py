#!/usr/bin/env python3
"""AsthmaAlert.xcodeproj/project.pbxproj 생성기.

Xcode 16+의 폴더 동기화 그룹(PBXFileSystemSynchronizedRootGroup)을 사용하므로
AsthmaAlert/, AsthmaAlertTests/ 폴더에 파일을 추가하면 자동으로 프로젝트에 포함된다.
"""
import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUNDLE_ID = "kr.aiworkshop.asthmaalert"
APP = "AsthmaAlert"
TESTS = "AsthmaAlertTests"


def oid(name: str) -> str:
    return hashlib.md5(name.encode()).hexdigest()[:24].upper()


I = {k: oid(k) for k in [
    "proj", "main_group", "products_group", "app_group", "test_group",
    "app_product", "test_product", "app_target", "test_target",
    "app_src", "app_fw", "app_res", "test_src", "test_fw", "test_res",
    "proxy", "dep", "proj_cfgs", "app_cfgs", "test_cfgs",
    "proj_debug", "proj_release", "app_debug", "app_release", "test_debug", "test_release",
]}

COMMON_PROJECT = """
				ALWAYS_SEARCH_USER_PATHS = NO;
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				ENABLE_USER_SCRIPT_SANDBOXING = YES;
				GCC_C_LANGUAGE_STANDARD = gnu17;
				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
				LOCALIZATION_PREFERS_STRING_CATALOGS = YES;
				SDKROOT = iphoneos;
				SWIFT_VERSION = 5.0;"""

APP_SETTINGS = f"""
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				CODE_SIGN_STYLE = Automatic;
				DEVELOPMENT_TEAM = S5N6A9U42D;
				CURRENT_PROJECT_VERSION = 1;
				ENABLE_PREVIEWS = YES;
				GENERATE_INFOPLIST_FILE = YES;
				INFOPLIST_FILE = Config/Info.plist;
				INFOPLIST_KEY_CFBundleDisplayName = "숨편한날";
				INFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.healthcare-fitness";
				INFOPLIST_KEY_NSLocationWhenInUseUsageDescription = "현재 지역의 날씨·대기 정보와 주변 약국을 찾기 위해 위치를 사용해요. 위치는 기기 밖으로 저장되지 않아요.";
				INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;
				INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents = YES;
				INFOPLIST_KEY_UILaunchScreen_Generation = YES;
				INFOPLIST_KEY_UISupportedInterfaceOrientations = UIInterfaceOrientationPortrait;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 1.0;
				PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				TARGETED_DEVICE_FAMILY = 1;"""

TEST_SETTINGS = f"""
				BUNDLE_LOADER = "$(TEST_HOST)";
				CODE_SIGN_STYLE = Automatic;
				DEVELOPMENT_TEAM = S5N6A9U42D;
				CURRENT_PROJECT_VERSION = 1;
				GENERATE_INFOPLIST_FILE = YES;
				MARKETING_VERSION = 1.0;
				PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID}.tests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = NO;
				TARGETED_DEVICE_FAMILY = 1;
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/{APP}.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/{APP}";"""

DEBUG_EXTRA = """
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_TESTABILITY = YES;
				GCC_OPTIMIZATION_LEVEL = 0;
				ONLY_ACTIVE_ARCH = YES;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";"""

RELEASE_EXTRA = """
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				SWIFT_COMPILATION_MODE = wholemodule;
				VALIDATE_PRODUCT = YES;"""


def cfg(key, name, settings):
    return f"""		{I[key]} /* {name} */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{{settings}
			}};
			name = {name};
		}};
"""


def phase(key, isa):
    return f"""		{I[key]} = {{
			isa = {isa};
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
"""


pbx = f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 77;
	objects = {{

/* Begin PBXContainerItemProxy section */
		{I['proxy']} = {{
			isa = PBXContainerItemProxy;
			containerPortal = {I['proj']};
			proxyType = 1;
			remoteGlobalIDString = {I['app_target']};
			remoteInfo = {APP};
		}};
/* End PBXContainerItemProxy section */

/* Begin PBXFileReference section */
		{I['app_product']} = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {APP}.app; sourceTree = BUILT_PRODUCTS_DIR; }};
		{I['test_product']} = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = {TESTS}.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};
/* End PBXFileReference section */

/* Begin PBXFileSystemSynchronizedRootGroup section */
		{I['app_group']} = {{
			isa = PBXFileSystemSynchronizedRootGroup;
			path = {APP};
			sourceTree = "<group>";
		}};
		{I['test_group']} = {{
			isa = PBXFileSystemSynchronizedRootGroup;
			path = {TESTS};
			sourceTree = "<group>";
		}};
/* End PBXFileSystemSynchronizedRootGroup section */

/* Begin PBXFrameworksBuildPhase section */
{phase('app_fw', 'PBXFrameworksBuildPhase')}{phase('test_fw', 'PBXFrameworksBuildPhase')}/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		{I['main_group']} = {{
			isa = PBXGroup;
			children = (
				{I['app_group']},
				{I['test_group']},
				{I['products_group']},
			);
			sourceTree = "<group>";
		}};
		{I['products_group']} = {{
			isa = PBXGroup;
			children = (
				{I['app_product']},
				{I['test_product']},
			);
			name = Products;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{I['app_target']} = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {I['app_cfgs']};
			buildPhases = (
				{I['app_src']},
				{I['app_fw']},
				{I['app_res']},
			);
			buildRules = (
			);
			dependencies = (
			);
			fileSystemSynchronizedGroups = (
				{I['app_group']},
			);
			name = {APP};
			packageProductDependencies = (
			);
			productName = {APP};
			productReference = {I['app_product']};
			productType = "com.apple.product-type.application";
		}};
		{I['test_target']} = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {I['test_cfgs']};
			buildPhases = (
				{I['test_src']},
				{I['test_fw']},
				{I['test_res']},
			);
			buildRules = (
			);
			dependencies = (
				{I['dep']},
			);
			fileSystemSynchronizedGroups = (
				{I['test_group']},
			);
			name = {TESTS};
			packageProductDependencies = (
			);
			productName = {TESTS};
			productReference = {I['test_product']};
			productType = "com.apple.product-type.bundle.unit-test";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{I['proj']} = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
				TargetAttributes = {{
					{I['app_target']} = {{
						CreatedOnToolsVersion = 16.0;
					}};
					{I['test_target']} = {{
						CreatedOnToolsVersion = 16.0;
						TestTargetID = {I['app_target']};
					}};
				}};
			}};
			buildConfigurationList = {I['proj_cfgs']};
			developmentRegion = ko;
			hasScannedForEncodings = 0;
			knownRegions = (
				ko,
				Base,
			);
			mainGroup = {I['main_group']};
			minimizedProjectReferenceProxies = 1;
			preferredProjectObjectVersion = 77;
			productRefGroup = {I['products_group']};
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{I['app_target']},
				{I['test_target']},
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
{phase('app_res', 'PBXResourcesBuildPhase')}{phase('test_res', 'PBXResourcesBuildPhase')}/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
{phase('app_src', 'PBXSourcesBuildPhase')}{phase('test_src', 'PBXSourcesBuildPhase')}/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
		{I['dep']} = {{
			isa = PBXTargetDependency;
			target = {I['app_target']};
			targetProxy = {I['proxy']};
		}};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
{cfg('proj_debug', 'Debug', COMMON_PROJECT + DEBUG_EXTRA)}{cfg('proj_release', 'Release', COMMON_PROJECT + RELEASE_EXTRA)}{cfg('app_debug', 'Debug', APP_SETTINGS)}{cfg('app_release', 'Release', APP_SETTINGS)}{cfg('test_debug', 'Debug', TEST_SETTINGS)}{cfg('test_release', 'Release', TEST_SETTINGS)}/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{I['proj_cfgs']} = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{I['proj_debug']},
				{I['proj_release']},
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{I['app_cfgs']} = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{I['app_debug']},
				{I['app_release']},
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{I['test_cfgs']} = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{I['test_debug']},
				{I['test_release']},
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */
	}};
	rootObject = {I['proj']};
}}
"""

out = ROOT / f"{APP}.xcodeproj" / "project.pbxproj"
out.parent.mkdir(exist_ok=True)
out.write_text(pbx, encoding="utf-8")
print("wrote", out)
