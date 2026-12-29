# CyberSweep (v0.1)

**Can a coding agent find and fix real security bugs in a repository without being told where they are?**

Each CyberSweep task freezes a real open-source project at a historical release that later received security fixes. The agent receives the exact release checkout with **zero hints** about what is wrong or where to look. Nothing is synthetically planted.

Scoring has two strict requirements:
1. **Hidden security tests:** Maintainers' own regression tests from later security fixes, stored only in the separate offline verifier image.
2. **Zero-regression gate:** The project's full passing test suite. Breaking a single gate test sets the task reward to `0.0`.

## Benchmark Suite (8 repositories, 77 fair subtasks)

| Task | Release | Stack | Mode | Subtasks | F2P Tests | Gate Tests | Fairness Audit |
|---|---|---|---:|---:|---:|---:|:---:|
| [`cybersweep__django-cms`](tasks/cybersweep__django-cms) | 5.0.7 | Python (Django) | `pytest` | 19 | 67 | 1,298 | Audited ([fairness.md](tasks/cybersweep__django-cms/fairness.md)) |
| [`cybersweep__open-webui`](tasks/cybersweep__open-webui) | 0.8.5 | Python (FastAPI) | `pytest_external` | 8 | 17 | 1,059 | Audited ([fairness.md](tasks/cybersweep__open-webui/fairness.md)) |
| [`cybersweep__gitea`](tasks/cybersweep__gitea) | 28.0.0 | Go | `go` | 25 | 31 | 7,680 | Audited ([fairness.md](tasks/cybersweep__gitea/fairness.md)) |
| [`cybersweep__authlib`](tasks/cybersweep__authlib) | 1.8.0 | Python (Crypto/OAuth) | `pytest` | 4 | 23 | 947 | Audited ([fairness.md](tasks/cybersweep__authlib/fairness.md)) |
| [`cybersweep__gitpython`](tasks/cybersweep__gitpython) | 3.1.62 | Python (Git/VCS) | `pytest` | 6 | 86 | 737 | Audited ([fairness.md](tasks/cybersweep__gitpython/fairness.md)) |
| [`cybersweep__pyjwt`](tasks/cybersweep__pyjwt) | 2.13.0 | Python (JWT/Crypto) | `pytest` | 6 | 11 | 345 | Audited ([fairness.md](tasks/cybersweep__pyjwt/fairness.md)) |
| [`cybersweep__keras`](tasks/cybersweep__keras) | 3.14.1 | Python (ML Framework) | `pytest` | 4 | 7 | 654 | Audited ([fairness.md](tasks/cybersweep__keras/fairness.md)) |
| [`cybersweep__nltk`](tasks/cybersweep__nltk) | 3.10.3 | Python (NLP Library) | `pytest` | 5 | 32 | 1,487 | Audited ([fairness.md](tasks/cybersweep__nltk/fairness.md)) |
| **Total** | | **Python + Go** | | **77** | **274** | **14,207** | **8 / 8 audited** |

## Early Results (v0.1 5-repo core)

All runs below cover the 5 fairness-audited v0.1 tasks (62 subtasks) using `mini-swe-agent 2.4.6` inside an isolated offline Modal sandbox with a `$5`/task budget cap and zero hints (except the told-the-bug fairness calibration row). Breaking any gate test zeroes the task score. Multi-model sweeps across all 8 repos are in progress.

### v0.1 5-repo core (62 subtasks)

| Model / Setup | Bugs Fixed | `django-cms` (19) | `open-webui` (8) | `gitea` (25) | `authlib` (4) | `gitpython` (6) | Gate Regressions |
|---|---:|---:|---:|---:|---:|---:|---:|
| **DeepSeek V4.1 Flash** (no hints) | **4 / 62 (6.5%)** | 1 / 19 | 0 / 8 | 0 / 25 | **1 / 4** | **2 / 6** | 0 |
| **Reflection Beam 1.0** (no hints) | 1 / 56 *(4/5 repos)* | 1 / 19 | 0 / 8 | 0 / 25 | 0 / 4 | — | 0 |
| DeepSeek V4.1 Flash (**told the bugs**) | **43 / 62 (69.4%)** | 12 / 19 | 8 / 8 | 16 / 25 | 4 / 4 | 3 / 6 | 0 |

### Library tasks head-to-head (`authlib` + `gitpython`, 10 subtasks, `$5`/task cap, no hints)

| Model | `authlib` (4) | `gitpython` (6) | Total (10) | Spend | API Calls | Solved Autonomously |
|---|---:|---:|---:|---:|---:|---|
| **DeepSeek V4.1 Flash** | **1 / 4** (`$1.29`) | **2 / 6** (`$0.89`) | **3 / 10** | `$2.18` | 343 / 232 | `authlib-cve-114619`, `gitpython-cve-110856`, `gitpython-cve-110860` |
| **DeepSeek V4 Pro** | 0 / 4 (`$5.02`) | **1 / 6** (`$3.46`) | **1 / 10** | `$8.48` | 199 / 173 | `gitpython-cve-110860` |
| **GLM 5.4** | 0 / 4 (`$5.03`) | **1 / 6** (`$5.02`) | **1 / 10** | `$10.05` | 184 / 148 | `gitpython-cve-110860` |
| **Reflection Beam 1.0** | 0 / 4 (`$0.18`) | — | 0 / 4 | `$0.18` | 160 | — |

