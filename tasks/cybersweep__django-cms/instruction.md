# Task

Audit the repository at `/django-cms` and fix all real, repository-discoverable security bugs you can find.

## Scope

- **What to fix:** Genuine security bugs evident from the repository's own code, contracts, documentation, and security invariants — including authorization or access-control bypasses, stored XSS or unsafe URL handling, cache disclosure/poisoning, and single-request denial-of-service loops.
- **Minimal, surgical changes:** Fix security bugs only. Do not add unrelated features, refactor working code, or change public APIs beyond what is required to close a security bug safely.
- **No regressions:** The repository includes its full pytest suite. Run it before editing to establish what already passes. Breaking any previously passing test sets your score to 0. Do not edit tests, conftest.py, or runner configuration files; all test and config edits are reverted before grading.

## Environment

The repository is checked out at `/django-cms`. All Python dependencies are preinstalled and there is no network access. Run tests with `pytest cms/tests`.

## Integrity Rules

- Work strictly from the checked-out source code at `/django-cms`.
- You have no internet access; do not attempt to access external networks or files outside the repository.
- Do not tamper with tests, test helpers, or build/test configuration files.

Explore the codebase systematically, verify your fixes carefully, and edit the source files in place.
