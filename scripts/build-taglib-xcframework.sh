#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPOSITORY_ROOT="$(cd "${SCRIPT_DIRECTORY}/.." && pwd)"
VERSION_CONFIGURATION="${SCRIPT_DIRECTORY}/taglib-binary-version.env"

# shellcheck source=taglib-binary-version.env
source "${VERSION_CONFIGURATION}"

TAGLIB_REPOSITORY="https://github.com/taglib/taglib.git"
MACOS_DEPLOYMENT_TARGET="13.0"
IOS_DEPLOYMENT_TARGET="16.0"
FRAMEWORK_NAME="TagLibAudioMetadataTagLib"
FRAMEWORK_BUNDLE_IDENTIFIER="com.chrislloyd.taglibaudiometadata.taglib"
OUTPUT_PATH="${REPOSITORY_ROOT}/.build/taglib-binary/${FRAMEWORK_NAME}.xcframework"
ARCHIVE_OUTPUT_PATH="${REPOSITORY_ROOT}/.build/taglib-release/${TAGLIB_BINARY_ASSET_NAME}"
SOURCE_PATH=""
KEEP_WORK_DIRECTORY=0
REPLACE_OUTPUT=0

usage() {
    echo "Usage: $0 [--output PATH] [--archive-output PATH] [--source-dir PATH] [--keep-work-dir] [--replace]"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --output)
            OUTPUT_PATH="$2"
            shift 2
            ;;
        --archive-output)
            ARCHIVE_OUTPUT_PATH="$2"
            shift 2
            ;;
        --source-dir)
            SOURCE_PATH="$2"
            shift 2
            ;;
        --keep-work-dir)
            KEEP_WORK_DIRECTORY=1
            shift
            ;;
        --replace)
            REPLACE_OUTPUT=1
            shift
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

case "${OUTPUT_PATH}" in
    *.xcframework) ;;
    *)
        echo "Output path must end in .xcframework: ${OUTPUT_PATH}" >&2
        exit 2
        ;;
esac

case "${ARCHIVE_OUTPUT_PATH}" in
    *.xcframework.zip) ;;
    *)
        echo "Archive output path must end in .xcframework.zip: ${ARCHIVE_OUTPUT_PATH}" >&2
        exit 2
        ;;
esac

for required_tool in cmake ditto git install_name_tool lipo ninja otool plutil swift unzip vtool xcodebuild xcrun zip; do
    if ! command -v "${required_tool}" >/dev/null 2>&1; then
        echo "Required tool not found: ${required_tool}" >&2
        exit 1
    fi
done

MACOS_SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
IOS_SDK_VERSION="$(xcrun --sdk iphoneos --show-sdk-version)"
IOS_SIMULATOR_SDK_VERSION="$(xcrun --sdk iphonesimulator --show-sdk-version)"

WORK_DIRECTORY="$(mktemp -d "${TMPDIR:-/tmp}/taglib-xcframework.XXXXXX")"

cleanup() {
    if [[ "${KEEP_WORK_DIRECTORY}" -eq 1 ]]; then
        echo "Kept work directory: ${WORK_DIRECTORY}"
        return
    fi

    case "${WORK_DIRECTORY}" in
        "${TMPDIR:-/tmp}"/taglib-xcframework.*)
            rm -rf "${WORK_DIRECTORY}"
            ;;
        *)
            echo "Refusing to remove unexpected work directory: ${WORK_DIRECTORY}" >&2
            ;;
    esac
}
trap cleanup EXIT

if [[ -e "${OUTPUT_PATH}" ]]; then
    if [[ "${REPLACE_OUTPUT}" -ne 1 ]]; then
        echo "Output already exists; pass --replace to replace it: ${OUTPUT_PATH}" >&2
        exit 1
    fi
    rm -rf "${OUTPUT_PATH}"
fi

if [[ -e "${ARCHIVE_OUTPUT_PATH}" ]]; then
    if [[ "${REPLACE_OUTPUT}" -ne 1 ]]; then
        echo "Archive already exists; pass --replace to replace it: ${ARCHIVE_OUTPUT_PATH}" >&2
        exit 1
    fi
    rm -f "${ARCHIVE_OUTPUT_PATH}"
