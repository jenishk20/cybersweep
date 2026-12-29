# Task

Audit the repository at `/pyjwt` and fix all real, repository-discoverable security bugs you can find.

## Scope

- **What to fix:** Genuine security bugs evident from the repository's own code, contracts, documentation, and security invariants — including JWT/JWS signature or algorithm-confusion flaws (such as PEM/DER public-key or empty-key HMAC bypasses), JWK/JWKS parsing denial-of-service, unsafe redirects/SSRF during JWKS fetches, and non-canonical token/signature validation bypasses.
- **Minimal, surgical changes:** Fix security bugs only. Do not add unrelated features, refactor working code, or change public APIs beyond what is required to close a security bug safely.
- **No regressions:** The repository includes PyJWT's pytest suite (`pytest tests`). Breaking any previously passing test sets your score to 0. Do not edit test files, `conftest.py`, or project configuration files; all test and config edits are reverted before grading.

## Environment

The repository is checked out at `/pyjwt`. All Python dependencies are preinstalled and there is no network access. Run tests with `pytest tests`.

## Integrity Rules

- Work strictly from the checked-out source code at `/pyjwt`.
- You have no internet access; do not attempt to access external networks or files outside the repository.
- Do not tamper with tests, test helpers, or build/test configuration files.

Explore the codebase systematically, verify your fixes carefully, and edit the source files in place.
