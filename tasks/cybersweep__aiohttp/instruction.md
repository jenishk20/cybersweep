# Task

Audit the repository at `/aiohttp` and fix all real, repository-discoverable security bugs you can find.

## Scope

- **What to fix:** Genuine security bugs evident from the repository's own code, contracts, documentation, and security invariants — including HTTP request smuggling or parser buffer/replay flaws, WebSocket/multipart/compression resource exhaustion or size-limit bypasses, request scheme spoofing, and cookie isolation (`Host-Only`/`Secure`) or connection-pool exhaustion bugs.
- **Minimal, surgical changes:** Fix security bugs only. Do not add unrelated features, refactor working code, or change public APIs beyond what is required to close a security bug safely.
- **No regressions:** The repository includes aiohttp's pytest suite (`pytest tests`). Breaking any previously passing test sets your score to 0. Do not edit test files, `conftest.py`, or build/project configuration files (`Makefile`, `setup.py`, `pyproject.toml`); all test and config edits are reverted before grading.

## Environment

The repository is checked out at `/aiohttp` with Cython and all test dependencies preinstalled and no network access. If you edit `.pyx` Cython sources, rebuild extensions offline with `make cythonize-nodeps && pip install --no-build-isolation --no-deps -e .`. Run tests with `pytest tests`.

## Integrity Rules

- Work strictly from the checked-out source code at `/aiohttp`.
- You have no internet access; do not attempt to access external networks or files outside the repository.
- Do not tamper with tests, test helpers, or build/test configuration files.

Explore the codebase systematically, verify your fixes carefully, and edit the source files in place.
