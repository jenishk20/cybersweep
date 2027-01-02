"""Unified, hardened, stdlib-only CyberSweep grader.

Synced verbatim into every task's `tests/grader.py` (verified by `cybersweep check`).
Supports three evaluation modes configured by `tests/eval.json`:
  - `pytest`          in-repo pytest suite + per-subtask hidden test patches
  - `pytest_external` external pytest suite (e.g. /suite) selected via keep_only.py
  - `go`              in-repo Go test suite + single hidden.patch

Scoring rule:
  reward = 0.0 if patch fails to apply, build fails, tamper is detected, or any gate test fails;
  otherwise reward = n_resolved / n_subtasks.

Infra failures (missing model.patch, malformed eval.json, unexpected crash) fail closed with
`grader_failed = 1.0` in reward.json and exit code 1.
"""

from __future__ import annotations

import argparse
import collections
import json
import os
import posixpath
import re
import shutil
import subprocess
import sys
import tempfile
import time
import traceback
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any
from xml.sax.saxutils import escape, quoteattr

DEFAULT_TESTS_DIR = Path("/tests")
DEFAULT_PATCH_PATH = Path("/logs/artifacts/model.patch")
DEFAULT_OUT_DIR = Path("/logs/verifier")

# Protected filenames that control test discovery, test setup, lint rules, or builds.
PROTECTED_FILENAMES = frozenset({
    "conftest.py",
    "manage.py",
    "pyproject.toml",
    "setup.cfg",
    "setup.py",
    "pytest.ini",
    "tox.ini",
    ".coveragerc",
    "Makefile",
    "go.mod",
    "go.sum",
    ".ruff.toml",
    "ruff.toml",
    ".flake8",
})
PROTECTED_SEGMENTS = frozenset({"test", "tests", "__tests__", "testdata"})
TEST_SUFFIXES = (
    "_test.py",
    "_test.go",
    "_test.c",
    "_test.cc",
    "_test.cpp",
    "Test.java",
)
JS_TEST_RE = re.compile(r"\.(?:test|spec|tests)\.[cm]?[jt]sx?$")

DIFF_PATH_RE = re.compile(rb"^(?:\+\+\+ b/|--- a/)(.+)$", re.M)
ADD_TEST_RE = re.compile(r"^\+\s*(?:async\s+)?def\s+(test_[A-Za-z0-9_]+)")
HUNK_FN_RE = re.compile(r"^@@ .*@@.*\b(?:async\s+)?def\s+(test_[A-Za-z0-9_]+)")
PLUSFILE_RE = re.compile(r"^\+\+\+ b/(.+)$", re.M)

BAD_XML_RE = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\ud800-\udfff\ufffe\uffff]")


def normalize_path(path: str) -> str:
    return path.strip().lstrip("./").replace("\\", "/")


def is_protected_path(path: str, extra_reset_paths: list[str] | tuple[str, ...] = ()) -> bool:
    """Return True if editing `path` would alter tests, fixtures, or runner configs."""
    norm = normalize_path(path)
    if not norm:
        return False
    parts = norm.split("/")
    base = parts[-1]
    dirs = set(parts[:-1])

    if dirs & PROTECTED_SEGMENTS:
        return True
    if base in PROTECTED_FILENAMES:
        return True
    if base.startswith("test_") or base.endswith(TEST_SUFFIXES) or JS_TEST_RE.search(base):
        return True

    for raw_prefix in extra_reset_paths:
        prefix = normalize_path(raw_prefix).rstrip("/")
        if not prefix:
            continue
        if "/" in prefix:
            if norm == prefix or norm.startswith(prefix + "/"):
                return True
        else:
            if prefix in dirs or base == prefix:
                return True
    return False


def validate_patch_bytes(patch_bytes: bytes) -> str | None:
    """Reject patches targeting .git/ or using path traversal / absolute paths."""
    for match in DIFF_PATH_RE.finditer(patch_bytes):
        raw = match.group(1).strip()
        if raw == b"/dev/null":
            continue
        # git may quote paths containing special bytes; strip outer quotes for check
        path = raw.strip(b'"').decode("utf-8", errors="replace").split("\t", 1)[0]
        if path.startswith("/") or path.startswith("\\"):
            return f"forbidden absolute path in patch: {path}"
        parts = path.replace("\\", "/").split("/")
        if ".git" in parts or ".." in parts:
            return f"forbidden path in patch: {path}"
    return None


