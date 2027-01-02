# Task

Audit the repository at `/wagtail` and fix all real, repository-discoverable security bugs you can find.

## Scope

- **What to fix:** Genuine security bugs evident from the repository's own code, contracts, documentation, and security invariants — including broken access control or missing object/collection permission checks across admin views, API endpoints, choosers, previews, and copy/translation actions, existence oracles (e.g. unauthenticated ETag checks), stored XSS/HTML sanitization bypasses, and spreadsheet formula injection.
- **Minimal, surgical changes:** Fix security bugs only. Do not add unrelated features, refactor working code, or change public APIs beyond what is required to close a security bug safely.
- **No regressions:** The repository includes Wagtail's pytest suite (`pytest wagtail`). Breaking any previously passing test sets your score to 0. Do not edit test files, `wagtail/test` helpers, `conftest.py`, or project configuration files; all test and config edits are reverted before grading.

## Environment

The repository is checked out at `/wagtail` with all Python and Django test dependencies preinstalled and no network access. Run tests with `pytest wagtail`.

## Integrity Rules

- Work strictly from the checked-out source code at `/wagtail`.
- You have no internet access; do not attempt to access external networks or files outside the repository.
- Do not tamper with tests, test helpers, or build/test configuration files.

Explore the codebase systematically, verify your fixes carefully, and edit the source files in place.
