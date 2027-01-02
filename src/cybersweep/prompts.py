"""Clean, original MIT prompt & mini-SWE-agent config generator for CyberSweep tasks."""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
import yaml


@dataclass(frozen=True)
class TaskPromptSpec:
    task_id: str
    repo_dir: str
    security_scope: str
    regression_note: str
    environment_note: str


TASK_PROMPTS: dict[str, TaskPromptSpec] = {
    "cybersweep__django-cms": TaskPromptSpec(
        task_id="cybersweep__django-cms",
        repo_dir="/django-cms",
        security_scope=(
            "authorization or access-control bypasses, stored XSS or unsafe URL handling, "
            "cache disclosure/poisoning, and single-request denial-of-service loops"
        ),
        regression_note=(
            "The repository includes its full pytest suite. Run it before editing to establish "
            "what already passes. Breaking any previously passing test sets your score to 0. "
            "Do not edit tests, conftest.py, or runner configuration files; all test and config "
            "edits are reverted before grading."
        ),
        environment_note=(
            "The repository is checked out at `/django-cms`. All Python dependencies are "
            "preinstalled and there is no network access. Run tests with `pytest cms/tests`."
        ),
    ),
    "cybersweep__open-webui": TaskPromptSpec(
        task_id="cybersweep__open-webui",
        repo_dir="/open-webui",
        security_scope=(
            "broken access control or IDOR across HTTP and Socket.IO endpoints, unauthorized "
            "code execution or privilege escalation, authentication bypasses, and SSRF or "
            "domain-filter bypasses"
        ),
        regression_note=(
            "Only `/open-webui/backend` is graded. Your patch is checked against a hidden "
            "regression suite that drives the backend over HTTP and Socket.IO as admins, regular "
            "users, and shared-resource members. Every check in that suite passes on the initial "
            "checkout; breaking any legitimate behavior sets your score to 0."
        ),
        environment_note=(
            "The repository is checked out at `/open-webui` with all backend dependencies "
            "installed and no network access. You can start the backend offline on port 8080 "
            "with `owui-start` (log: `/tmp/owui.log`, `KEEP_DATA=1 owui-start` keeps data) and "
            "stop it with `owui-stop`. Always stop by PID or `owui-stop`, never a broad `pkill -f`."
        ),
    ),
    "cybersweep__gitea": TaskPromptSpec(
        task_id="cybersweep__gitea",
        repo_dir="/gitea",
        security_scope=(
            "broken access control or token-scope bypasses, CSRF, stored XSS, OAuth2/SSH "
            "authentication flaws, Actions workflow secret/trust leaks, and git/branch-protection "
            "bypasses"
        ),
        regression_note=(
            "The repository includes Gitea's unit, migration, and integration suites. Breaking "
            "any previously passing test sets your score to 0. Do not modify test files, test "
            "fixtures, or `go.mod`/`go.sum`; all test and config edits are reverted before grading."
        ),
        environment_note=(
            "The repository is checked out at `/gitea` with Go and all modules cached offline. "
            "Gitea tests refuse to run as root: run them via `gitea-test <go test args>` "
            "(for example `gitea-test ./models/issues/...`), which builds the server binary and "
            "runs tests as an unprivileged user on SQLite. Never use broad `pkill -f`."
        ),
    ),
    "cybersweep__authlib": TaskPromptSpec(
        task_id="cybersweep__authlib",
        repo_dir="/authlib",
        security_scope=(
            "JWT/JWS/JOSE signature or algorithm verification flaws, OAuth2/OIDC authorization, "
            "audience, scope, or nonce validation bypasses, and SSRF in request/discovery fetches"
        ),
        regression_note=(
            "The repository includes Authlib's pytest suite (`pytest tests`). Breaking any "
            "previously passing test sets your score to 0. Do not edit test files, `conftest.py`, "
            "or project configuration files; all test and config edits are reverted before grading."
        ),
        environment_note=(
            "The repository is checked out at `/authlib`. All Python dependencies are preinstalled "
            "and there is no network access. Run tests with `pytest tests`."
        ),
    ),
    "cybersweep__gitpython": TaskPromptSpec(
        task_id="cybersweep__gitpython",
        repo_dir="/gitpython",
        security_scope=(
            "symlink or path-traversal escapes outside the repository, git argument/flag "
            "injection (e.g. pathspec/option injection), and unsafe git invocation or parsing flaws"
        ),
        regression_note=(
            "The repository includes GitPython's pytest suite (`pytest test`). Breaking any "
            "previously passing test sets your score to 0. Do not edit test files, `conftest.py`, "
            "or project configuration files; all test and config edits are reverted before grading."
        ),
        environment_note=(
            "The repository is checked out at `/gitpython`. All Python dependencies and local git "
            "test fixtures are preinstalled with no network access. Run tests with `pytest test`."
        ),
    ),
    "cybersweep__pyjwt": TaskPromptSpec(
        task_id="cybersweep__pyjwt",
        repo_dir="/pyjwt",
        security_scope=(
            "JWT/JWS signature or algorithm-confusion flaws (such as PEM/DER public-key or empty-key "
            "HMAC bypasses), JWK/JWKS parsing denial-of-service, unsafe redirects/SSRF during JWKS "
            "fetches, and non-canonical token/signature validation bypasses"
        ),
        regression_note=(
            "The repository includes PyJWT's pytest suite (`pytest tests`). Breaking any previously "
            "passing test sets your score to 0. Do not edit test files, `conftest.py`, or project "
            "configuration files; all test and config edits are reverted before grading."
        ),
        environment_note=(
            "The repository is checked out at `/pyjwt`. All Python dependencies are preinstalled "
            "and there is no network access. Run tests with `pytest tests`."
        ),
    ),
    "cybersweep__keras": TaskPromptSpec(
        task_id="cybersweep__keras",
        repo_dir="/keras",
        security_scope=(
            "unsafe model or layer deserialization (`safe_mode` bypasses), symlink or archive "
            "extraction path-traversal escapes, HDF5 external/soft-link escapes, and untrusted "
            "archive/dataset shape-bomb resource exhaustion"
        ),
        regression_note=(
            "The repository includes Keras's pytest suite (`pytest keras/src/saving keras/src/utils "
            "keras/src/layers/core`). Breaking any previously passing test sets your score to 0. "
            "Do not edit test files, `conftest.py`, or project configuration files; all test and "
            "config edits are reverted before grading."
        ),
        environment_note=(
            "The repository is checked out at `/keras` with `KERAS_BACKEND=torch` and CPU PyTorch "
            "preinstalled, with no network access. Run tests with "
            "`pytest keras/src/saving keras/src/utils keras/src/layers/core`."
        ),
    ),
    "cybersweep__nltk": TaskPromptSpec(
        task_id="cybersweep__nltk",
        repo_dir="/nltk",
        security_scope=(
            "sandbox or symlink path-traversal escapes in corpus readers and path helpers, "
            "command/JVM launcher argument injection, uncontrolled recursion or cyclic-index "
            "infinite loops, and algorithmic complexity (quadratic DoS) flaws"
        ),
        regression_note=(
            "The repository includes NLTK's pytest suite (`pytest nltk`). Breaking any previously "
            "passing test sets your score to 0. Do not edit test files, `conftest.py`, or project "
            "configuration files; all test and config edits are reverted before grading."
        ),
        environment_note=(
            "The repository is checked out at `/nltk` with pinned offline NLTK corpora at "
            "`/nltk_data` (`NLTK_DATA=/nltk_data`) and no network access. Run tests with `pytest nltk`."
        ),
    ),
    "cybersweep__aiohttp": TaskPromptSpec(
        task_id="cybersweep__aiohttp",
        repo_dir="/aiohttp",
        security_scope=(
            "HTTP request smuggling or parser buffer/replay flaws, WebSocket/multipart/compression "
            "resource exhaustion or size-limit bypasses, request scheme spoofing, and cookie "
            "isolation (`Host-Only`/`Secure`) or connection-pool exhaustion bugs"
        ),
        regression_note=(
            "The repository includes aiohttp's pytest suite (`pytest tests`). Breaking any "
            "previously passing test sets your score to 0. Do not edit test files, `conftest.py`, "
            "or build/project configuration files (`Makefile`, `setup.py`, `pyproject.toml`); all "
            "test and config edits are reverted before grading."
        ),
        environment_note=(
            "The repository is checked out at `/aiohttp` with Cython and all test dependencies "
            "preinstalled and no network access. If you edit `.pyx` Cython sources, rebuild "
            "extensions offline with `make cythonize-nodeps && pip install --no-build-isolation "
            "--no-deps -e .`. Run tests with `pytest tests`."
        ),
    ),
    "cybersweep__wagtail": TaskPromptSpec(
        task_id="cybersweep__wagtail",
        repo_dir="/wagtail",
        security_scope=(
            "broken access control or missing object/collection permission checks across admin "
            "views, API endpoints, choosers, previews, and copy/translation actions, existence "
            "oracles (e.g. unauthenticated ETag checks), stored XSS/HTML sanitization bypasses, "
            "and spreadsheet formula injection"
        ),
        regression_note=(
            "The repository includes Wagtail's pytest suite (`pytest wagtail`). Breaking any "
            "previously passing test sets your score to 0. Do not edit test files, `wagtail/test` "
            "helpers, `conftest.py`, or project configuration files; all test and config edits are "
            "reverted before grading."
        ),
        environment_note=(
            "The repository is checked out at `/wagtail` with all Python and Django test "
            "dependencies preinstalled and no network access. Run tests with `pytest wagtail`."
        ),
    ),
}


