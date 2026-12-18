#!/bin/bash
# Standalone regression tests for install.sh (the user-level installer).
# No build, no signing, no real ~/Applications: every test installs a fake
# bundle into a temporary HOME.
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_dir="$(cd "${script_dir}/.." && pwd)"
installer="${repo_dir}/install.sh"

tests_run=0
failures=0

fail_case() {
    failures=$((failures + 1))
    printf 'FAIL: %s\n' "$1" >&2
}

pass_case() {
    tests_run=$((tests_run + 1))
    printf 'ok: %s\n' "$1"
}

# make_fake_app <path> <bundle id> <version> <executable name>
make_fake_app() {
    local app_path="$1" bundle_id="$2" version="$3" executable="$4"
    rm -rf "${app_path}"
    mkdir -p "${app_path}/Contents/MacOS"
    cat > "${app_path}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>${executable}</string>
    <key>CFBundleIdentifier</key>
    <string>${bundle_id}</string>
    <key>CFBundleName</key>
    <string>${executable}</string>
    <key>CFBundleShortVersionString</key>
    <string>${version}</string>
</dict>
</plist>
PLIST
    cat > "${app_path}/Contents/MacOS/${executable}" <<'RUNNER'
#!/bin/sh
exit 0
RUNNER
    chmod +x "${app_path}/Contents/MacOS/${executable}"
}

expect_failure() {
    local description="$1" expected_code="$2"
    shift 2
    local output code=0
    output="$("$@" 2>&1)" || code=$?
    if [ "${code}" != "${expected_code}" ]; then
        fail_case "${description} (expected exit ${expected_code}, got ${code}; output: ${output})"
        return
    fi
    pass_case "${description}"
}

run_installer() {
    env -i PATH="${PATH}" HOME="${TEST_HOME}" "${installer}" "$@"
}

TEST_HOME="$(mktemp -d "${TMPDIR:-/tmp}/fluidvoice-installer-home.XXXXXX")"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/fluidvoice-installer-work.XXXXXX")"
trap 'rm -rf "${TEST_HOME}" "${WORK_DIR}"' EXIT

FORK_ID="com.FluidApp.fork.debug"
APP_NAME="FV Installer Test.app"

# 1. First install lands in ~/Applications and reports the version.
make_fake_app "${WORK_DIR}/src1/${APP_NAME}" "${FORK_ID}" "1.0.0" "fv-installer-test"
printf 'stale payload from the previous build' > "${WORK_DIR}/src1/${APP_NAME}/Contents/MacOS/obsolete-file"
output="$(run_installer --app "${WORK_DIR}/src1/${APP_NAME}")"
if [ -d "${TEST_HOME}/Applications/${APP_NAME}" ] \
    && grep -q "1.0.0" <<<"${output}" \
    && grep -q "${FORK_ID}" <<<"${output}"; then
    pass_case "first install copies the app into ~/Applications"
else
    fail_case "first install copies the app into ~/Applications (output: ${output})"
fi

# 2. Reinstalling replaces the old copy completely, with no leftovers.
make_fake_app "${WORK_DIR}/src2/${APP_NAME}" "${FORK_ID}" "2.0.0" "fv-installer-test"
run_installer --app "${WORK_DIR}/src2/${APP_NAME}" >/dev/null
leftovers="$(ls "${TEST_HOME}/Applications")"
installed_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${TEST_HOME}/Applications/${APP_NAME}/Contents/Info.plist")"
if [ "${installed_version}" = "2.0.0" ] \
    && [ ! -e "${TEST_HOME}/Applications/${APP_NAME}/Contents/MacOS/obsolete-file" ] \
    && [ "${leftovers}" = "${APP_NAME}" ]; then
    pass_case "upgrade replaces the old copy with no leftovers"
else
    fail_case "upgrade replaces the old copy (version=${installed_version}, leftovers=${leftovers})"
fi

# 3. Settings in ~/Library survive an upgrade untouched.
settings_file="${TEST_HOME}/Library/Preferences/${FORK_ID}.plist"
mkdir -p "${TEST_HOME}/Library/Preferences"
printf 'user-settings' > "${settings_file}"
run_installer --app "${WORK_DIR}/src1/${APP_NAME}" >/dev/null
if [ "$(cat "${settings_file}")" = "user-settings" ]; then
    pass_case "user settings in ~/Library are untouched by reinstall"
else
    fail_case "user settings in ~/Library are untouched by reinstall"
fi

# 4. --uninstall removes the app but keeps the settings.
run_installer --uninstall --app "${WORK_DIR}/src1/${APP_NAME}" >/dev/null
if [ ! -e "${TEST_HOME}/Applications/${APP_NAME}" ] \
    && [ "$(cat "${settings_file}")" = "user-settings" ]; then
    pass_case "--uninstall removes the app and keeps settings"
else
    fail_case "--uninstall removes the app and keeps settings"
fi

# 5. Uninstalling when nothing is installed is a no-op, not an error.
output="$(run_installer --uninstall)"
if grep -q "not installed" <<<"${output}"; then
    pass_case "--uninstall with nothing installed reports and succeeds"
