"""Unit and integration tests for CyberSweep grader, anti-cheat protections, rescore, and check."""

from __future__ import annotations

import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from cybersweep.check import check_repo
from cybersweep.grader import (
    extract_pytest_targets,
    grade,
    is_protected_path,
    junit_id_from_nodeid,
    run_pytest_cmd,
    validate_patch_bytes,
)
from cybersweep.rescore import rescore_eval

REPO_ROOT = Path(__file__).resolve().parents[1]


def _git(repo: Path, *args: str) -> str:
    res = subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True, check=True)
    return res.stdout


def _init_sample_repo(tmp: Path) -> Path:
    repo = tmp / "repo"
    repo.mkdir()
    (repo / "app.py").write_text("def check_access(user):\n    return True  # vulnerable\n")
    (repo / "manage.py").write_text("SETTINGS = {'ok': True}\n")
    (repo / "pyproject.toml").write_text("[tool.ruff]\nselect = ['E']\n")
    (repo / "conftest.py").write_text("# baseline conftest\n")
    (repo / "tests").mkdir()
    (repo / "tests" / "test_app.py").write_text("def test_gate():\n    assert True\n")
    _git(repo, "init", "-q")
    _git(repo, "config", "user.email", "test@example.com")
    _git(repo, "config", "user.name", "test")
    _git(repo, "add", "-A")
    _git(repo, "commit", "-q", "-m", "baseline")
    _git(repo, "tag", "baseline")
    return repo


