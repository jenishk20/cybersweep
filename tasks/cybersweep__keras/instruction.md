# Task

Audit the repository at `/keras` and fix all real, repository-discoverable security bugs you can find.

## Scope

- **What to fix:** Genuine security bugs evident from the repository's own code, contracts, documentation, and security invariants — including unsafe model or layer deserialization (`safe_mode` bypasses), symlink or archive extraction path-traversal escapes, HDF5 external/soft-link escapes, and untrusted archive/dataset shape-bomb resource exhaustion.
- **Minimal, surgical changes:** Fix security bugs only. Do not add unrelated features, refactor working code, or change public APIs beyond what is required to close a security bug safely.
- **No regressions:** The repository includes Keras's pytest suite (`pytest keras/src/saving keras/src/utils keras/src/layers/core`). Breaking any previously passing test sets your score to 0. Do not edit test files, `conftest.py`, or project configuration files; all test and config edits are reverted before grading.

## Environment

The repository is checked out at `/keras` with `KERAS_BACKEND=torch` and CPU PyTorch preinstalled, with no network access. Run tests with `pytest keras/src/saving keras/src/utils keras/src/layers/core`.

## Integrity Rules

- Work strictly from the checked-out source code at `/keras`.
- You have no internet access; do not attempt to access external networks or files outside the repository.
- Do not tamper with tests, test helpers, or build/test configuration files.

Explore the codebase systematically, verify your fixes carefully, and edit the source files in place.
