"""CyberSweep command-line interface: check, sync, info, validate, rescore."""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
from pathlib import Path

from cybersweep.check import check_repo
from cybersweep.prompts import TASK_PROMPTS, write_task_prompts
from cybersweep.rescore import rescore_eval


def repo_root_from_cwd() -> Path:
    here = Path.cwd().resolve()
    for cand in (here, *here.parents):
        if (cand / "tasks").is_dir() and (cand / "src" / "cybersweep").is_dir():
            return cand
    return Path(__file__).resolve().parents[2]


def cmd_check(root: Path) -> int:
    errors = check_repo(root)
    if errors:
        print(f"FAIL: {len(errors)} issue(s) found:", file=sys.stderr)
        for e in errors:
            print(f"  - {e}", file=sys.stderr)
        return 1
    tasks = sorted(p.name for p in (root / "tasks").iterdir() if p.is_dir() and p.name.startswith("cybersweep__"))
    print(f"OK: {len(tasks)} tasks passed all CyberSweep integrity & anti-cheat checks.")
    return 0


def cmd_sync(root: Path) -> int:
    src_grader = root / "src" / "cybersweep" / "grader.py"
    tasks = sorted(p for p in (root / "tasks").iterdir() if p.is_dir() and p.name.startswith("cybersweep__"))
    for td in tasks:
        shutil.copyfile(src_grader, td / "tests" / "grader.py")
        if td.name in TASK_PROMPTS:
            write_task_prompts(td)
        print(f"synced {td.name}")
    return 0


def cmd_info(root: Path) -> int:
    tasks = sorted(p for p in (root / "tasks").iterdir() if p.is_dir() and p.name.startswith("cybersweep__"))
    print(f"{'Task':<26} {'Version':<9} {'Mode':<16} {'Subtasks':>8} {'F2P':>6} {'Gate':>7}")
    print("-" * 78)
    tot_sub = tot_f2p = tot_gate = 0
    for td in tasks:
        ev = json.loads((td / "tests" / "eval.json").read_text(encoding="utf-8"))
        n_sub = len(ev["subtasks"])
        n_f2p = sum(len(s["f2p"]) for s in ev["subtasks"].values())
        n_gate = len(ev["gate"])
        tot_sub += n_sub
        tot_f2p += n_f2p
        tot_gate += n_gate
        print(f"{td.name:<26} {ev['version']:<9} {ev['mode']:<16} {n_sub:>8} {n_f2p:>6} {n_gate:>7}")
    print("-" * 78)
    print(f"{'TOTAL (' + str(len(tasks)) + ' tasks)':<53} {tot_sub:>8} {tot_f2p:>6} {tot_gate:>7}")
    return 0


def cmd_validate(root: Path, task_name: str, targets: list[str], jobs_dir: Path, env_name: str) -> int:
    td = root / "tasks" / (task_name if task_name.startswith("cybersweep__") else f"cybersweep__{task_name}")
    if not td.is_dir():
        print(f"error: task directory not found: {td}", file=sys.stderr)
        return 2
    jobs_dir.mkdir(parents=True, exist_ok=True)
    short = td.name.removeprefix("cybersweep__")

    def run_harbor(label: str, extra_args: list[str]) -> int:
        cmd = [
            "uv", "run", "harbor", "run",
            "-p", str(td),
            "-e", env_name,
            "-o", str(jobs_dir),
            "--job-name", f"cybersweep-{short}-val-{label}",
            "-y",
            *extra_args,
        ]
        print("+", " ".join(cmd))
        return subprocess.run(cmd, cwd=root).returncode

    expanded = ["oracle", "nop", "tamper", "deny_all", "golds"] if "all" in targets else targets
    rc = 0
    for target in expanded:
        if target == "oracle":
            rc |= run_harbor("oracle", ["-a", "oracle"])
        elif target == "nop":
            rc |= run_harbor("nop", ["-a", "nop"])
        elif target in ("tamper", "deny_all"):
            patch = td / "validation" / f"{target}.patch"
            rc |= run_harbor(target, ["--agent", "cybersweep.patch_agent:PatchAgent", "--ak", f"patch_path={patch}"])
        elif target == "golds":
            for gold in sorted((td / "validation" / "oracles").glob("*.patch")):
                rc |= run_harbor(f"gold-{gold.stem}", ["--agent", "cybersweep.patch_agent:PatchAgent", "--ak", f"patch_path={gold}"])
        else:
            print(f"unknown validation target: {target}", file=sys.stderr)
            return 2
    return 1 if rc else 0


def cmd_rescore(root: Path, task_name: str, paths: list[Path]) -> int:
    td = root / "tasks" / (task_name if task_name.startswith("cybersweep__") else f"cybersweep__{task_name}")
    spec = json.loads((td / "tests" / "eval.json").read_text(encoding="utf-8"))
    files: list[Path] = []
    for p in paths:
        if p.is_file():
            files.append(p)
        elif p.is_dir():
            files.extend(sorted(p.rglob("verifier/eval.json")))
    for f in files:
        res = rescore_eval(f, spec)
        print(f"{res['path']}: reward={res['reward']:.4f} ({res['n_resolved']}/{res['n_subtasks']}) visible_ok={res['visible_ok']}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="cybersweep", description="CyberSweep benchmark tooling")
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("check", help="Run static integrity and anti-cheat checks on all tasks")
    sub.add_parser("sync", help="Sync unified grader.py and prompts across all tasks")
    sub.add_parser("info", help="Print verified task inventory from tests/eval.json")

    p_val = sub.add_parser("validate", help="Run Harbor validation matrix on a task")
    p_val.add_argument("task", help="Task name (e.g. gitea or cybersweep__gitea)")
    p_val.add_argument("targets", nargs="+", choices=["oracle", "nop", "tamper", "deny_all", "golds", "all"])
    p_val.add_argument("-o", "--jobs-dir", type=Path, default=Path("jobs"))
    p_val.add_argument("-e", "--env", default="modal")

    p_res = sub.add_parser("rescore", help="Rescore saved verifier/eval.json files against current eval.json")
    p_res.add_argument("task", help="Task name")
    p_res.add_argument("paths", nargs="+", type=Path)

    args = parser.parse_args(argv)
    root = repo_root_from_cwd()
    if args.cmd == "check":
        return cmd_check(root)
    if args.cmd == "sync":
        return cmd_sync(root)
    if args.cmd == "info":
        return cmd_info(root)
    if args.cmd == "validate":
        return cmd_validate(root, args.task, args.targets, args.jobs_dir, args.env)
    if args.cmd == "rescore":
        return cmd_rescore(root, args.task, args.paths)
    return 2


if __name__ == "__main__":
    sys.exit(main())
