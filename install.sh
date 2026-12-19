#!/bin/bash
# FluidVoice user-level installer.
#
# Installs the app into the current user's Applications folder
# (~/Applications by default) without administrator privileges or a system
# install. Running it again replaces the previous copy in place and keeps
# your settings, which live in ~/Library and are never touched by the
# installer.
#
# Usage:
#   ./install.sh                 # build the app, then install it
#   ./install.sh --skip-build    # install the already-built app
#   ./install.sh --app <path>    # install a specific .app bundle
#   ./install.sh --uninstall     # remove the installed copy
#   ./install.sh --force         # replace even while the app is running
#
# Environment:
#   FLUIDVOICE_INSTALL_DIR      install destination (default: ~/Applications)
#   FLUIDVOICE_DERIVED_DATA_PATH  build output directory (default: ./DerivedData)
#   BUILD_PROFILE                passed on to build.sh (public, unsigned, ...)
#
# When BUILD_PROFILE is unset and no Apple Development signing identity
# exists, the build falls back to an unsigned build automatically.

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
DERIVED_DATA_PATH="${FLUIDVOICE_DERIVED_DATA_PATH:-${PROJECT_DIR}/DerivedData}"
DEFAULT_APP_PATH="${DERIVED_DATA_PATH}/Build/Products/Debug/FluidVoiceMod Debug.app"

# The original FluidVoice app owns these identifiers; this fork installs under
# its own identifiers (com.FluidApp.fork*) so both can coexist on one Mac.
ORIGINAL_BUNDLE_IDS=("com.FluidApp.app" "com.FluidApp.app.debug")

usage() {
    sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'
}

fail() {
    printf '%s\n' "$1" >&2
    exit "${2:-1}"
}

plist_value() {
    local key="$1" app_path="$2"
    /usr/libexec/PlistBuddy -c "Print :${key}" "${app_path}/Contents/Info.plist" 2>/dev/null || true
}

validate_source_app() {
    local app_path="$1"
    if [ ! -d "${app_path}" ] || [ -L "${app_path}" ]; then
        fail "The app bundle does not exist or is a symlink: ${app_path}" 2
    fi
    case "${app_path}" in
        *.app) ;;
        *) fail "Not an app bundle (name must end in .app): ${app_path}" 2 ;;
    esac
    if [ ! -f "${app_path}/Contents/Info.plist" ]; then
        fail "The app bundle has no Contents/Info.plist: ${app_path}" 2
    fi
    local executable
    executable="$(plist_value CFBundleExecutable "${app_path}")"
    if [ -z "${executable}" ] || [ ! -x "${app_path}/Contents/MacOS/${executable}" ]; then
        fail "The app bundle has no executable at Contents/MacOS/${executable:-<unset>}." 2
    fi
    local bundle_id
    bundle_id="$(plist_value CFBundleIdentifier "${app_path}")"
    local original_id
    for original_id in "${ORIGINAL_BUNDLE_IDS[@]}"; do
        if [ "${bundle_id}" = "${original_id}" ]; then
            fail "Refusing to install ${app_path}: it uses the original FluidVoice bundle identifier (${original_id}). Install the fork build, which uses its own identifier so both apps can coexist." 3
        fi
    done
}

app_is_running() {
    local app_path="$1"
    local executable
    executable="$(plist_value CFBundleExecutable "${app_path}")"
    [ -n "${executable}" ] || return 1
    pgrep -x "${executable}" >/dev/null 2>&1
}

install_app() {
    local app_path="$1"
    local install_dir="${FLUIDVOICE_INSTALL_DIR:-"${HOME}/Applications"}"
    local target="${install_dir}/$(basename "${app_path}")"

    if [ "$(cd "$(dirname "${app_path}")" && pwd)/$(basename "${app_path}")" = "${target}" ]; then
        printf 'The app is already installed at %s\n' "${target}"
        return 0
    fi

    if [ -e "${target}" ] || [ -L "${target}" ]; then
        if [ ! -L "${target}" ] && [ ! -d "${target}/Contents" ]; then
            fail "Refusing to replace ${target}: it exists but is not an app bundle. Remove or move it first, then run the installer again." 4
        fi
    fi

    if app_is_running "${app_path}"; then
        fail "FluidVoiceMod appears to be running. Quit it first, or rerun with --force to replace it anyway." 5
    fi

    mkdir -p "${install_dir}"

    local backup="${target}.old-$$"
    if [ -e "${target}" ] || [ -L "${target}" ]; then
        mv "${target}" "${backup}"
    fi
    if ! ditto "${app_path}" "${target}"; then
        rm -f "${backup}" 2>/dev/null || true
        if [ -d "${backup}" ]; then
            mv "${backup}" "${target}"
        fi
        fail "Copying the app to ${install_dir} failed; the previous copy was kept." 6
    fi
    rm -rf "${backup}"

    local lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    if [ -x "${lsregister}" ]; then
        "${lsregister}" -f "${target}" >/dev/null 2>&1 || true
    fi

    local version bundle_id
    version="$(plist_value CFBundleShortVersionString "${app_path}")"
    bundle_id="$(plist_value CFBundleIdentifier "${app_path}")"
    printf 'Installed FluidVoiceMod %s (%s) to %s\n' "${version:-unknown version}" "${bundle_id:-unknown identifier}" "${target}"
    printf 'No administrator password was needed; this is your user Applications folder.\n'
    printf 'Your settings in ~/Library are untouched, so upgrades keep them.\n'
}