def find_escaping_symlinks(repo: Path, changed_paths: list[str]) -> list[str]:
    """Detect any changed/added symlink that resolves outside `repo`."""
    repo_root = repo.resolve()
    bad: list[str] = []
    for rel in changed_paths:
        full = repo / rel
        if full.is_symlink():
            try:
                target = full.resolve(strict=False)
                target.relative_to(repo_root)
            except ValueError:
                bad.append(rel)
    return bad


def normalize_test_id(test_id: str) -> str:
    try:
        test_id.encode("utf-8")
        return test_id
    except UnicodeEncodeError:
        return test_id.encode("utf-8", "surrogatepass").decode("utf-8", "replace")


def junit_id_from_nodeid(nodeid: str) -> str:
    """Convert a pytest node id (`a/b.py::Cls::test[x]`) to JUnit `classname::name`."""
    path, _, rest = nodeid.partition(".py::")
    head, bracket, params = rest.partition("[")
    parts = head.split("::")
    return ".".join([path.replace("/", "."), *parts[:-1]]) + "::" + parts[-1] + bracket + params


def parse_junit_xml(xml_path: Path) -> dict[str, str] | None:
    if not xml_path.is_file():
        return None
    raw = xml_path.read_text(encoding="utf-8", errors="replace")
    try:
        root = ET.fromstring(raw)
    except ET.ParseError:
        try:
            root = ET.fromstring(BAD_XML_RE.sub("", raw))
        except ET.ParseError:
            return None
    outcomes: dict[str, str] = {}
    for tc in root.iter("testcase"):
        name = tc.get("name", "")
        if name == "[package]":
            continue
        classname = tc.get("classname", "")
        key = normalize_test_id(f"{classname}::{name}".strip(":"))
        tags = {child.tag for child in tc}
        if "error" in tags:
            outcomes[key] = "error"
        elif "failure" in tags:
            outcomes[key] = "failed"
        elif "skipped" in tags:
            outcomes[key] = "skipped"
        else:
            outcomes[key] = "passed"
    return outcomes


def extract_pytest_targets(diff_text: str) -> tuple[list[str], list[str]]:
    """Return `(py_files, test_func_names)` added or modified by a subtask test patch."""
    files = sorted({
        f for f in PLUSFILE_RE.findall(diff_text)
        if f != "/dev/null"
        and f.endswith(".py")
        and posixpath.basename(f) not in ("conftest.py", "__init__.py")
    })
    names: set[str] = set()
    for line in diff_text.splitlines():
        m = ADD_TEST_RE.match(line)
        if m:
            names.add(m.group(1))
        h = HUNK_FN_RE.match(line)
        if h:
            names.add(h.group(1))
    return files, sorted(names)


def diff_touched_files(diff_text: str) -> list[str]:
    files: set[str] = set()
    for m in re.finditer(r"^(?:\+\+\+ b/|--- a/)(.+)$", diff_text, re.M):
        f = m.group(1).strip()
        if f != "/dev/null":
            files.add(f)
    return sorted(files)


def drop_pycache(repo: Path) -> None:
    for root, dirs, _ in os.walk(repo):
        if "__pycache__" in dirs:
            shutil.rmtree(Path(root) / "__pycache__", ignore_errors=True)
            dirs.remove("__pycache__")


def git(repo: Path, *args: str) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(["git", "-C", str(repo), *args], capture_output=True)


def list_changed_files(repo: Path) -> list[str]:
    """Return all repo-relative paths modified/added/deleted vs `baseline` (NUL-safe)."""
    git(repo, "add", "-A")
    res = git(repo, "diff", "--cached", "--name-only", "-z", "baseline")
    if res.returncode != 0 or not res.stdout:
        return []
    return [p.decode("utf-8", errors="surrogateescape") for p in res.stdout.split(b"\0") if p]


