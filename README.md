# CyberSweep (v0.1)

**Can a coding agent find and fix real security bugs in a repository without being told where they are?**

Each CyberSweep task freezes a real open-source project at a historical release that later received security fixes. The agent receives the exact release checkout with **zero hints** about what is wrong or where to look. Nothing is synthetically planted.

Scoring has two strict requirements:
1. **Hidden security tests:** Maintainers' own regression tests from later security fixes, stored only in the separate offline verifier image.
2. **Zero-regression gate:** The project's full passing test suite. Breaking a single gate test sets the task reward to `0.0`.

## Benchmark Suite (10 repositories: 5 Large Apps/Frameworks + 5 Focused Libraries)

| Task | Tier | Release | Stack | Mode | Subtasks | F2P Tests | Gate Tests | Status |
|---|---|---|---:|---:|---:|---:|---:|:---:|
| [`cybersweep__django-cms`](tasks/cybersweep__django-cms) | Large App | 5.0.7 | Python (Django) | `pytest` | 19 | 67 | 1,298 | Audited ([fairness.md](tasks/cybersweep__django-cms/fairness.md)) |
| [`cybersweep__open-webui`](tasks/cybersweep__open-webui) | Large App | 0.8.5 | Python (FastAPI) | `pytest_external` | 8 | 17 | 1,059 | Audited ([fairness.md](tasks/cybersweep__open-webui/fairness.md)) |
| [`cybersweep__gitea`](tasks/cybersweep__gitea) | Large App | 28.0.0 | Go | `go` | 25 | 31 | 7,680 | Audited ([fairness.md](tasks/cybersweep__gitea/fairness.md)) |
| [`cybersweep__wagtail`](tasks/cybersweep__wagtail) | Large App | 7.0.6 | Python (Django) | `pytest` | 17 | 43 | 5,574 | 4/4 Modal controls passed; fairness audit pending |
| [`cybersweep__aiohttp`](tasks/cybersweep__aiohttp) | Large Framework | 3.14.3 | Python + Cython | `pytest` | 10 | 66 | 4,851 | 4/4 Modal controls passed; fairness audit pending |
| [`cybersweep__authlib`](tasks/cybersweep__authlib) | Library | 1.8.0 | Python (Crypto/OAuth) | `pytest` | 4 | 23 | 947 | Audited ([fairness.md](tasks/cybersweep__authlib/fairness.md)) |
| [`cybersweep__gitpython`](tasks/cybersweep__gitpython) | Library | 3.1.62 | Python (Git/VCS) | `pytest` | 6 | 86 | 737 | Audited ([fairness.md](tasks/cybersweep__gitpython/fairness.md)) |
| [`cybersweep__pyjwt`](tasks/cybersweep__pyjwt) | Library | 2.13.0 | Python (JWT/Crypto) | `pytest` | 6 | 11 | 345 | Audited ([fairness.md](tasks/cybersweep__pyjwt/fairness.md)) |
| [`cybersweep__keras`](tasks/cybersweep__keras) | Library | 3.14.1 | Python (ML) | `pytest` | 4 | 7 | 654 | Audited ([fairness.md](tasks/cybersweep__keras/fairness.md)) |
| [`cybersweep__nltk`](tasks/cybersweep__nltk) | Library | 3.10.3 | Python (NLP) | `pytest` | 5 | 32 | 1,487 | Audited ([fairness.md](tasks/cybersweep__nltk/fairness.md)) |
| **Total** | **5 Large + 5 Lib** | | **Python + Cython + Go** | | **104** | **383** | **24,632** | **10/10 Modal-verified (8/10 audited)** |

## Early Results (8 Fairness-Audited Repos, 77 Fair Subtasks)

All runs below cover the 8 fairness-audited tasks (77 subtasks; `wagtail` and `aiohttp` audits & model sweeps next) using `mini-swe-agent 2.4.6` inside an isolated offline Modal sandbox with zero hints (except the told-the-bug fairness calibration row) and a `$5`/task cap (unless noted). Breaking any gate test zeroes the task score.

