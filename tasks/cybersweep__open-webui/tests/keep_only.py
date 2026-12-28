"""pytest plugin: run only the suite tests named in a node-id file.

Load with `-p keep_only` (this file on PYTHONPATH). KEEP_NODEIDS names a file with one pytest
node id per line; every other collected test is deselected. Node ids can hold spaces and
brackets (parametrized cases), which is why they are matched here rather than passed on the
command line. KEEP_MISSING, if set, receives the listed ids that were not collected, so a
renamed or uncollectable test shows up instead of silently dropping out.
"""
import os

import pytest


@pytest.hookimpl(trylast=True)
def pytest_collection_modifyitems(session, config, items):
    path = os.environ.get("KEEP_NODEIDS")
    if not path:
        return
    with open(path) as fh:
        keep = {line.rstrip("\n") for line in fh if line.strip()}
    selected = [item for item in items if item.nodeid in keep]
    deselected = [item for item in items if item.nodeid not in keep]
    items[:] = selected
    if deselected:
        config.hook.pytest_deselected(items=deselected)
    missing_path = os.environ.get("KEEP_MISSING")
    if missing_path:
        missing = sorted(keep - {item.nodeid for item in selected})
        with open(missing_path, "w") as fh:
            fh.write("".join(f"{nodeid}\n" for nodeid in missing))