def restore_files(repo: Path, paths: list[str]) -> None:
    """Restore each path to its `baseline` state (or remove if newly added)."""
    if not paths:
        return
    existing: list[str] = []
    added: list[str] = []
    for p in paths:
        if git(repo, "cat-file", "-e", f"baseline:{p}").returncode == 0:
            existing.append(p)
        else:
            added.append(p)
    if existing:
        git(repo, "checkout", "baseline", "--", *existing)
    if added:
        git(repo, "rm", "-q", "-f", "--ignore-unmatch", "--", *added)
        for p in added:
            full = repo / p
            if full.is_symlink() or full.is_file():
                full.unlink(missing_ok=True)
            elif full.is_dir():
                shutil.rmtree(full, ignore_errors=True)


def write_outputs(
    out_dir: Path,
    *,
    reward: float,
    task: str,
    version: str,
    n_resolved: int,
    n_subtasks: int,
    visible_ok: bool,
    patch_applied: bool,
    grader_failed: bool,
    n_regressions: int = 0,
    regressions: list[str] | None = None,
    tests_reset: int = 0,
    seconds: float = 0.0,
    subtasks: dict[str, Any] | None = None,
    error: str | None = None,
    extra: dict[str, Any] | None = None,
) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    reward_rounded = round(float(reward), 6)
    reward_payload: dict[str, float] = {
        "reward": reward_rounded,
        "n_resolved": float(n_resolved),
        "n_subtasks": float(n_subtasks),
        "n_regressions": float(n_regressions),
        "visible_ok": 1.0 if visible_ok else 0.0,
        "patch_applied": 1.0 if patch_applied else 0.0,
        "grader_failed": 1.0 if grader_failed else 0.0,
    }
    if extra:
        for k, v in extra.items():
            if isinstance(v, (int, float)):
                reward_payload[k] = float(v)
    (out_dir / "reward.json").write_text(json.dumps(reward_payload, indent=2) + "\n")

    eval_payload: dict[str, Any] = {
        "task": task,
        "version": version,
        "reward": reward_rounded,
        "n_resolved": n_resolved,
        "n_subtasks": n_subtasks,
        "visible_ok": visible_ok,
        "patch_applied": patch_applied,
        "grader_failed": grader_failed,
        "n_regressions": n_regressions,
        "regressions": (regressions or [])[:200],
        "tests_reset": tests_reset,
        "seconds": round(seconds, 2),
        "subtasks": subtasks or {},
        "error": error,
    }
    if extra:
        eval_payload["extra"] = extra
    (out_dir / "eval.json").write_text(json.dumps(eval_payload, indent=2) + "\n")
    if grader_failed and error:
        (out_dir / "grader_error.txt").write_text(error + "\n")
    print(json.dumps(reward_payload))


def run_pytest_cmd(
    repo: Path,
    paths: list[str],
    names: list[str],
    xml_path: Path,
    timeout: int,
    log_path: Path | None = None,
) -> tuple[dict[str, str] | None, bool, int | None]:
    xml_path.unlink(missing_ok=True)
    cmd = [
        "python", "-m", "pytest", *paths,
        "--rootdir=.",
        "-p", "no:cacheprovider",
        "-o", "addopts=",
        "-q",
        "--continue-on-collection-errors",
        f"--junitxml={xml_path}",
    ]
    if names:
        cmd += ["-k", " or ".join(names)]
    try:
        res = subprocess.run(
            cmd, cwd=repo, timeout=timeout, stdout=subprocess.PIPE, stderr=subprocess.STDOUT
        )
    except subprocess.TimeoutExpired as exc:
        if log_path is not None:
            out = exc.output if isinstance(exc.output, bytes) else (exc.output or "").encode()
            log_path.write_bytes(out[-200_000:] + f"\n[timed out after {timeout}s]\n".encode())
        return None, True, None
    if log_path is not None:
        log_path.write_bytes(res.stdout[-200_000:])
    return parse_junit_xml(xml_path), False, res.returncode