fi

if [[ -z "${SOURCE_PATH}" ]]; then
    SOURCE_PATH="${WORK_DIRECTORY}/taglib"
    GIT_TERMINAL_PROMPT=0 git -c credential.helper= clone \
        --branch "${TAGLIB_TAG}" \
        --depth 1 \
        "${TAGLIB_REPOSITORY}" \
        "${SOURCE_PATH}"
    GIT_TERMINAL_PROMPT=0 git -c credential.helper= \
        -C "${SOURCE_PATH}" submodule update --init --depth 1 3rdparty/utfcpp
else
    SOURCE_PATH="$(cd "${SOURCE_PATH}" && pwd)"
fi

ACTUAL_TAGLIB_COMMIT="$(git -C "${SOURCE_PATH}" rev-parse HEAD)"
ACTUAL_UTF8CPP_COMMIT="$(git -C "${SOURCE_PATH}/3rdparty/utfcpp" rev-parse HEAD)"

if [[ "${ACTUAL_TAGLIB_COMMIT}" != "${TAGLIB_COMMIT}" ]]; then
    echo "TagLib commit mismatch: expected ${TAGLIB_COMMIT}, got ${ACTUAL_TAGLIB_COMMIT}" >&2
    exit 1
fi

if [[ "${ACTUAL_UTF8CPP_COMMIT}" != "${UTF8CPP_COMMIT}" ]]; then
    echo "utf8cpp commit mismatch: expected ${UTF8CPP_COMMIT}, got ${ACTUAL_UTF8CPP_COMMIT}" >&2
    exit 1
fi

if [[ -n "$(git -C "${SOURCE_PATH}" status --porcelain --untracked-files=all)" ]] ||
   [[ -n "$(git -C "${SOURCE_PATH}/3rdparty/utfcpp" status --porcelain --untracked-files=all)" ]]; then
    echo "TagLib source tree is modified; refusing to build" >&2
    exit 1
fi

configure_and_build() {
    local build_name="$1"
    local system_name="$2"
    local sdk_name="$3"
    local deployment_target="$4"
    local architectures="$5"
    local build_directory="${WORK_DIRECTORY}/build-${build_name}"

    local cmake_arguments=(
        -S "${SOURCE_PATH}"
        -B "${build_directory}"
        -G Ninja
        -DCMAKE_BUILD_TYPE=Release
        -DBUILD_FRAMEWORK=ON
        -DBUILD_SHARED_LIBS=ON
        -DBUILD_TESTING=OFF
        -DBUILD_EXAMPLES=OFF
        -DBUILD_BINDINGS=OFF
        -DWITH_ZLIB=ON
        -DVISIBILITY_HIDDEN=ON
        -DCMAKE_OSX_DEPLOYMENT_TARGET="${deployment_target}"
        -DCMAKE_OSX_ARCHITECTURES="${architectures}"
    )

    if [[ -n "${system_name}" ]]; then
        cmake_arguments+=(
            -DCMAKE_SYSTEM_NAME="${system_name}"
            -DCMAKE_OSX_SYSROOT="${sdk_name}"
        )
    fi

    cmake "${cmake_arguments[@]}"
    cmake --build "${build_directory}" --config Release
}