uninstall_app() {
    local app_name="$1"
    local install_dir="${FLUIDVOICE_INSTALL_DIR:-"${HOME}/Applications"}"
    local target="${install_dir}/${app_name}"
    if [ ! -d "${target}" ]; then
        printf 'FluidVoiceMod is not installed at %s\n' "${target}"
        return 0
    fi
    if app_is_running "${target}"; then
        fail "FluidVoiceMod appears to be running. Quit it first, or rerun with --force." 5
    fi
    rm -rf "${target}"
    printf 'Removed %s\n' "${target}"
    printf 'Your settings in ~/Library were kept; remove them yourself if you want a clean uninstall.\n'
}

has_signing_identity() {
    security find-identity -v -p codesigning 2>/dev/null | grep -q '"Apple Development:'
}

# The stable self-signed identity build.sh falls back to when no valid Apple
# Development certificate exists; keeping its grants across rebuilds is the
# point, so its presence also selects the signed build path.
has_stable_signing_identity() {
    local name="${FLUIDVOICE_STABLE_SIGNING_IDENTITY:-FluidVoiceMod Debug}"
    security find-identity -v -p codesigning 2>/dev/null | grep -q "\"${name}\""
}

build_app() {
    if [ -n "${BUILD_PROFILE:-}" ]; then
        "${PROJECT_DIR}/build.sh" "${BUILD_PROFILE}"
        return $?
    fi
    if has_signing_identity || has_stable_signing_identity; then
        "${PROJECT_DIR}/build.sh"
        return $?
    fi
    printf 'No Apple Development signing identity was found; building unsigned.\n' >&2
    printf 'Accessibility, Screen Recording, and microphone permissions may need to be granted again after rebuilding.\n' >&2
    "${PROJECT_DIR}/build.sh" unsigned
}

resolve_source_app() {
    local skip_build="${1:-0}"
    if [ "${skip_build}" = "1" ]; then
        if [ ! -d "${DEFAULT_APP_PATH}" ]; then
            fail "No built app found at ${DEFAULT_APP_PATH}. Run ./install.sh without --skip-build first." 2
        fi
        printf '%s\n' "${DEFAULT_APP_PATH}"
        return 0
    fi
    if [ ! -x "${PROJECT_DIR}/build.sh" ]; then
        fail "build.sh is missing, so the app cannot be built here. Pass --app <path> to install an existing bundle." 2
    fi
    build_app
    if [ ! -d "${DEFAULT_APP_PATH}" ]; then
        fail "The build finished but the app is missing: ${DEFAULT_APP_PATH}" 2
    fi
    printf '%s\n' "${DEFAULT_APP_PATH}"
}

app_name=""
source_app=""
mode="install"
skip_build=0
force=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --app)
            [ "$#" -ge 2 ] || { usage >&2; exit 64; }
            source_app="$2"
            shift 2
            ;;
        --skip-build)
            skip_build=1
            shift
            ;;
        --uninstall)
            mode="uninstall"
            shift
            ;;
        --force)
            force=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            usage >&2
            fail "Unknown option: $1" 64
            ;;
    esac
done

if [ "${force}" = "1" ]; then
    app_is_running() { return 1; }
fi

if [ "${mode}" = "uninstall" ]; then
    uninstall_name="FluidVoiceMod Debug.app"
    if [ -n "${source_app}" ]; then
        uninstall_name="$(basename "${source_app}")"
    fi
    uninstall_app "${uninstall_name}"
    exit 0
fi

if [ -z "${source_app}" ]; then
    source_app="$(resolve_source_app "${skip_build}")"
fi

validate_source_app "${source_app}"
install_app "${source_app}"