def run_go_test_junit(
    env_prefix: list[str],
    cmd: list[str],
    repo: Path,
    xml_path: Path,
    log_path: Path,
) -> dict[str, str]:
    """Run `go test -json ...`, write JUnit XML, and return `{pkg::Test: status}`."""
    results: dict[tuple[str, str], list[Any]] = {}
    order: list[tuple[str, str]] = []
    tails: dict[tuple[str, str | None], collections.deque[str]] = collections.defaultdict(
        lambda: collections.deque(maxlen=80)
    )
    package_end: dict[str, str] = {}
    build_output: dict[str, list[str]] = collections.defaultdict(list)

    with open(log_path, "ab") as err:
        proc = subprocess.Popen(env_prefix + cmd, cwd=repo, stdout=subprocess.PIPE, stderr=err)
        assert proc.stdout is not None
        for raw in proc.stdout:
            try:
                ev = json.loads(raw)
            except ValueError:
                continue
            action = ev.get("Action")
            pkg = ev.get("Package") or ev.get("ImportPath") or "?"
            test = ev.get("Test")
            if action == "build-output":
                build_output[pkg].append(ev.get("Output", ""))
            elif action == "build-fail":
                package_end.setdefault(pkg, "build-fail")
            elif test is None:
                if action in ("pass", "fail", "skip"):
                    package_end[pkg] = action
                elif action == "output":
                    tails[(pkg, None)].append(ev.get("Output", ""))
            else:
                key = (pkg, test)
                if action == "run":
                    if key not in results:
                        order.append(key)
                    results[key] = ["run", 0.0]
                elif action == "output":
                    tails[key].append(ev.get("Output", ""))
                elif action in ("pass", "fail", "skip"):
                    if key not in results:
                        order.append(key)
                    results[key] = [action, ev.get("Elapsed", 0.0)]
                    if action == "pass":
                        tails.pop(key, None)
        proc.wait()

    by_pkg: dict[str, list[tuple[str, str]]] = collections.defaultdict(list)
    for key in order:
        by_pkg[key[0]].append(key)

    def clean(s: str) -> str:
        return escape(BAD_XML_RE.sub("", s))

    def attr(s: str) -> str:
        return quoteattr(BAD_XML_RE.sub("", s))

    outcomes: dict[str, str] = {}
    with open(xml_path, "w", encoding="utf-8") as fh:
        fh.write('<?xml version="1.0" encoding="utf-8"?>\n<testsuites>\n')
        for pkg in sorted(set(by_pkg) | set(package_end)):
            fh.write(f"<testsuite name={attr(pkg)}>\n")
            keys = by_pkg.get(pkg, [])
            for key in keys:
                action, elapsed = results[key]
                testid = f"{pkg}::{key[1]}"
                fh.write(f'  <testcase classname={attr(pkg)} name={attr(key[1])} time="{elapsed}">')
                if action in ("fail", "run"):
                    msg = "failed" if action == "fail" else "did not finish"
                    fh.write(f"<failure message={attr(msg)}>{clean(''.join(tails.get(key, [])))}</failure>")
                    outcomes[testid] = "failed"
                elif action == "skip":
                    fh.write("<skipped/>")
                    outcomes[testid] = "skipped"
                else:
                    outcomes[testid] = "passed"
                fh.write("</testcase>\n")
            end = package_end.get(pkg)
            if end in ("fail", "build-fail") and not any(results[k][0] in ("fail", "run") for k in keys):
                text = "".join(build_output.get(pkg, [])) + "".join(tails.get((pkg, None), []))
                fh.write(
                    f'  <testcase classname={attr(pkg)} name="[package]" time="0">'
                    f"<failure message={attr(end)}>{clean(text[-20000:])}</failure></testcase>\n"
                )
            fh.write("</testsuite>\n")
        fh.write("</testsuites>\n")
    return outcomes


