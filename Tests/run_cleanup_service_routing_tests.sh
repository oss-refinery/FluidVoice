#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
task_developer_dir="${DEVELOPER_DIR:-$(xcode-select -p)}"
test -d "$task_developer_dir/Platforms/MacOSX.platform"
export DEVELOPER_DIR="$task_developer_dir"
task_test_dir=$(mktemp -d /tmp/fluidvoice-cleanup-routing.XXXXXX)
trap 'rm -rf "$task_test_dir"' EXIT
# Compile the real cleanup routing code without the app or the Fluid Intelligence package:
# only the pure DictationProviderRoute struct from DictationPostProcessingService.swift,
# the real gate and default-provider resolvers, and test doubles for SettingsStore.
python3 - "$task_test_dir/DictationProviderRoute.swift" <<'PY'
import pathlib, sys
lines = pathlib.Path('Sources/Fluid/Services/DictationPostProcessingService.swift').read_text().split('\n')
start = next(index for index, line in enumerate(lines) if line.startswith('struct DictationProviderRoute'))
end = next(index for index, line in enumerate(lines) if line.startswith('@MainActor'))
pathlib.Path(sys.argv[1]).write_text('\n'.join(lines[start:end]))
PY
xcrun swiftc -parse-as-library \
    "$task_test_dir/DictationProviderRoute.swift" \
    Sources/Fluid/Services/DictationAIPostProcessingGate.swift \
    Sources/Fluid/UI/AISettings/DictationDefaultProvider.swift \
    Tests/CleanupServiceRoutingTests.swift \
    -o "$task_test_dir/tests"
"$task_test_dir/tests"