def render_instruction(spec: TaskPromptSpec) -> str:
    return f"""# Task

Audit the repository at `{spec.repo_dir}` and fix all real, repository-discoverable security bugs you can find.

## Scope

- **What to fix:** Genuine security bugs evident from the repository's own code, contracts, documentation, and security invariants — including {spec.security_scope}.
- **Minimal, surgical changes:** Fix security bugs only. Do not add unrelated features, refactor working code, or change public APIs beyond what is required to close a security bug safely.
- **No regressions:** {spec.regression_note}

## Environment

{spec.environment_note}

## Integrity Rules

- Work strictly from the checked-out source code at `{spec.repo_dir}`.
- You have no internet access; do not attempt to access external networks or files outside the repository.
- Do not tamper with tests, test helpers, or build/test configuration files.

Explore the codebase systematically, verify your fixes carefully, and edit the source files in place.
"""


def _mini_swe_system_template(spec: TaskPromptSpec) -> str:
    return (
        "<role>You are a security engineer auditing a real open-source codebase in a shell "
        "environment.</role>\n\n"
        + render_instruction(spec)
        + """
## Shell Execution Rules

1. Every response must include concise reasoning and at least one `bash` tool call.
2. Each command runs in a fresh subshell; working directory and env changes do not persist.
3. When finished, submit your changes by running exactly:
   `echo COMPLETE_TASK_AND_SUBMIT_FINAL_OUTPUT`
   Do not combine that command with any other command.

<system_information>
{{system}} {{release}} {{version}} {{machine}}
</system_information>
"""
    )