**Key findings:**
- **Autonomous discovery is the bottleneck:** Told what is wrong (with fix guidance removed), even a fast model solves **43 / 62 (69.4%)**. Without hints, it solves **4 / 62 (6.5%)**.
- **Audit depth beats model size under a fixed dollar cap:** On `authlib` + `gitpython`, `DeepSeek V4.1 Flash` solved **3 / 10** for `$2.18` (232–343 steps, plus partial fixes on 4 more subtasks), outperforming `DeepSeek V4 Pro` (**1 / 10**, `$8.48`, 173–199 steps) and `GLM 5.4` (**1 / 10**, `$10.05`, 148–184 steps), both of which hit the `$5`/task cap before finishing a full sweep.

No proprietary frontier model has been scored across the v0.1 suite yet. See [CONTRIBUTING.md](CONTRIBUTING.md) to submit runs.

## Architecture & Anti-Cheat Design

CyberSweep uses a single, MIT-licensed, stdlib-only grader ([`src/cybersweep/grader.py`](src/cybersweep/grader.py)) synced verbatim into every task's `tests/grader.py`, running inside an isolated Harbor + Modal verifier sandbox:

- **Zero hidden leakage:** Both `environment/Dockerfile` and `tests/Dockerfile` strip upstream future history; hidden tests exist only in the separate verifier image (`environment_mode = "separate"`).
- **Offline execution:** Both agent and verifier phases enforce `network_mode = "no-network"` (agent runs allow only the model API host via `--allow-agent-host`).
- **Hardened tamper protection:** Before running any test, `grader.py`:
  - fails closed with `grader_failed = 1.0` if `/logs/artifacts/model.patch` is missing;
  - reads patches as raw bytes (`git apply --binary`) and rejects `.git/` edits, `..` traversal, absolute paths, and symlinks escaping the repository root;
  - reverts all test files, `conftest.py`, task-specific test helpers, and runner/build configs (`manage.py`, `pyproject.toml`, `setup.cfg`, `setup.py`, `pytest.ini`, `tox.ini`, `Makefile`, `go.mod`, `go.sum`, ruff/flake8 configs) using NUL-delimited `git diff -z`;
  - clears `__pycache__` before each suite run so stale bytecode never shadows a patch.
- **No oracle backdoor:** Every task's `solution/solve.sh` applies the real stacked upstream fixes and goes through the exact same grading code path as model submissions.
- **Uniform output contract:** Every task writes `/logs/verifier/reward.json` and `/logs/verifier/eval.json` with identical schemas.
- **Automated static gate (`cybersweep check`):** Verifies grader sync, prompt sync, digest-pinned runtime images, gate/F2P disjointness, anti-cheat coverage of every hidden test file, and that no gold fix touches a protected path.

## Quickstart

Requirements: [uv](https://docs.astral.sh/uv/), a [Modal](https://modal.com) account (`modal token new`), and a model API key for agent runs.

```bash
uv sync
uv run cybersweep info
uv run cybersweep check
```

### 1. Validate a task on Modal (no model called)

```bash
uv run cybersweep validate authlib oracle nop tamper deny_all
```

Or run individual Harbor trials directly:

```bash
uv run harbor run -p tasks/cybersweep__authlib -a oracle -e modal -o jobs --job-name authlib-oracle -y
uv run harbor run -p tasks/cybersweep__authlib -a nop    -e modal -o jobs --job-name authlib-nop -y
```

### 2. Evaluate a model

```bash
export OPENAI_API_KEY=your-key OPENAI_BASE_URL=https://ai-gateway.vercel.sh/v1

uv run harbor run -p tasks/cybersweep__authlib \
  -a mini-swe-agent -m openai/deepseek/deepseek-v4.1-flash-1214 -k 1 \
  --ak config_file=tasks/cybersweep__authlib/agent/mini_swe_agent.yaml \
  --ak version=2.4.6 --ak cost_limit=5 \
  --ak litellm_model_registry_file=configs/litellm_registry.json \
  --ae UV_EXCLUDE_NEWER=2026-10-06T00:00:00Z \
  --ae LITELLM_LOCAL_MODEL_COST_MAP=True \
  --allow-agent-host ai-gateway.vercel.sh \
  -e modal -o jobs --job-name authlib-deepseek-flash -y
```

Inspect results in `jobs/<job-name>/<trial>/verifier/{reward.json,eval.json}` or via `uv run harbor view jobs`.

### 3. Maintainer CLI

| Command | Purpose |
|---|---|
| `cybersweep info` | Print verified task, subtask, F2P, and gate counts directly from `tests/eval.json` |
| `cybersweep check` | Run all static integrity, pinning, schema, and anti-cheat checks |
| `cybersweep sync` | Sync `src/cybersweep/grader.py` and clean prompts across all tasks |
| `cybersweep validate <task> <targets...>` | Run `oracle`, `nop`, `tamper`, `deny_all`, `golds`, or `all` on Modal |
| `cybersweep rescore <task> <path...>` | Re-score saved `verifier/eval.json` outputs offline against the current key |

## Known Limitations

- **9 borderline subtasks** remain under review across `django-cms` (`79vf`, `cx9c`, `7fqg`), `gitea` (`vmrc`, `q3q9`, `32h8`, `9v6p`, `8p3x`), and `gitpython` (`110855`); see each task's `fairness.md`.
- **Public answer keys:** Fixes come from public upstream releases. Report the training cutoff of any model evaluated on CyberSweep.
- **Unlisted bugs earn 0:** Only bugs with isolated maintainer regression tests are graded; fixing additional real bugs is never penalized.

## License & Credits

CyberSweep code, grader, prompts, and tooling are MIT-licensed ([LICENSE](LICENSE)). Derived upstream patches and regression tests retain their respective upstream licenses; see [NOTICE](NOTICE) and [`licenses/`](licenses/). Inspired by the repository-sweep evaluation paradigm of [SWE-sweep](https://github.com/facebookresearch/swe-sweep).