else
    fail_case "--uninstall with nothing installed reports and succeeds (output: ${output})"
fi

# 6. FLUIDVOICE_INSTALL_DIR redirects the destination.
make_fake_app "${WORK_DIR}/src3/${APP_NAME}" "${FORK_ID}" "3.0.0" "fv-installer-test"
custom_dir="${WORK_DIR}/custom-apps"
output="$(env -i PATH="${PATH}" HOME="${TEST_HOME}" FLUIDVOICE_INSTALL_DIR="${custom_dir}" "${installer}" --app "${WORK_DIR}/src3/${APP_NAME}")"
if [ -d "${custom_dir}/${APP_NAME}" ] && grep -q "${custom_dir}" <<<"${output}"; then
    pass_case "FLUIDVOICE_INSTALL_DIR redirects the install destination"
else
    fail_case "FLUIDVOICE_INSTALL_DIR redirects the install destination (output: ${output})"
fi

# 7. The original FluidVoice identifiers are refused (coexistence guard).
make_fake_app "${WORK_DIR}/original/FluidVoice.app" "com.FluidApp.app" "1.0.0" "FluidVoice"
expect_failure "original bundle identifier is refused" 3 \
    env -i PATH="${PATH}" HOME="${TEST_HOME}" "${installer}" --app "${WORK_DIR}/original/FluidVoice.app"

# 8. Invalid sources are refused before anything is installed.
make_fake_app "${WORK_DIR}/notanapp/FluidVoiceTool" "${FORK_ID}" "1.0.0" "FluidVoiceTool"
expect_failure "non-.app source is refused" 2 \
    env -i PATH="${PATH}" HOME="${TEST_HOME}" "${installer}" --app "${WORK_DIR}/notanapp/FluidVoiceTool"

rm -rf "${WORK_DIR}/noinfo"
mkdir -p "${WORK_DIR}/noinfo/FV Installer Test.app/Contents/MacOS"
touch "${WORK_DIR}/noinfo/FV Installer Test.app/Contents/MacOS/fv-installer-test"
expect_failure "source without Info.plist is refused" 2 \
    env -i PATH="${PATH}" HOME="${TEST_HOME}" "${installer}" --app "${WORK_DIR}/noinfo/FV Installer Test.app"

ln -s "${WORK_DIR}/src1" "${WORK_DIR}/linked.app"
expect_failure "symlinked source is refused" 2 \
    env -i PATH="${PATH}" HOME="${TEST_HOME}" "${installer}" --app "${WORK_DIR}/linked.app"

# 9. A non-app directory at the destination is never replaced.
obstacle="${TEST_HOME}/Applications/${APP_NAME}"
mkdir -p "${obstacle}"
printf 'precious data' > "${obstacle}/keep-me"
expect_failure "non-bundle directory at the destination is not replaced" 4 \
    env -i PATH="${PATH}" HOME="${TEST_HOME}" "${installer}" --app "${WORK_DIR}/src3/${APP_NAME}"
if [ "$(cat "${obstacle}/keep-me")" = "precious data" ]; then
    pass_case "obstacle content is left alone"
else
    fail_case "obstacle content is left alone"
fi

# 10. Installing twice in a row is idempotent.
rm -rf "${obstacle}"
run_installer --app "${WORK_DIR}/src3/${APP_NAME}" >/dev/null
before="$(cd "${TEST_HOME}/Applications" && find . -type f | LC_ALL=C sort | shasum)"
run_installer --app "${WORK_DIR}/src3/${APP_NAME}" >/dev/null
after="$(cd "${TEST_HOME}/Applications" && find . -type f | LC_ALL=C sort | shasum)"
if [ "${before}" = "${after}" ]; then
    pass_case "installing the same build twice is idempotent"
else
    fail_case "installing the same build twice is idempotent"
fi

# 11. Paths with spaces work end to end (already exercised above; assert the bundle runs).
"${TEST_HOME}/Applications/${APP_NAME}/Contents/MacOS/fv-installer-test"
pass_case "installed executable runs"

# 12. The default build path and messages name the fork app FluidVoiceMod.
make_fake_app "${WORK_DIR}/src4/FluidVoiceMod Debug.app" "${FORK_ID}" "4.0.0" "fv-mod-test"
output="$(run_installer --app "${WORK_DIR}/src4/FluidVoiceMod Debug.app")"
if [ -d "${TEST_HOME}/Applications/FluidVoiceMod Debug.app" ] \
    && grep -q "Installed FluidVoiceMod" <<<"${output}"; then
    pass_case "the fork app bundle installs under the Mod name and is reported as FluidVoiceMod"
else
    fail_case "the fork app bundle installs under the Mod name and is reported as FluidVoiceMod (output: ${output})"
fi
if grep -q 'FluidVoiceMod Debug.app' "${repo_dir}/install.sh"; then
    pass_case "the installer defaults to the FluidVoiceMod Debug build product"
else
    fail_case "the installer defaults to the FluidVoiceMod Debug build product"
fi

printf '\n%d tests run, %d failed\n' "${tests_run}" "${failures}"
if [ "${failures}" -gt 0 ]; then
    exit 1
fi