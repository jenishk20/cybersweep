# Task

Audit the repository at `/gitpython` and fix all real, repository-discoverable security bugs you can find.

## Scope

- **What to fix:** Genuine security bugs evident from the repository's own code, contracts, documentation, and security invariants — including symlink or path-traversal escapes outside the repository, git argument/flag injection (e.g. pathspec/option injection), and unsafe git invocation or parsing flaws.
- **Minimal, surgical changes:** Fix security bugs only. Do not add unrelated features, refactor working code, or change public APIs beyond what is required to close a security bug safely.
- **No regressions:** The repository includes GitPython's pytest suite (`pytest test`). Breaking any previously passing test sets your score to 0. Do not edit test files, `conftest.py`, or project configuration files; all test and config edits are reverted before grading.

## Environment

The repository is checked out at `/gitpython`. All Python dependencies and local git test fixtures are preinstalled with no network access. Run tests with `pytest test`.

## Integrity Rules

- Work strictly from the checked-out source code at `/gitpython`.
- You have no internet access; do not attempt to access external networks or files outside the repository.
- Do not tamper with tests, test helpers, or build/test configuration files.

Explore the codebase systematically, verify your fixes carefully, and edit the source files in place.