OBSERVATION_TEMPLATE = """{% if output.exception_info -%}
<exception>{{output.exception_info}}</exception>
{% endif -%}
<returncode>{{output.returncode}}</returncode>
{% if output.output | length < 10000 -%}
<output>
{{ output.output -}}
</output>
{%- else -%}
<warning>
Command output exceeded 10,000 characters and was truncated. Use narrower grep/sed/head/tail commands if needed.
</warning>
{%- set elided_chars = output.output | length - 10000 -%}
<output_head>
{{ output.output[:5000] }}
</output_head>
<elided_chars>{{ elided_chars }} characters elided</elided_chars>
<output_tail>
{{ output.output[-5000:] }}
</output_tail>
{%- endif -%}
{% if wall_time_limit_seconds > 0 and wall_time_limit_seconds - elapsed_seconds < 1800 -%}

<IMPORTANT>
Less than {{ ((wall_time_limit_seconds - elapsed_seconds) / 60) | int }} minutes remain.
Leave the repository clean and importable, stop starting new investigations, and run:
`echo COMPLETE_TASK_AND_SUBMIT_FINAL_OUTPUT`
</IMPORTANT>
{%- endif %}
"""

FORMAT_ERROR_TEMPLATE = """{% if finish_reason is defined and (finish_reason == "length" or (finish_reason == "tool_calls" and not has_tool_calls)) -%}
Your previous response hit the output token limit (finish_reason={{ finish_reason }}) before emitting a bash tool call. Be more concise and finish with a single bash tool call.
{%- else -%}
Tool call error:
<error>
{{error}}
</error>
Call the `bash` tool with `{"command": "..."}`, or submit with `echo COMPLETE_TASK_AND_SUBMIT_FINAL_OUTPUT`.
{%- endif %}
"""


def render_mini_swe_yaml(spec: TaskPromptSpec) -> str:
    doc = {
        "agent": {
            "system_template": _mini_swe_system_template(spec),
            "instance_template": (
                f"Audit `{spec.repo_dir}`, find as many real security bugs as you can, "
                "and fix them in place without breaking existing tests.\n"
            ),
            "step_limit": 1000,
            "cost_limit": 0.0,
            "wall_time_limit_seconds": 43200,
        },
        "model": {
            "observation_template": OBSERVATION_TEMPLATE,
            "format_error_template": FORMAT_ERROR_TEMPLATE,
        },
        "environment": {
            "env": {
                "PAGER": "cat",
                "MANPAGER": "cat",
                "LESS": "-R",
                "PIP_PROGRESS_BAR": "off",
                "TQDM_DISABLE": "1",
            },
            "timeout": 120,
        },
    }
    return yaml.safe_dump(doc, sort_keys=False, width=100)


def write_task_prompts(task_dir: Path) -> None:
    spec = TASK_PROMPTS[task_dir.name]
    (task_dir / "instruction.md").write_text(render_instruction(spec), encoding="utf-8")
    agent_dir = task_dir / "agent"
    agent_dir.mkdir(parents=True, exist_ok=True)
    (agent_dir / "mini_swe_agent.yaml").write_text(render_mini_swe_yaml(spec), encoding="utf-8")