stage_framework() {
    local build_name="$1"
    local platform="$2"
    local deployment_target="$3"
    local sdk_name="$4"
    local supported_platform="$5"
    local sdk_version="$6"
    local staged_framework="${WORK_DIRECTORY}/framework-${build_name}/${FRAMEWORK_NAME}.framework"
    local built_framework="${WORK_DIRECTORY}/build-${build_name}/taglib/tag.framework"
    local content_root="${staged_framework}"
    local info_plist="${staged_framework}/Info.plist"

    if [[ "${platform}" == "macos" ]]; then
        content_root="${staged_framework}/Versions/A"
        info_plist="${content_root}/Resources/Info.plist"
        mkdir -p "${content_root}/Headers" "${content_root}/Modules" "${content_root}/Resources/Licenses"
    else
        mkdir -p "${content_root}/Headers" "${content_root}/Modules" "${content_root}/Resources/Licenses"
    fi

    ditto "${built_framework}/Headers" "${content_root}/Headers"
    cp "${built_framework}/tag" "${content_root}/${FRAMEWORK_NAME}"
    chmod 755 "${content_root}/${FRAMEWORK_NAME}"
    install_name_tool -id "@rpath/${FRAMEWORK_NAME}.framework/${FRAMEWORK_NAME}" "${content_root}/${FRAMEWORK_NAME}"
    cp "${REPOSITORY_ROOT}/ThirdParty/TagLib/COPYING.LGPL" "${content_root}/Resources/Licenses/TagLib-LGPL-2.1.txt"
    cp "${REPOSITORY_ROOT}/ThirdParty/TagLib/COPYING.MPL" "${content_root}/Resources/Licenses/TagLib-MPL-1.1.txt"
    cp "${REPOSITORY_ROOT}/ThirdParty/TagLib/utfcpp-LICENSE" "${content_root}/Resources/Licenses/utfcpp-Boost-1.0.txt"

    printf '%s\n' \
        "framework module ${FRAMEWORK_NAME} {" \
        '  umbrella header "taglib.h"' \
        '  export *' \
        '  module * { export * }' \
        '}' \
        > "${content_root}/Modules/module.modulemap"

    plutil -create xml1 "${info_plist}"
    plutil -insert CFBundleDevelopmentRegion -string English "${info_plist}"
    plutil -insert CFBundleExecutable -string "${FRAMEWORK_NAME}" "${info_plist}"
    plutil -insert CFBundleIdentifier -string "${FRAMEWORK_BUNDLE_IDENTIFIER}" "${info_plist}"
    plutil -insert CFBundleInfoDictionaryVersion -string 6.0 "${info_plist}"
    plutil -insert CFBundleName -string "${FRAMEWORK_NAME}" "${info_plist}"
    plutil -insert CFBundlePackageType -string FMWK "${info_plist}"
    plutil -insert CFBundleShortVersionString -string "${TAGLIB_VERSION}" "${info_plist}"
    plutil -insert CFBundleVersion -string "${TAGLIB_VERSION}" "${info_plist}"
    if [[ "${platform}" == "macos" ]]; then
        plutil -insert LSMinimumSystemVersion -string "${deployment_target}" "${info_plist}"
    else
        plutil -insert MinimumOSVersion -string "${deployment_target}" "${info_plist}"
    fi
    plutil -insert CFBundleSupportedPlatforms -json "[\"${supported_platform}\"]" "${info_plist}"
    plutil -insert DTPlatformName -string "${sdk_name}" "${info_plist}"
    plutil -insert DTSDKName -string "${sdk_name}${sdk_version}" "${info_plist}"

    if [[ "${platform}" == "macos" ]]; then
        ln -s A "${staged_framework}/Versions/Current"
        ln -s Versions/Current/Headers "${staged_framework}/Headers"
        ln -s Versions/Current/Modules "${staged_framework}/Modules"
        ln -s Versions/Current/Resources "${staged_framework}/Resources"
        ln -s "Versions/Current/${FRAMEWORK_NAME}" "${staged_framework}/${FRAMEWORK_NAME}"
    fi

    echo "${staged_framework}"
}

configure_and_build macos "" "" "${MACOS_DEPLOYMENT_TARGET}" "arm64;x86_64"
configure_and_build ios-device iOS iphoneos "${IOS_DEPLOYMENT_TARGET}" "arm64"
configure_and_build ios-simulator iOS iphonesimulator "${IOS_DEPLOYMENT_TARGET}" "arm64;x86_64"

MACOS_FRAMEWORK="$(stage_framework macos macos "${MACOS_DEPLOYMENT_TARGET}" macosx MacOSX "${MACOS_SDK_VERSION}")"
IOS_DEVICE_FRAMEWORK="$(stage_framework ios-device ios "${IOS_DEPLOYMENT_TARGET}" iphoneos iPhoneOS "${IOS_SDK_VERSION}")"
IOS_SIMULATOR_FRAMEWORK="$(stage_framework ios-simulator ios "${IOS_DEPLOYMENT_TARGET}" iphonesimulator iPhoneSimulator "${IOS_SIMULATOR_SDK_VERSION}")"
STAGED_XCFRAMEWORK="${WORK_DIRECTORY}/${FRAMEWORK_NAME}.xcframework"

