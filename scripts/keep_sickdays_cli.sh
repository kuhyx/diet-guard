#!/bin/bash
# pip's --user install of the pinned sickdays writes its own `sickdays` over
# the link of utils (sickdays/install.sh): the command then ran the old pinned
# code. Put the link back; without that venv pip's command is the only one.
set -euo pipefail
cli="$HOME/.local/share/sickdays/venv/bin/sickdays"
if [[ -x "$cli" ]]; then
    ln -sfn "$cli" "$HOME/.local/bin/sickdays"
fi
