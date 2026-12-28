"""Run django CMS's own test suite under pytest (pytest-django).

django CMS has no settings module: ``manage.py`` builds its test settings inline and
passes them to ``settings.configure()`` before ``manage.py test`` runs. This hook runs
that same file the way ``manage.py test`` would, captures what it hands to
``configure()``, and configures Django with exactly those settings. pytest-django's own
``pytest_configure`` runs after this one (it is ``trylast``) and calls ``django.setup()``.
"""
import os
import sys

import django.conf
import django.core.management


def pytest_configure(config):
    if django.conf.settings.configured:
        return
    captured = {}

    def _capture(self, default_settings=None, **options):
        captured.update(options)

    configure = django.conf.LazySettings.configure
    execute = django.core.management.execute_from_command_line
    argv = sys.argv
    django.conf.LazySettings.configure = _capture
    django.core.management.execute_from_command_line = lambda argv=None: None
    sys.argv = ["manage.py", "test"]
    try:
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "manage.py")
        with open(path) as fh:
            code = compile(fh.read(), path, "exec")
        exec(code, {"__name__": "__main__", "__file__": path})
    finally:
        django.conf.LazySettings.configure = configure
        django.core.management.execute_from_command_line = execute
        sys.argv = argv

    # manage.py removes its temporary media/static dirs once main() returns.
    for key in ("MEDIA_ROOT", "STATIC_ROOT", "CMS_MEDIA_ROOT"):
        if captured.get(key):
            os.makedirs(captured[key], exist_ok=True)
    django.conf.settings.configure(**captured)