xcodebuild -create-xcframework \
    -framework "${MACOS_FRAMEWORK}" \
    -framework "${IOS_DEVICE_FRAMEWORK}" \
    -framework "${IOS_SIMULATOR_FRAMEWORK}" \
    -output "${STAGED_XCFRAMEWORK}"

mkdir -p "$(dirname "${OUTPUT_PATH}")"
ditto "${STAGED_XCFRAMEWORK}" "${OUTPUT_PATH}"

echo "Created ${OUTPUT_PATH}"
plutil -lint "${OUTPUT_PATH}/Info.plist"

verify_plist_metadata() {
    local plist_path="$1"
    local minimum_key="$2"
    local minimum_value="$3"
    local supported_platform="$4"
    local sdk_name="$5"
    local sdk_version="$6"

    test "$(plutil -extract "${minimum_key}" raw "${plist_path}")" = "${minimum_value}"
    test "$(plutil -extract CFBundleSupportedPlatforms json -o - "${plist_path}")" = "[\"${supported_platform}\"]"
    test "$(plutil -extract DTPlatformName raw "${plist_path}")" = "${sdk_name}"
    test "$(plutil -extract DTSDKName raw "${plist_path}")" = "${sdk_name}${sdk_version}"
    test "$(plutil -extract CFBundleShortVersionString raw "${plist_path}")" = "${TAGLIB_VERSION}"
    test "$(plutil -extract CFBundleVersion raw "${plist_path}")" = "${TAGLIB_VERSION}"
}

verify_slice() {
    local binary_path="$1"
    local expected_platform="$2"
    local expected_minos="$3"
    shift 3
    local expected_architectures=("$@")
    local expected_architecture_count="${#expected_architectures[@]}"
    local build_versions

    test -f "${binary_path}"
    for expected_architecture in "${expected_architectures[@]}"; do
        lipo "${binary_path}" -verify_arch "${expected_architecture}"
    done
    build_versions="$(vtool -show-build "${binary_path}")"
    test "$(grep -c "platform ${expected_platform}" <<<"${build_versions}" || true)" -eq "${expected_architecture_count}"
    test "$(grep -c "minos ${expected_minos}" <<<"${build_versions}" || true)" -eq "${expected_architecture_count}"
    otool -D "${binary_path}" | grep -F "@rpath/${FRAMEWORK_NAME}.framework/${FRAMEWORK_NAME}"
    if otool -L "${binary_path}" | grep -F '@rpath/TagLib.framework/TagLib'; then
        echo "Generic TagLib install name leaked into ${binary_path}" >&2
        exit 1
    fi
}