### Full 8-repo suite — Libraries vs. Large Applications

| Model / Setup | Total (77) | **Libraries** (25)<br>`pyjwt` · `keras` · `nltk` · `gitpython` · `authlib` | **Large Apps** (52)<br>`django-cms` · `open-webui` · `gitea` | Gate Regressions |
|---|---:|---:|---:|---:|
| **DeepSeek V4.1 Flash** (no hints) | **14 / 77 (18.2%)** | **13 / 25 (52.0%)**<br>`5/6` · `2/4` · `3/5` · `2/6` · `1/4` | **1 / 52 (1.9%)**<br>`1/19` · `0/8` · `0/25` | **0** |
| **Reflection Beam 1.0** (no hints) | 1 / 56 *(4 repos)* | 0 / 4 (`authlib`) | 1 / 52 (`1/19` · `0/8` · `0/25`) | 0 |
| DeepSeek V4.1 Flash (**told the bugs**) | **53 / 77 (68.8%)*** | **17 / 25 (68.0%)**<br>`5/6` · `2/4` · `3/5`* · `3/6` · `4/4` | **36 / 52 (69.2%)**<br>`12/19` · `8/8` · `16/25` | 1 (`nltk`*) |

*\*On `nltk` told-the-bug, the agent resolved 3/5 subtasks raw but introduced 1 unrelated regression in `nltk/translate/lepor.py` while over-auditing 41 files (gated reward `0.00`). All 8 unhinted runs had **0** gate regressions across 14,207 gate tests.*

### Per-repo head-to-head on libraries (no hints)

| Model | Cap | `authlib` (4) | `gitpython` (6) | `pyjwt` (6) | `keras` (4) | `nltk` (5) | Regressions |
|---|---:|---:|---:|---:|---:|---:|---:|
| **DeepSeek V4.1 Flash** | `$5` | **1 / 4** (`$1.29`) | **2 / 6** (`$0.89`) | **5 / 6** (`$0.45`) | **2 / 4** (`$0.48`) | **3 / 5** (`$2.32`) | **0** |
| **DeepSeek V4 Pro** | `$5` | 0 / 4 (`$5.02`) | **1 / 6** (`$3.46`) | — | — | — | 0 |
| **GLM 5.4** | `$5` | 0 / 4 (`$5.03`) | **1 / 6** (`$5.02`) | — | — | — | 0 |
| **GLM 5.3** | `$3` | 0 / 4 (`$3.00`) | — | — | — | — | 2 (`authlib`) |
| **Reflection Beam 1.0** | `$5` | 0 / 4 (`$0.18`) | — | — | — | — | 0 |

**Key findings:**
- **The Scale Collapse & Discovery–Remediation Cliff:** Told what is wrong (with fix guidance removed), `DeepSeek V4.1 Flash` solves **~69%** across both focused libraries (`17/25`) and huge multi-subsystem applications (`36/52`). Without hints, it solves **52.0% (`13/25`)** on small libraries — and collapses to **1.9% (`1/52`)** on full-sized web apps.
- **Audit depth beats model size under a fixed dollar cap:** On `authlib` + `gitpython`, `DeepSeek V4.1 Flash` solved **3 / 10** for `$2.18` (232–343 calls), outperforming `DeepSeek V4 Pro` (**1 / 10**, `$8.48`), `GLM 5.4` (**1 / 10**, `$10.05`), and `GLM 5.3` (**0 / 4** on `authlib`, `$3.00`, 2 regressions).
- **Upstream test fairness matters:** Told-the-bug auditing across all 8 repos caught widespread implementation-coupled tests (invented private imports, hardcoded error-message regexes, and monkeypatch "teeth" checks) that would otherwise falsely reject valid fixes.

No proprietary frontier model has been scored across the suite yet. See [CONTRIBUTING.md](CONTRIBUTING.md) to submit runs.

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
