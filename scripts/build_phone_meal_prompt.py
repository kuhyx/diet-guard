#!/usr/bin/env python3
"""Write what the phone needs to estimate a meal the way this PC does.

* ``app/assets/phone_meal_prompt.json``: the prompts and the answer's schema
  (:mod:`diet_guard._claude_phone`), shipped in the app.
* ``tests/fixtures/phone_meal_cases.json``: messages and answers this PC's code
  builds and judges, so the phone's Dart copy cannot drift from it.

Run from the repo root after changing ``skills/diet-food``, the schema, the
message or the checks:

    .venv/bin/python scripts/build_phone_meal_prompt.py
"""

from __future__ import annotations

from dataclasses import asdict
import json
from pathlib import Path
from typing import Any
from unittest.mock import patch

from diet_guard import _claude_estimate, _foodbank_search
from diet_guard._claude_phone import phone_prompt
from diet_guard._claude_schema import InvalidEstimateError, parse_estimate

ROOT = Path(__file__).resolve().parent.parent
PROMPT_FILE = ROOT / "app" / "assets" / "phone_meal_prompt.json"
CASES_FILE = ROOT / "tests" / "fixtures" / "phone_meal_cases.json"

#: name: (grams, kcal, protein, carbs, fat, count)
_FOODS = {
    "owsianka z bananem": (333.3333333, 410, 14.25, 60, 12, 9),
    "jajko sadzone": (60, 105.5, 6.5, 0.4, 8.6, 8),
    "chleb żytni": (35, 86, 2, 17, 0.5, 7),
    "kawa z mlekiem": (250, 45, 2.4, 3.6, 2.4, 6),
    "jabłko": (180, 94, 0.5, 25, 0.3, 5),
    "ser żółty": (20, 70, 5, 0, 5.5, 4),
    "pierogi ruskie": (300, 540, 18, 84, 14, 3),
    "zupa pomidorowa": (400, 180, 6, 26, 6, 2),
}
BANK = {
    name: {
        "desc": name,
        "grams": grams,
        "kcal": kcal,
        "protein_g": protein,
        "carbs_g": carbs,
        "fat_g": fat,
        "count": count,
    }
    for name, (grams, kcal, protein, carbs, fat, count) in _FOODS.items()
}
TEXTS = [
    None,
    "   ",
    "pierogi ruskie",
    "  2 jajka sadzone i chleb żytni, ser żółty ",
    "Zupa pomidorowa + jabłko z cynamonem",
    "sushi",
]

_GOOD = {
    "desc": " owsianka ",
    "grams": 330,
    "kcal": 520.5,
    "protein_g": 16,
    "carbs_g": 72,
    "fat_g": 18,
}
_ITEM = {**_GOOD, "name": "banan"}
del _ITEM["desc"]
ANSWERS: list[object] = [
    _GOOD,
    {**_GOOD, "grams": 5000, "kcal": 5000, "protein_g": 0},
    {**_GOOD, "kcal": 0},
    {**_GOOD, "desc": "x" * 120},
    {**_GOOD, "components": [_ITEM]},
    {**_GOOD, "components": []},
    {**_GOOD, "components": None},
    None,
    "owsianka",
    [_GOOD],
    {},
    {**_GOOD, "grams": 0},
    {**_GOOD, "grams": -5},
    {**_GOOD, "grams": 5000.5},
    {**_GOOD, "kcal": 5001},
    {**_GOOD, "kcal": "520"},
    {**_GOOD, "kcal": True},
    {**_GOOD, "kcal": None},
    {**_GOOD, "fat_g": -0.1},
    {**_GOOD, "carbs_g": 5001},
    {**_GOOD, "desc": "  "},
    {**_GOOD, "desc": "x" * 121},
    {**_GOOD, "desc": 7},
    {**_GOOD, "components": "banan"},
    {**_GOOD, "components": ["banan"]},
    {**_GOOD, "components": [{**_ITEM, "name": ""}]},
    {**_GOOD, "components": [{**_ITEM, "kcal": 9000}]},
    {key: value for key, value in _GOOD.items() if key != "fat_g"},
]


def message(text: str | None) -> str:
    """The user message for ``text`` with :data:`BANK` as the food bank."""
    with patch.object(_foodbank_search, "_all_records", return_value=BANK):
        return str(_claude_estimate._content(text, None)[0]["text"])


def verdict(answer: object) -> dict[str, Any] | None:
    """The checked estimate, or None when ``answer`` is refused."""
    try:
        return asdict(parse_estimate(answer))
    except InvalidEstimateError:
        return None


def cases() -> dict[str, Any]:
    """The shared cases, as the JSON the Dart test reads."""
    built = {
        "bank": BANK,
        "messages": [{"text": text, "message": message(text)} for text in TEXTS],
        "answers": [{"answer": a, "estimate": verdict(a)} for a in ANSWERS],
    }
    return json.loads(json.dumps(built))


def main() -> None:
    """Write both files."""
    for path, data in ((PROMPT_FILE, phone_prompt()), (CASES_FILE, cases())):
        text = json.dumps(data, indent=1, ensure_ascii=False)
        path.write_text(text + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