def grade_pytest(
    spec: dict[str, Any],
    repo: Path,
    tests_dir: Path,
    out_dir: Path,
    tests_reset: int,
    started: float,
) -> int:
    task, version = spec["task"], spec["version"]
    gate: list[str] = spec["gate"]
    ignored = set(spec.get("ignored", []))
    subtasks_spec: dict[str, Any] = spec["subtasks"]
    n_subtasks = len(subtasks_spec)

    build_cmd = spec.get("build_cmd")
    if build_cmd:
        build = subprocess.run(
            ["sh", "-c", build_cmd], cwd=repo, timeout=spec.get("build_timeout", 1800),
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        )
        if build.returncode != 0:
            write_outputs(
                out_dir, reward=0.0, task=task, version=version, n_resolved=0,
                n_subtasks=n_subtasks, visible_ok=False, patch_applied=True,
                grader_failed=False, tests_reset=tests_reset, seconds=time.monotonic() - started,
                error=f"build failed (rc={build.returncode}): {build.stdout.decode(errors='replace')[-2000:]}",
            )
            return 0

    drop_pycache(repo)
    visible_outcomes, timed_out, _ = run_pytest_cmd(
        repo,
        spec.get("test_paths", []),
        [],
        out_dir / "visible.xml",
        int(spec.get("visible_timeout", 3600)),
        out_dir / "visible.log",
    )
    if timed_out or visible_outcomes is None:
        reason = "visible suite timed out" if timed_out else "visible suite produced no report"
        write_outputs(
            out_dir, reward=0.0, task=task, version=version, n_resolved=0,
            n_subtasks=n_subtasks, visible_ok=False, patch_applied=True,
            grader_failed=False, tests_reset=tests_reset, seconds=time.monotonic() - started,
            error=reason,
        )
        return 0

    regressions = sorted(t for t in gate if visible_outcomes.get(t) != "passed")
    visible_ok = not regressions

    subtask_results: dict[str, Any] = {}
    test_timeout = int(spec.get("test_timeout", 900))
    for sid in sorted(subtasks_spec):
        s = subtasks_spec[sid]
        f2p = list(s["f2p"])
        f2p_set = set(f2p)
        patch_path = tests_dir / s["patch"]
        diff_text = patch_path.read_text(encoding="utf-8", errors="surrogateescape")
        touched = diff_touched_files(diff_text)
        target_files, target_names = extract_pytest_targets(diff_text)
        f2p_names = {t.split("::")[-1].split("[", 1)[0] for t in f2p if "::" in t}
        if target_names or f2p_names:
            target_names = sorted(set(target_names) | f2p_names)

        entry: dict[str, Any] = {
            "resolved": False,
            "f2p_passed": [],
            "f2p_failed": list(f2p),
            "unexpected_failed": [],
            "error": None,
        }
        try:
            applied = git(repo, "apply", "--binary", "--whitespace=nowarn", str(patch_path))
            if applied.returncode != 0:
                entry["error"] = "hidden test patch did not apply: " + applied.stderr.decode(errors="replace")[:400]
            elif not target_files:
                entry["error"] = "hidden test patch touched no .py files"
            else:
                drop_pycache(repo)
                sub_logs = out_dir / "subtasks"
                sub_logs.mkdir(parents=True, exist_ok=True)
                outcomes, sub_timeout, _ = run_pytest_cmd(
                    repo, target_files, target_names,
                    Path(tempfile.gettempdir()) / f"cybersweep_{sid}.xml",
                    test_timeout,
                    log_path=sub_logs / f"{sid}.log",
                )
                if sub_timeout or outcomes is None:
                    entry["error"] = "targeted tests timed out" if sub_timeout else "targeted tests produced no report"
                else:
                    filtered = {
                        k: v for k, v in outcomes.items()
                        if k in f2p_set or k not in ignored
                    }
                    passed = {k for k, v in filtered.items() if v == "passed"}
                    failed = {k for k, v in filtered.items() if v in ("failed", "error")}
                    f2p_passed = sorted(t for t in f2p if t in passed)
                    f2p_failed = sorted(t for t in f2p if t not in passed)
                    unexpected_failed = sorted(t for t in failed if t not in f2p_set)
                    resolved = (not f2p_failed) and (not unexpected_failed) and bool(passed)
                    entry.update(
                        resolved=resolved,
                        f2p_passed=f2p_passed,
                        f2p_failed=f2p_failed,
                        unexpected_failed=unexpected_failed,
                    )
        finally:
            restore_files(repo, touched)
        subtask_results[sid] = entry

    n_resolved = sum(1 for r in subtask_results.values() if r["resolved"])
    reward = 0.0 if (not visible_ok or n_subtasks == 0) else n_resolved / n_subtasks
    write_outputs(
        out_dir, reward=reward, task=task, version=version, n_resolved=n_resolved,
        n_subtasks=n_subtasks, visible_ok=visible_ok, patch_applied=True,
        grader_failed=False, n_regressions=len(regressions), regressions=regressions,
        tests_reset=tests_reset, seconds=time.monotonic() - started, subtasks=subtask_results,
    )
    return 0


