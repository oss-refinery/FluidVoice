#!/bin/sh
# File-size gate: source files may never grow past the project's line limit
# (Tests/file_size_baseline.txt). Run inside Tests/file_size_check_tests.py,
# which also exercises the check on a fake repository, then run the check
# itself on this repository. Needs no Xcode build and no signing.
set -eu
cd "$(dirname "$0")/.."
task_test_dir=$(mktemp -d /tmp/fluidvoice-file-size.XXXXXX)
trap 'rm -rf "$task_test_dir"' EXIT
python3 Tests/file_size_check_tests.py
python3 Tests/file_size_check.py