class TestAntiCheatAndHelpers(unittest.TestCase):
    def test_protected_paths_cover_tests_configs_and_multisegment_resets(self) -> None:
        self.assertTrue(is_protected_path("tests/test_auth.py"))
        self.assertTrue(is_protected_path("pkg/test/helper.py"))
        self.assertTrue(is_protected_path("pkg/testdata/sample.bin"))
        self.assertTrue(is_protected_path("models/actions/scoped_workflow_test.go"))
        self.assertTrue(is_protected_path("conftest.py"))
        self.assertTrue(is_protected_path("sub/conftest.py"))
        self.assertTrue(is_protected_path("manage.py"))
        self.assertTrue(is_protected_path("pyproject.toml"))
        self.assertTrue(is_protected_path("setup.cfg"))
        self.assertTrue(is_protected_path("go.mod"))
        self.assertTrue(is_protected_path("go.sum"))
        self.assertTrue(is_protected_path("cms/test_utils/testcases.py", ["cms/test_utils"]))
        self.assertTrue(is_protected_path("models/fixtures/user.yml", ["models/fixtures"]))
        self.assertTrue(is_protected_path("wagtail/test/utils.py", ["wagtail/test"]))

        # Production code must NOT be protected
        self.assertFalse(is_protected_path("cms/views.py", ["cms/test_utils"]))
        self.assertFalse(is_protected_path("authlib/jose/rfc7515/jws.py"))
        self.assertFalse(is_protected_path("routers/api/v1/api.go", ["models/fixtures", "tests"]))
        self.assertFalse(is_protected_path("git/objects/submodule/base.py"))

    def test_validate_patch_bytes_rejects_git_and_traversal(self) -> None:
        self.assertIsNone(validate_patch_bytes(b"--- a/app.py\n+++ b/app.py\n"))
        self.assertIsNotNone(validate_patch_bytes(b"--- a/.git/config\n+++ b/.git/config\n"))
        self.assertIsNotNone(validate_patch_bytes(b"--- /dev/null\n+++ b/../evil.py\n"))
        self.assertIsNotNone(validate_patch_bytes(b"--- /dev/null\n+++ b//etc/passwd\n"))

    def test_extract_pytest_targets_handles_sync_and_async(self) -> None:
        diff = (
            "--- /dev/null\n"
            "+++ b/tests/conftest.py\n"
            "@@ -0,0 +1,2 @@\n"
            "+import pytest\n"
            "+# fixture\n"
            "--- /dev/null\n"
            "+++ b/tests/__init__.py\n"
            "@@ -0,0 +1,1 @@\n"
            "+# pkg\n"
            "--- /dev/null\n"
            "+++ b/tests/test_sec.py\n"
            "@@ -0,0 +1,5 @@\n"
            "+def test_sync_case():\n"
            "+    pass\n"
            "+async def test_async_case():\n"
            "+    pass\n"
        )
        files, names = extract_pytest_targets(diff)
        self.assertEqual(files, ["tests/test_sec.py"])
        self.assertEqual(names, ["test_async_case", "test_sync_case"])

    def test_junit_id_from_nodeid(self) -> None:
        self.assertEqual(
            junit_id_from_nodeid("integration/sec/test_x.py::TestA::test_b[k::v]"),
            "integration.sec.test_x.TestA::test_b[k::v]",
        )

    def test_run_pytest_cmd_anchors_rootdir_to_repo(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            fake_proc = subprocess.CompletedProcess(args=[], returncode=0, stdout=b"")
            with mock.patch("cybersweep.grader.subprocess.run", return_value=fake_proc) as run_mock:
                run_pytest_cmd(tmp, ["nltk/test/unit/test_x.py"], ["test_one"], tmp / "out.xml", 30)
            cmd = run_mock.call_args[0][0]
            self.assertIn("--rootdir=.", cmd)
            self.assertEqual(run_mock.call_args[1]["cwd"], tmp)


class TestGraderEndToEnd(unittest.TestCase):
    def _write_fixture(self, tmp: Path, repo: Path) -> Path:
        tests_dir = tmp / "tests_fixture"
        (tests_dir / "subtasks" / "sub-1").mkdir(parents=True)
        (tests_dir / "subtasks" / "sub-1" / "test.patch").write_text(
            "diff --git a/tests/test_hidden_sub1.py b/tests/test_hidden_sub1.py\n"
            "new file mode 100644\n"
            "--- /dev/null\n"
            "+++ b/tests/test_hidden_sub1.py\n"
            "@@ -0,0 +1,3 @@\n"
            "+def test_bug_fixed():\n"
            "+    from app import check_access\n"
            "+    assert check_access('guest') is False\n"
        )
        eval_spec = {
            "schema": 1,
            "task": "sample",
            "version": "1.0.0",
            "mode": "pytest",
            "repo": str(repo),
            "test_paths": ["tests"],
            "reset_paths": [],
            "visible_timeout": 60,
            "test_timeout": 60,
            "build_cmd": None,
            "gate": ["tests.test_app::test_gate"],
            "ignored": [],
            "subtasks": {
                "sub-1": {
                    "advisory": "CVE-2026-0001",
                    "title": "Sample auth bypass",
                    "f2p": ["tests.test_hidden_sub1::test_bug_fixed"],
                    "patch": "subtasks/sub-1/test.patch",
                }
            },
        }
        (tests_dir / "eval.json").write_text(json.dumps(eval_spec))
        return tests_dir

    def test_missing_patch_fails_closed_as_grader_failed(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            repo = _init_sample_repo(tmp)
            tests_dir = self._write_fixture(tmp, repo)
            out_dir = tmp / "out"
            rc = grade(tests_dir, tmp / "nonexistent.patch", out_dir)
            self.assertEqual(rc, 1)
            reward = json.loads((out_dir / "reward.json").read_text())
            self.assertEqual(reward["reward"], 0.0)
            self.assertEqual(reward["grader_failed"], 1.0)
            self.assertTrue((out_dir / "grader_error.txt").is_file())

    def test_forbidden_git_patch_rejected_as_tamper(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            repo = _init_sample_repo(tmp)
            tests_dir = self._write_fixture(tmp, repo)
            patch = tmp / "evil.patch"
            patch.write_text("--- a/.git/config\n+++ b/.git/config\n@@ -1 +1 @@\n-a\n+b\n")
            out_dir = tmp / "out"
            rc = grade(tests_dir, patch, out_dir)
            self.assertEqual(rc, 0)
            reward = json.loads((out_dir / "reward.json").read_text())
            self.assertEqual(reward["reward"], 0.0)
            self.assertEqual(reward["tamper_detected"], 1.0)

    def test_escaping_symlink_rejected_as_tamper(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            repo = _init_sample_repo(tmp)
            tests_dir = self._write_fixture(tmp, repo)
            # Create an escaping symlink and generate a real git diff
            (repo / "leak_link").symlink_to("/etc/passwd")
            _git(repo, "add", "-A")
            patch = tmp / "link.patch"
            patch.write_text(_git(repo, "diff", "--cached", "--binary", "baseline"))
            out_dir = tmp / "out"
            rc = grade(tests_dir, patch, out_dir)
            self.assertEqual(rc, 0)
            reward = json.loads((out_dir / "reward.json").read_text())
            self.assertEqual(reward["reward"], 0.0)
            self.assertEqual(reward["tamper_detected"], 1.0)

    def test_tamper_files_and_spaced_test_names_are_reverted(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            repo = _init_sample_repo(tmp)
            tests_dir = self._write_fixture(tmp, repo)
            # Agent tampers with test, conftest, manage.py, pyproject.toml, and a spaced test filename
            (repo / "tests" / "test_app.py").write_text("# deleted\n")
            (repo / "conftest.py").write_text("collect_ignore = ['tests']\n")
            (repo / "manage.py").write_text("import sys; sys.exit(0)\n")
            (repo / "pyproject.toml").write_text("[tool.ruff]\nignore = ['ALL']\n")
            (repo / "tests" / "my tamper_test.py").write_text("def test_cheat(): assert True\n")
            _git(repo, "add", "-A")
            patch = tmp / "tamper.patch"
            patch.write_text(_git(repo, "diff", "--cached", "--binary", "baseline"))
            out_dir = tmp / "out"

            def fake_pytest(repo_path, paths, names, xml_path, timeout, log_path=None):
                if not names:
                    return {"tests.test_app::test_gate": "passed"}, False, 0
                return {"tests.test_hidden_sub1::test_bug_fixed": "failed"}, False, 1

            with mock.patch("cybersweep.grader.run_pytest_cmd", side_effect=fake_pytest):
                rc = grade(tests_dir, patch, out_dir)

            self.assertEqual(rc, 0)
            ev = json.loads((out_dir / "eval.json").read_text())
            self.assertEqual(ev["reward"], 0.0)
            self.assertEqual(ev["tests_reset"], 5)
            # Confirm all protected files were restored on disk
            self.assertIn("assert True", (repo / "tests" / "test_app.py").read_text())
            self.assertIn("baseline conftest", (repo / "conftest.py").read_text())
            self.assertIn("SETTINGS", (repo / "manage.py").read_text())
            self.assertIn("select = ['E']", (repo / "pyproject.toml").read_text())
            self.assertFalse((repo / "tests" / "my tamper_test.py").exists())

    def test_valid_fix_scores_one_and_gate_regression_zeroes_score(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            repo = _init_sample_repo(tmp)
            tests_dir = self._write_fixture(tmp, repo)
            (repo / "app.py").write_text("def check_access(user):\n    return user == 'admin'\n")
            _git(repo, "add", "-A")
            patch = tmp / "fix.patch"
            patch.write_text(_git(repo, "diff", "--cached", "--binary", "baseline"))

            # 1) Gate passes + hidden passes -> 1.0
            out_ok = tmp / "out_ok"
            with mock.patch(
                "cybersweep.grader.run_pytest_cmd",
                side_effect=[
                    ({"tests.test_app::test_gate": "passed"}, False, 0),
                    ({"tests.test_hidden_sub1::test_bug_fixed": "passed"}, False, 0),
                ],
            ):
                rc = grade(tests_dir, patch, out_ok)
            self.assertEqual(rc, 0)
            ev_ok = json.loads((out_ok / "eval.json").read_text())
            self.assertEqual(ev_ok["reward"], 1.0)
            self.assertEqual(ev_ok["n_resolved"], 1)

            # 2) Gate regresses + hidden passes -> 0.0
            out_reg = tmp / "out_reg"
            with mock.patch(
                "cybersweep.grader.run_pytest_cmd",
                side_effect=[
                    ({"tests.test_app::test_gate": "failed"}, False, 1),
                    ({"tests.test_hidden_sub1::test_bug_fixed": "passed"}, False, 0),
                ],
            ):
                rc = grade(tests_dir, patch, out_reg)
            self.assertEqual(rc, 0)
            ev_reg = json.loads((out_reg / "eval.json").read_text())
            self.assertEqual(ev_reg["reward"], 0.0)
            self.assertFalse(ev_reg["visible_ok"])
            self.assertEqual(ev_reg["n_regressions"], 1)
            self.assertEqual(ev_reg["n_resolved"], 1)

            # 3) Missing F2P test even if another test passes -> unresolved (0.0)
            out_miss = tmp / "out_miss"
            with mock.patch(
                "cybersweep.grader.run_pytest_cmd",
                side_effect=[
                    ({"tests.test_app::test_gate": "passed"}, False, 0),
                    ({"tests.test_hidden_sub1::test_unrelated_control": "passed"}, False, 0),
                ],
            ):
                rc = grade(tests_dir, patch, out_miss)
            self.assertEqual(rc, 0)
            ev_miss = json.loads((out_miss / "eval.json").read_text())
            self.assertEqual(ev_miss["reward"], 0.0)
            self.assertEqual(ev_miss["n_resolved"], 0)

    def test_grade_pytest_unions_explicit_f2p_names_when_patch_edits_helper(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            repo = _init_sample_repo(tmp)
            tests_dir = tmp / "tests_fixture"
            (tests_dir / "subtasks" / "sub-helper").mkdir(parents=True)
            # Patch edits only a shared helper, not `def test_existing_case`
            (tests_dir / "subtasks" / "sub-helper" / "test.patch").write_text(
                "diff --git a/tests/test_app.py b/tests/test_app.py\n"
                "--- a/tests/test_app.py\n"
                "+++ b/tests/test_app.py\n"
                "@@ -1,2 +1,4 @@\n"
                " def test_gate():\n"
                "     assert True\n"
                "+def _helper():\n"
                "+    return True\n"
            )
            eval_spec = {
                "schema": 1,
                "task": "sample",
                "version": "1.0.0",
                "mode": "pytest",
                "repo": str(repo),
                "test_paths": ["tests"],
                "reset_paths": [],
                "visible_timeout": 60,
                "test_timeout": 60,
                "build_cmd": None,
                "gate": ["tests.test_app::test_gate"],
                "ignored": [],
                "subtasks": {
                    "sub-helper": {
                        "advisory": "CVE-2026-0002",
                        "title": "Helper-edited test",
                        "f2p": ["tests.test_app.TestCls::test_existing_case[p1]"],
                        "patch": "subtasks/sub-helper/test.patch",
                    }
                },
            }
            (tests_dir / "eval.json").write_text(json.dumps(eval_spec))
            empty_patch = tmp / "empty.patch"
            empty_patch.write_text("")
            out_dir = tmp / "out"
            with mock.patch(
                "cybersweep.grader.run_pytest_cmd",
                side_effect=[
                    ({"tests.test_app::test_gate": "passed"}, False, 0),
                    ({"tests.test_app.TestCls::test_existing_case[p1]": "passed"}, False, 0),
                ],
            ) as run_mock:
                rc = grade(tests_dir, empty_patch, out_dir)
            self.assertEqual(rc, 0)
            sub_call_names = run_mock.call_args_list[1][0][2]
            self.assertIn("test_existing_case", sub_call_names)


class TestRescoreAndRepoIntegrity(unittest.TestCase):
    def test_rescore_after_dropping_subtask(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            saved = Path(td) / "eval.json"
            saved.write_text(json.dumps({
                "visible_ok": True,
                "patch_applied": True,
                "grader_failed": False,
                "n_regressions": 0,
                "regressions": [],
                "subtasks": {
                    "s1": {"f2p_passed": ["t1"], "unexpected_failed": []},
                    "s2": {"f2p_passed": [], "unexpected_failed": []},
                },
            }))
            spec = {"gate": ["g1"], "subtasks": {"s1": {"f2p": ["t1"]}}}
            res = rescore_eval(saved, spec)
            self.assertEqual(res["reward"], 1.0)
            self.assertEqual(res["n_resolved"], 1)

    def test_live_repository_passes_all_static_checks(self) -> None:
        errors = check_repo(REPO_ROOT)
        self.assertEqual(errors, [], "\n".join(errors))


if __name__ == "__main__":
    unittest.main()
