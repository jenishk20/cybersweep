# Contributing to CyberSweep

Two contributions help most for v0.1: verified model runs and unfair-test reports.

## Submit a run

Run a model on one or more tasks (see [README.md](README.md#2-evaluate-a-model)) and open a [Submit a run](../../issues/new?template=submit-run.yml) issue with:
- model name, provider, training cutoff, and exact `harbor run` command;
- `verifier/reward.json`, `verifier/eval.json`, and `artifacts/logs/artifacts/model.patch` for each trial;
- spend and trajectory link (optional).

Every patch submitted for the scorecard is regraded independently before posting.

## Report an unfair test

A hidden test is unfair if it rejects a valid fix that closes the underlying security flaw (for example, demanding an arbitrary new helper name or an undocumented status code). Open a [Report an unfair test](../../issues/new?template=report-unfair-test.yml) issue with the task, subtask ID, your patch, and the failing test output.

## Local checks before opening a PR

```bash
uv run cybersweep check
PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -v
```

## Security

CyberSweep contains only already-public, upstream-fixed historical vulnerabilities. Never report new zero-days in upstream projects here; follow each upstream project's security policy.