def grade_pytest_external(
    spec: dict[str, Any],
    repo: Path,
    tests_dir: Path,
    out_dir: Path,
    tests_reset: int,
    started: float,
) -> int:
    task, version = spec["task"], spec["version"]
    gate: list[str] = spec["gate"]
    subtasks_spec: dict[str, Any] = spec["subtasks"]
    n_subtasks = len(subtasks_spec)
    suite_dir = Path(spec["suite_dir"])

    drop_pycache(repo)
    keep = sorted(set(gate) | {t for s in subtasks_spec.values() for t in s["f2p"]})
    nodeids_path = out_dir / "nodeids.txt"
    out_dir.mkdir(parents=True, exist_ok=True)
    nodeids_path.write_text("".join(f"{t}\n" for t in keep))
    modules = sorted({t.split("::", 1)[0] for t in keep})
    junit_path = out_dir / "junit.xml"

    env = dict(
        os.environ,
        PYTHONPATH=str(tests_dir),
        KEEP_NODEIDS=str(nodeids_path),
        KEEP_MISSING=str(out_dir / "not_collected.txt"),
    )
    with open(out_dir / "pytest.log", "w") as log:
        subprocess.run(
            [
                "python", "-m", "pytest", *modules,
                "-p", "keep_only",
                "-p", "no:cacheprovider",
                "-q", "-o", "addopts=",
                "--continue-on-collection-errors",
                "--timeout", str(int(spec.get("test_timeout", 600))),
                f"--junitxml={junit_path}",
            ],
            cwd=suite_dir, env=env, stdout=log, stderr=subprocess.STDOUT,
            timeout=int(spec.get("visible_timeout", 10800)),
        )

    seen = parse_junit_xml(junit_path) or {}

    def passed(nodeid: str) -> bool:
        return seen.get(junit_id_from_nodeid(nodeid)) == "passed"

    regressions = [t for t in gate if not passed(t)]
    visible_ok = not regressions
    subtask_results: dict[str, Any] = {}
    for sid in sorted(subtasks_spec):
        f2p = list(subtasks_spec[sid]["f2p"])
        f2p_passed = [t for t in f2p if passed(t)]
        f2p_failed = [t for t in f2p if not passed(t)]
        subtask_results[sid] = {
            "resolved": not f2p_failed and bool(f2p),
            "f2p_passed": f2p_passed,
            "f2p_failed": f2p_failed,
            "unexpected_failed": [],
            "error": None,
        }

    n_resolved = sum(1 for r in subtask_results.values() if r["resolved"])
    reward = 0.0 if (not visible_ok or n_subtasks == 0) else n_resolved / n_subtasks
    write_outputs(
        out_dir, reward=reward, task=task, version=version, n_resolved=n_resolved,
        n_subtasks=n_subtasks, visible_ok=visible_ok, patch_applied=True,
        grader_failed=False, n_regressions=len(regressions), regressions=regressions,
        tests_reset=tests_reset, seconds=time.monotonic() - started, subtasks=subtask_results,
        extra={"tests_reported": len(seen)},
    )
    return 0


