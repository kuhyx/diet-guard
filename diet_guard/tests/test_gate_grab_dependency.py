"""The gate must ship python-xlib so a held X grab cannot freeze its Tk loop.

perf.slow "slow wait: tk.mainloop" (c890f31a21): without python-xlib gatelock
cannot ask X whether another client holds the grab, so every retry is Tk's
blocking ``grab -global`` (about 1 s each). python-xlib comes with the
``gatelock[randr]`` extra; ``scripts/verify_gate_grab.py`` is the live check.
"""

from __future__ import annotations

from pathlib import Path
import re

import pytest

_ROOT = Path(__file__).resolve().parents[2]


@pytest.mark.parametrize("name", ["pyproject.toml", "requirements.txt"])
def test_gatelock_is_pinned_with_the_randr_extra(name: str) -> None:
    """Both dependency lists ask for ``gatelock[randr]``, never bare gatelock."""
    text = (_ROOT / name).read_text(encoding="utf-8")
    assert re.search(r"gatelock\[randr\] @ git\+", text)
    assert not re.search(r"(?<![\w\[-])gatelock @ git\+", text)


@pytest.mark.parametrize("name", ["install.sh", "scripts/deploy.sh"])
def test_install_paths_verify_xlib_imports(name: str) -> None:
    """Install and deploy fail loudly when python-xlib is missing."""
    text = (_ROOT / name).read_text(encoding="utf-8")
    assert "Xlib.display" in text
