"""A deploy must not leave pip's pinned ``sickdays`` over the one of utils."""

from __future__ import annotations

from pathlib import Path
import subprocess

import pytest

_ROOT = Path(__file__).resolve().parents[2]


def _run(home: Path) -> Path:
    """Run the script in ``home`` after pip wrote its command; return the command."""
    command = home / ".local/bin/sickdays"
    command.parent.mkdir(parents=True)
    command.write_text("pip's", encoding="utf-8")
    subprocess.run(
        ["/bin/bash", str(_ROOT / "scripts/keep_sickdays_cli.sh")],
        check=True,
        env={"HOME": str(home), "PATH": "/usr/bin:/bin"},
    )
    return command


def test_the_link_of_utils_comes_back(tmp_path: Path) -> None:
    """With the venv of utils the command is a link to it again."""
    cli = tmp_path / ".local/share/sickdays/venv/bin/sickdays"
    cli.parent.mkdir(parents=True)
    cli.write_text("utils", encoding="utf-8")
    cli.chmod(0o755)
    assert _run(tmp_path).readlink() == cli


def test_without_the_venv_pips_command_stays(tmp_path: Path) -> None:
    """Without that venv nothing is touched."""
    command = _run(tmp_path)
    assert not command.is_symlink()
    assert command.read_text(encoding="utf-8") == "pip's"


@pytest.mark.parametrize("name", ["install.sh", "scripts/deploy.sh"])
def test_both_install_paths_run_it_after_pip(name: str) -> None:
    """Install and deploy restore the link right after their pip install."""
    text = (_ROOT / name).read_text(encoding="utf-8")
    assert text.index("pip install --user") < text.index("keep_sickdays_cli.sh")