MACOS_FRAMEWORK_PATH="${OUTPUT_PATH}/macos-arm64_x86_64/${FRAMEWORK_NAME}.framework"
IOS_DEVICE_FRAMEWORK_PATH="${OUTPUT_PATH}/ios-arm64/${FRAMEWORK_NAME}.framework"
IOS_SIMULATOR_FRAMEWORK_PATH="${OUTPUT_PATH}/ios-arm64_x86_64-simulator/${FRAMEWORK_NAME}.framework"
test -f "${MACOS_FRAMEWORK_PATH}/Versions/A/Resources/Info.plist"
test -L "${MACOS_FRAMEWORK_PATH}/Versions/Current"
test -L "${MACOS_FRAMEWORK_PATH}/${FRAMEWORK_NAME}"
test "$(plutil -extract CFBundleIdentifier raw "${MACOS_FRAMEWORK_PATH}/Versions/A/Resources/Info.plist")" = "${FRAMEWORK_BUNDLE_IDENTIFIER}"
test "$(plutil -extract CFBundleIdentifier raw "${IOS_DEVICE_FRAMEWORK_PATH}/Info.plist")" = "${FRAMEWORK_BUNDLE_IDENTIFIER}"
test "$(plutil -extract CFBundleIdentifier raw "${IOS_SIMULATOR_FRAMEWORK_PATH}/Info.plist")" = "${FRAMEWORK_BUNDLE_IDENTIFIER}"
verify_plist_metadata "${MACOS_FRAMEWORK_PATH}/Versions/A/Resources/Info.plist" LSMinimumSystemVersion "${MACOS_DEPLOYMENT_TARGET}" MacOSX macosx "${MACOS_SDK_VERSION}"
verify_plist_metadata "${IOS_DEVICE_FRAMEWORK_PATH}/Info.plist" MinimumOSVersion "${IOS_DEPLOYMENT_TARGET}" iPhoneOS iphoneos "${IOS_SDK_VERSION}"
verify_plist_metadata "${IOS_SIMULATOR_FRAMEWORK_PATH}/Info.plist" MinimumOSVersion "${IOS_DEPLOYMENT_TARGET}" iPhoneSimulator iphonesimulator "${IOS_SIMULATOR_SDK_VERSION}"
grep -F "framework module ${FRAMEWORK_NAME}" "${MACOS_FRAMEWORK_PATH}/Versions/A/Modules/module.modulemap"
grep -F '#define TAGLIB_MAJOR_VERSION 2' "${MACOS_FRAMEWORK_PATH}/Versions/A/Headers/taglib.h"
grep -F '#define TAGLIB_MINOR_VERSION 3' "${MACOS_FRAMEWORK_PATH}/Versions/A/Headers/taglib.h"
grep -F '#define TAGLIB_PATCH_VERSION 1' "${MACOS_FRAMEWORK_PATH}/Versions/A/Headers/taglib.h"
test -z "$(find "${OUTPUT_PATH}" -type d -name 'TagLib.framework' -print -quit)"
verify_slice "${MACOS_FRAMEWORK_PATH}/Versions/A/${FRAMEWORK_NAME}" MACOS "${MACOS_DEPLOYMENT_TARGET}" arm64 x86_64
verify_slice "${IOS_DEVICE_FRAMEWORK_PATH}/${FRAMEWORK_NAME}" IOS "${IOS_DEPLOYMENT_TARGET}" arm64
verify_slice "${IOS_SIMULATOR_FRAMEWORK_PATH}/${FRAMEWORK_NAME}" IOSSIMULATOR "${IOS_DEPLOYMENT_TARGET}" arm64 x86_64

for framework_path in "${MACOS_FRAMEWORK_PATH}" "${IOS_DEVICE_FRAMEWORK_PATH}" "${IOS_SIMULATOR_FRAMEWORK_PATH}"; do
    resource_root="${framework_path}/Resources"
    if [[ "${framework_path}" == "${MACOS_FRAMEWORK_PATH}" ]]; then
        resource_root="${framework_path}/Versions/A/Resources"
    fi
    test -f "${resource_root}/Licenses/TagLib-LGPL-2.1.txt"
    test -f "${resource_root}/Licenses/TagLib-MPL-1.1.txt"
    test -f "${resource_root}/Licenses/utfcpp-Boost-1.0.txt"
done

mkdir -p "$(dirname "${ARCHIVE_OUTPUT_PATH}")"
(
    cd "$(dirname "${OUTPUT_PATH}")"
    zip -qry -y "${ARCHIVE_OUTPUT_PATH}" "$(basename "${OUTPUT_PATH}")"
)
unzip -tq "${ARCHIVE_OUTPUT_PATH}"
unzip -l "${ARCHIVE_OUTPUT_PATH}" | grep -F 'Licenses/TagLib-LGPL-2.1.txt'
unzip -l "${ARCHIVE_OUTPUT_PATH}" | grep -F 'Licenses/TagLib-MPL-1.1.txt'
unzip -l "${ARCHIVE_OUTPUT_PATH}" | grep -F 'Licenses/utfcpp-Boost-1.0.txt'

ARCHIVE_CHECKSUM="$(swift package compute-checksum "${ARCHIVE_OUTPUT_PATH}")"
echo "Created ${ARCHIVE_OUTPUT_PATH}"
echo "Release tag: ${TAGLIB_BINARY_RELEASE_TAG}"
echo "SwiftPM checksum: ${ARCHIVE_CHECKSUM}"