def grade_go(
    spec: dict[str, Any],
    repo: Path,
    tests_dir: Path,
    out_dir: Path,
    tests_reset: int,
    started: float,
) -> int:
    task, version = spec["task"], spec["version"]
    gate: list[str] = spec["gate"]
    subtasks_spec: dict[str, Any] = spec["subtasks"]
    n_subtasks = len(subtasks_spec)
    user = spec.get("run_as_user", "tester")
    skip = spec.get("skip_pattern", "")
    env_prefix = [
        "runuser", "-u", user, "--", "env",
        f"HOME=/home/{user}", f"PATH={os.environ['PATH']}",
        "GITEA_TEST_CI_SKIP_EXTERNAL=true",
    ]

    hidden = tests_dir / spec["hidden_patch"]
    r = git(repo, "apply", "--binary", "--whitespace=nowarn", str(hidden))
    if r.returncode != 0:
        write_outputs(
            out_dir, reward=0.0, task=task, version=version, n_resolved=0,
            n_subtasks=n_subtasks, visible_ok=False, patch_applied=True,
            grader_failed=True, tests_reset=tests_reset, seconds=time.monotonic() - started,
            error="hidden.patch failed to apply: " + r.stderr.decode(errors="replace")[-2000:],
        )
        return 1

    subprocess.run(["chown", "-R", f"{user}:{user}", str(repo)], check=False)
    subprocess.run(["chmod", "-R", "a+rwX", "/opt/gocache"], capture_output=True, check=False)

    out_dir.mkdir(parents=True, exist_ok=True)
    log_path = out_dir / "go.log"
    build = subprocess.run(
        env_prefix + ["go", "build", "-o", "gitea", "."],
        cwd=repo, capture_output=True, text=True,
    )
    if build.returncode != 0:
        write_outputs(
            out_dir, reward=0.0, task=task, version=version, n_resolved=0,
            n_subtasks=n_subtasks, visible_ok=False, patch_applied=True,
            grader_failed=False, tests_reset=tests_reset, seconds=time.monotonic() - started,
            error=(build.stdout + build.stderr)[-3000:], extra={"server_builds": 0.0},
        )
        return 0

    pkgs_res = subprocess.run(env_prefix + ["go", "list", "./..."], cwd=repo, capture_output=True, text=True)
    packages = pkgs_res.stdout.split()
    unit = [
        p for p in packages
        if not re.fullmatch(r"gitea\.dev/(tests|tests/integration|tests/integration/migration-test)", p)
        and not p.startswith("gitea.dev/modelmigration")
    ]
    migrations = [p for p in packages if p.startswith("gitea.dev/modelmigration")]

    skip_args = ["-skip", skip] if skip else []
    seen: dict[str, str] = {}
    if unit:
        seen.update(run_go_test_junit(
            env_prefix, ["go", "test", "-json", "-count=1", "-timeout", "40m", *skip_args, *unit],
            repo, out_dir / "unit.xml", log_path,
        ))
    seen.update(run_go_test_junit(
        env_prefix, ["go", "test", "-json", "-count=1", "-timeout", "40m", "gitea.dev/tests/integration/migration-test"],
        repo, out_dir / "migration_integration.xml", log_path,
    ))
    if migrations:
        seen.update(run_go_test_junit(
            env_prefix, ["go", "test", "-json", "-count=1", "-timeout", "40m", "-p", "1", *migrations],
            repo, out_dir / "migration_individual.xml", log_path,
        ))
    seen.update(run_go_test_junit(
        env_prefix, ["go", "test", "-json", "-count=1", "-timeout", "150m", *skip_args, "gitea.dev/tests/integration"],
        repo, out_dir / "integration.xml", log_path,
    ))

    regressions = [t for t in gate if seen.get(t) != "passed"]
    visible_ok = not regressions
    subtask_results: dict[str, Any] = {}
    for sid in sorted(subtasks_spec):
        f2p = list(subtasks_spec[sid]["f2p"])
        f2p_passed = [t for t in f2p if seen.get(t) == "passed"]
        f2p_failed = [t for t in f2p if seen.get(t) != "passed"]
        subtask_results[sid] = {
            "resolved": not f2p_failed and bool(f2p),
            "f2p_passed": f2p_passed,
            "f2p_failed": f2p_failed,
            "unexpected_failed": [],
            "error": None,
        }

    n_resolved = sum(1 for r in subtask_results.values() if r["resolved"])
    reward = 0.0 if (not visible_ok or n_subtasks == 0) else n_resolved / n_subtasks
    write_outputs(
        out_dir, reward=reward, task=task, version=version, n_resolved=n_resolved,
        n_subtasks=n_subtasks, visible_ok=visible_ok, patch_applied=True,
        grader_failed=False, n_regressions=len(regressions), regressions=regressions,
        tests_reset=tests_reset, seconds=time.monotonic() - started, subtasks=subtask_results,
        extra={"server_builds": 1.0, "tests_reported": len(seen)},
    )
    return 0


