"""Fail when source files grew past the project's line limit.

The project keeps every source file at or below a line limit (1000 by
default, `alm file-size-settings`): tests do not count, generated files,
lock files, vendored upstream code and data files are not sources.
Source files that already exceed the limit are baselined in
`Tests/file_size_baseline.txt`; those may only shrink, never grow.
Files missing from the baseline may never exceed the limit.

Run with `sh Tests/run_file_size_checks.sh`, which also runs
`Tests/file_size_check_tests.py`. See `alm guide file-size` for the rules.
"""

import os
import sys

LIMIT_LINE = "limit: 1000"

SOURCE_EXTENSIONS = {
    ".swift", ".c", ".cc", ".cpp", ".h", ".hpp", ".m", ".mm",
    ".metal", ".py", ".sh", ".bash", ".zsh", ".js", ".mjs",
}
EXCLUDED_TOP_LEVEL = {"Vendor", "Tests", ".github"}
EXCLUDED_BASENAMES = {"Package.resolved"}


def is_test_path(path: str) -> bool:
    parts = path.split("/")
    if parts[0] == "Tests" or any(part in ("Tests", "Fixtures") for part in parts):
        return True
    name = parts[-1].lower()
    return "test" in name or "spec" in name or "mock" in name \
        or "stub" in name or "double" in name or "fixture" in name


def is_source_path(path: str) -> bool:
    if path in EXCLUDED_BASENAMES or not path.endswith(tuple(SOURCE_EXTENSIONS)):
        return False
    if path.split("/")[0] in EXCLUDED_TOP_LEVEL:
        return False
    return not is_test_path(path)


def read_limit(baseline_path: str) -> int:
    with open(baseline_path, encoding="utf-8") as handle:
        for line in handle:
            if line.startswith("limit:"):
                return int(line.split()[1])
    raise ValueError(f"{baseline_path} does not start with a '{LIMIT_LINE}' line")


def read_baseline(baseline_path: str) -> dict:
    baseline = {}
    with open(baseline_path, encoding="utf-8") as handle:
        for line in handle:
            line = line.strip()
            if not line or line.startswith("limit:"):
                continue
            path, _, lines = line.rpartition(" ")
            baseline[path] = int(lines)
    return baseline


def count_lines(path: str) -> int:
    with open(path, "rb") as handle:
        return sum(1 for _ in handle)


def tracked_files(repo_root: str) -> list:
    import subprocess
    output = subprocess.run(
        ["git", "ls-files", "-z"],
        cwd=repo_root, capture_output=True, check=True,
    ).stdout
    return sorted(os.fsdecode(raw) for raw in output.split(b"\0") if raw)


def violations(repo_root: str, limit: int, baseline: dict) -> list:
    """Return one message per file that grew or passed the limit."""
    messages = []
    for path in tracked_files(repo_root):
        if not is_source_path(path):
            continue
        lines = count_lines(os.path.join(repo_root, path))
        if path in baseline:
            if lines > baseline[path]:
                messages.append(
                    f"{path}: {lines} lines, but its baseline allows at most "
                    f"{baseline[path]} (baselined files may only shrink; "
                    f"see 'alm guide file-size')")
        elif lines > limit:
            messages.append(
                f"{path}: {lines} lines, over the limit of {limit} "
                f"(new source files must stay at or below the limit; "
                f"see 'alm guide file-size')")
    return messages


def main(argv: list) -> int:
    repo_root = argv[1] if len(argv) > 1 else os.path.dirname(
        os.path.dirname(os.path.abspath(__file__)))
    baseline_path = os.path.join(repo_root, "Tests", "file_size_baseline.txt")
    try:
        limit = read_limit(baseline_path)
        baseline = read_baseline(baseline_path)
        messages = violations(repo_root, limit, baseline)
    except (OSError, ValueError) as error:
        print(f"file-size check could not run: {error}", file=sys.stderr)
        return 2
    if messages:
        print("Source files grew past the project's line limit:", file=sys.stderr)
        for message in messages:
            print(f"  {message}", file=sys.stderr)
        return 1
    print(f"PASS: source file sizes within the limit of {limit} lines")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))