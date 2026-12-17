"""Tests for Tests/file_size_check.py in a temporary repository.

Builds a fake repo with git, exercises the grow / shrink / new-file /
test-file / vendored-file cases, and checks the runner script's exit codes.
"""

import os
import shutil
import subprocess
import sys
import tempfile

TESTS_DIR = os.path.dirname(os.path.abspath(__file__))
CHECK_SCRIPT = os.path.join(TESTS_DIR, "file_size_check.py")

failures = 0
checks_run = 0


def check(label, condition, detail=""):
    global checks_run, failures
    checks_run += 1
    if condition:
        print(f"ok: {label}")
    else:
        failures += 1
        print(f"FAIL: {label} {detail}".rstrip())


def make_repo(tmp_root):
    """Create a git repository with the checker, a baseline and fake sources."""
    repo = os.path.join(tmp_root, "repo")
    os.makedirs(os.path.join(repo, "Sources"))
    os.makedirs(os.path.join(repo, "Tests"))
    subprocess.run(["git", "init", "-q", repo], check=True)
    shutil.copy(CHECK_SCRIPT, os.path.join(repo, "Tests", "file_size_check.py"))
    return repo


def write(repo, relative, lines):
    path = os.path.join(repo, relative)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write("\n".join(f"// line {index}" for index in range(lines)) + "\n")


def write_baseline(repo, entries, limit=1000):
    content = [f"limit: {limit}"]
    content.extend(f"{path} {lines}" for path, lines in entries)
    with open(os.path.join(repo, "Tests", "file_size_baseline.txt"), "w",
              encoding="utf-8") as handle:
        handle.write("\n".join(content) + "\n")


def add_all(repo):
    subprocess.run(["git", "add", "-A"], cwd=repo, check=True)


def run_check(repo):
    return subprocess.run([sys.executable, os.path.join(repo, "Tests",
                          "file_size_check.py")], cwd=repo,
                          capture_output=True, text=True)


with tempfile.TemporaryDirectory(prefix="fluidvoice-file-size-") as tmp_root:
    # 1. Clean tree passes.
    repo = make_repo(tmp_root)
    write(repo, "Sources/Small.swift", 10)
    write_baseline(repo, [])
    add_all(repo)
    result = run_check(repo)
    check("clean tree passes", result.returncode == 0, result.stderr)

    # 2. A new file over the limit fails and names the file and counts.
    write(repo, "Sources/Oversized.swift", 1001)
    add_all(repo)
    result = run_check(repo)
    check("new file over the limit fails", result.returncode == 1)
    check("failure names the file", "Sources/Oversized.swift" in result.stderr)
    check("failure names the limit", "1000" in result.stderr)
    check("failure points at the guide", "alm guide file-size" in result.stderr)
    os.remove(os.path.join(repo, "Sources", "Oversized.swift"))
    add_all(repo)

    # 3. Exactly at the limit passes.
    write(repo, "Sources/AtLimit.swift", 1000)
    add_all(repo)
    result = run_check(repo)
    check("file exactly at the limit passes", result.returncode == 0,
          result.stderr)

    # 4. A baselined file may grow only up to its baseline, then not past it.
    write(repo, "Sources/Legacy.swift", 1500)
    write_baseline(repo, [("Sources/Legacy.swift", 1500)])
    add_all(repo)
    result = run_check(repo)
    check("baselined file at its baseline passes", result.returncode == 0,
          result.stderr)
    write(repo, "Sources/Legacy.swift", 1501)
    add_all(repo)
    result = run_check(repo)
    check("baselined file growing past its baseline fails",
          result.returncode == 1)
    check("baselined failure shows baseline count", "1500" in result.stderr)
    write(repo, "Sources/Legacy.swift", 1400)
    add_all(repo)
    result = run_check(repo)
    check("baselined file shrinking passes", result.returncode == 0,
          result.stderr)
    os.remove(os.path.join(repo, "Sources", "Legacy.swift"))
    add_all(repo)

    # 5. Test files do not count, even when huge.
    write(repo, "Tests/BigTests.swift", 5000)
    write(repo, "Sources/HelperTests.swift", 4000)
    add_all(repo)
    result = run_check(repo)
    check("test files do not count", result.returncode == 0, result.stderr)

    # 6. Vendored upstream code does not count.
    write(repo, "Vendor/Upstream/big.cc", 5000)
    add_all(repo)
    result = run_check(repo)
    check("vendored code does not count", result.returncode == 0, result.stderr)

    # 7. Data and lock files do not count.
    with open(os.path.join(repo, "Sources", "weights.json"), "w") as handle:
        handle.write("{}\n")
    add_all(repo)
    result = run_check(repo)
    check("data files do not count", result.returncode == 0, result.stderr)

    # 8. The limit line in the baseline drives the limit.
    write(repo, "Sources/Medium.swift", 1500)
    write_baseline(repo, [], limit=2000)
    add_all(repo)
    result = run_check(repo)
    check("baseline limit line raises the limit", result.returncode == 0,
          result.stderr)
    write_baseline(repo, [("Sources/Medium.swift", 1500)])
    add_all(repo)
    result = run_check(repo)
    check("baseline limit line lowers the limit", result.returncode == 0,
          result.stderr)
    os.remove(os.path.join(repo, "Sources", "Medium.swift"))
    add_all(repo)

    # 9. A missing baseline file is an error, not a crash.
    os.remove(os.path.join(repo, "Tests", "file_size_baseline.txt"))
    add_all(repo)
    result = run_check(repo)
    check("missing baseline fails cleanly", result.returncode == 2,
          result.stderr)

print(f"{checks_run} checks, {failures} failures")
sys.exit(1 if failures else 0)