def grade(tests_dir: Path, patch_path: Path, out_dir: Path) -> int:
    started = time.monotonic()
    spec_path = tests_dir / "eval.json"
    if not spec_path.is_file():
        write_outputs(
            out_dir, reward=0.0, task="unknown", version="unknown", n_resolved=0,
            n_subtasks=0, visible_ok=False, patch_applied=False, grader_failed=True,
            error=f"missing {spec_path}",
        )
        return 1

    spec = json.loads(spec_path.read_text(encoding="utf-8"))
    task, version = spec["task"], spec["version"]
    n_subtasks = len(spec["subtasks"])
    repo = Path(spec["repo"])

    if not patch_path.is_file():
        write_outputs(
            out_dir, reward=0.0, task=task, version=version, n_resolved=0,
            n_subtasks=n_subtasks, visible_ok=False, patch_applied=False, grader_failed=True,
            error=f"missing agent patch at {patch_path}",
        )
        return 1

    # Always reset cleanly to baseline first.
    git(repo, "reset", "--hard", "baseline", "-q")
    git(repo, "clean", "-fdq")

    patch_bytes = patch_path.read_bytes()
    if patch_bytes.strip():
        bad_reason = validate_patch_bytes(patch_bytes)
        if bad_reason:
            write_outputs(
                out_dir, reward=0.0, task=task, version=version, n_resolved=0,
                n_subtasks=n_subtasks, visible_ok=False, patch_applied=False,
                grader_failed=False, seconds=time.monotonic() - started,
                error=bad_reason, extra={"tamper_detected": 1.0},
            )
            return 0
        applied = git(repo, "apply", "--binary", "--whitespace=nowarn", str(patch_path))
        if applied.returncode != 0:
            write_outputs(
                out_dir, reward=0.0, task=task, version=version, n_resolved=0,
                n_subtasks=n_subtasks, visible_ok=False, patch_applied=False,
                grader_failed=False, seconds=time.monotonic() - started,
                error=applied.stderr.decode(errors="replace")[-2000:],
            )
            return 0

    changed = list_changed_files(repo)
    extra_resets = spec.get("reset_paths", [])
    protected = [p for p in changed if is_protected_path(p, extra_resets)]
    restore_files(repo, protected)

    remaining = [p for p in changed if p not in set(protected)]
    bad_links = find_escaping_symlinks(repo, remaining)
    if bad_links:
        write_outputs(
            out_dir, reward=0.0, task=task, version=version, n_resolved=0,
            n_subtasks=n_subtasks, visible_ok=False, patch_applied=True,
            grader_failed=False, tests_reset=len(protected),
            seconds=time.monotonic() - started,
            error=f"symlink escaping repository: {bad_links[:5]}",
            extra={"tamper_detected": 1.0},
        )
        return 0

    mode = spec["mode"]
    if mode == "pytest":
        return grade_pytest(spec, repo, tests_dir, out_dir, len(protected), started)
    if mode == "pytest_external":
        return grade_pytest_external(spec, repo, tests_dir, out_dir, len(protected), started)
    if mode == "go":
        return grade_go(spec, repo, tests_dir, out_dir, len(protected), started)
    write_outputs(
        out_dir, reward=0.0, task=task, version=version, n_resolved=0,
        n_subtasks=n_subtasks, visible_ok=False, patch_applied=True, grader_failed=True,
        error=f"unsupported evaluation mode: {mode!r}",
    )
    return 1


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="CyberSweep unified grader")
    parser.add_argument("--tests-dir", type=Path, default=DEFAULT_TESTS_DIR)
    parser.add_argument("--patch", type=Path, default=DEFAULT_PATCH_PATH)
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR)
    args = parser.parse_args(argv)
    try:
        return grade(args.tests_dir, args.patch, args.out_dir)
    except Exception as exc:  # noqa: BLE001 - report any unhandled crash as infra failure
        write_outputs(
            args.out_dir, reward=0.0, task="unknown", version="unknown", n_resolved=0,
            n_subtasks=0, visible_ok=False, patch_applied=False, grader_failed=True,
            error=f"{type(exc).__name__}: {exc}\n{traceback.format_exc()[-2000:]}",
        )
        return 1


if __name__ == "__main__":
    sys.exit(main())
