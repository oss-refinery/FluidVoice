#!/bin/sh
# Tests for install.sh's build fallback and error paths.
# Runs the real installer with a stub build.sh so no Xcode build is needed.
set -eu
cd "$(dirname "$0")/.."

task_test_dir=$(mktemp -d /tmp/fluidvoice-installer-tests.XXXXXX)
trap 'rm -rf "$task_test_dir"' EXIT

# Copy the installer into a fake project directory with stub scripts.
task_project="$task_test_dir/project"
mkdir -p "$task_project/scripts"
cp install.sh "$task_project/install.sh"
cp build.sh "$task_project/build.sh"

task_make_app() {
    # $1: app bundle name, $2: bundle identifier
    task_app="$task_project/DerivedData/Build/Products/Debug/$1"
    mkdir -p "$task_app/Contents/MacOS"
    cat > "$task_app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>FluidVoiceMod</string>
    <key>CFBundleIdentifier</key>
    <string>$2</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
</dict>
</plist>
PLIST
    printf '#!/bin/sh\n' > "$task_app/Contents/MacOS/FluidVoiceMod"
    chmod +x "$task_app/Contents/MacOS/FluidVoiceMod"
}

task_write_build_stub() {
    # Writes a build.sh stub that records its profile and creates an app.
    cat > "$task_project/build.sh" <<'STUB'
#!/bin/bash
set -euo pipefail
printf '%s\n' "${1:-public}" >> "$BUILD_LOG"
app="${FLUIDVOICE_DERIVED_DATA_PATH}/Build/Products/Debug/FluidVoiceMod Debug.app"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>FluidVoiceMod</string>
    <key>CFBundleIdentifier</key>
    <string>com.FluidApp.fork.debug</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
</dict>
</plist>
PLIST
printf '#!/bin/sh\n' > "$app/Contents/MacOS/FluidVoiceMod"
chmod +x "$app/Contents/MacOS/FluidVoiceMod"
STUB
    chmod +x "$task_project/build.sh"
}

task_fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

task_run_installer() {
    # Runs the installer in the fake project; $1 is the expected exit status.
    # Remaining arguments are extra environment assignments (ENV=...) or --
    # marks that everything after is installer arguments.
    task_expected_status="$1"
    shift
    task_extra_env=()
    task_installer_args=()
    task_seen_args=0
    for task_arg in "$@"; do
        if [ "$task_seen_args" = "1" ]; then
            task_installer_args+=("$task_arg")
        elif [ "$task_arg" = "--" ]; then
            task_seen_args=1
        else
            task_extra_env+=("$task_arg")
        fi
    done
    set +e
    env \
        FLUIDVOICE_INSTALL_DIR="$task_test_dir/installed" \
        BUILD_LOG="$task_test_dir/build.log" \
        ${task_extra_env+"${task_extra_env[@]}"} \
        "$task_project/install.sh" ${task_installer_args+"${task_installer_args[@]}"} > "$task_test_dir/run.log" 2>&1
    task_status=$?
    set -e
    if [ "$task_status" != "$task_expected_status" ]; then
        cat "$task_test_dir/run.log" >&2
        task_fail "installer exited $task_status, expected $task_expected_status"
    fi
}

task_run_installer_with_stub_build() {
    # $1: expected exit status; $2: fake "security" identity mode (present|absent)
    task_write_build_stub
    rm -f "$task_test_dir/build.log"
    task_run_installer "$1" \
        PATH="$task_test_dir/bin:$PATH" \
        FLUIDVOICE_TEST_IDENTITY="$2"
}

export FLUIDVOICE_DERIVED_DATA_PATH="$task_project/DerivedData"

# Stub `security` so the identity check does not depend on this machine's keychain.
mkdir -p "$task_test_dir/bin"
cat > "$task_test_dir/bin/security" <<'STUB'
#!/bin/sh
case "${FLUIDVOICE_TEST_IDENTITY:-}" in
    present) printf '  1 ABCDEF0123456789012345678901234567890123 "Apple Development: Test Team (XYZ1234567)"\n      1 valid identities found\n' ;;
    *) printf '  0 valid identities found\n' ;;
esac
STUB
chmod +x "$task_test_dir/bin/security"

# 1. No signing identity: the installer falls back to an unsigned build.
task_run_installer_with_stub_build 0 absent
grep -q '^unsigned$' "$task_test_dir/build.log" || task_fail "unsigned fallback did not run"

# 2. Signing identity present: the installer uses the default signed build.
task_run_installer_with_stub_build 0 present
grep -q '^public$' "$task_test_dir/build.log" || task_fail "signed build path did not run"

# 3. BUILD_PROFILE wins over the identity check.
task_run_installer_with_stub_build 0 present
rm -f "$task_test_dir/build.log"
task_run_installer 0 PATH="$task_test_dir/bin:$PATH" BUILD_PROFILE=unsigned
grep -q '^unsigned$' "$task_test_dir/build.log" || task_fail "BUILD_PROFILE was ignored"

# 4. --skip-build without a built app fails before building.
rm -rf "$task_project/DerivedData"
rm -f "$task_test_dir/build.log"
task_run_installer 2 PATH="$task_test_dir/bin:$PATH" -- --skip-build
[ ! -e "$task_test_dir/build.log" ] || task_fail "--skip-build should not build"
grep -q 'No built app found' "$task_test_dir/run.log" || task_fail "--skip-build gave no clear error"

# 5. --help prints usage and exits 0.
task_run_installer 0 PATH="$task_test_dir/bin:$PATH" -- --help
grep -q 'FLUIDVOICE_INSTALL_DIR' "$task_test_dir/run.log" || task_fail "--help did not print usage"

# 6. Unknown option exits 64.
task_run_installer 64 PATH="$task_test_dir/bin:$PATH" -- --bogus

# 7. The original bundle identifier is refused.
task_make_app "FluidVoice Debug.app" "com.FluidApp.app.debug"
task_run_installer 3 PATH="$task_test_dir/bin:$PATH" -- --app "$task_project/DerivedData/Build/Products/Debug/FluidVoice Debug.app"
grep -q 'Refusing to install' "$task_test_dir/run.log" || task_fail "original identifier was not refused"

# 8. A non-.app path is refused.
mkdir -p "$task_test_dir/notanapp"
task_run_installer 2 PATH="$task_test_dir/bin:$PATH" -- --app "$task_test_dir/notanapp"

printf 'PASS: installer build fallback and error paths\n'