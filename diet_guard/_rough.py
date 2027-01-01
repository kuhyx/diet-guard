"""Rough notes: entries that say something was eaten without saying how much.

ROUGH NOTE SPEC (keep in sync with ``packages/diet_guard/lib/services/rough.dart``; both are
checked against ``tests/fixtures/rough_rules.json``):

An entry's ``source`` can carry one of three states next to the ordinary ones:

* ``rough``: a note without calories ("some chicken and potatoes"). It takes
  its slot at once; the Claude worker replaces it with an estimate later
  (:mod:`diet_guard._rough_sweep`). Until then its kcal is 0 and means unknown.
* ``unsure``: something was eaten, nobody knows what. Stays unknown.
* ``skipped``: confirmed that nothing was eaten. A true zero.

A bare "nothing" (kcal 0, any other source) is *unconfirmed*: kuhy typed it on
211 slots, many of them on days he did eat (2026-12-27). Hence:

* a day with 0 kcal in total and an unconfirmed or unknown entry is a day not
  logged, never a day of fasting. A day with real calories keeps them: one or
  two skipped slots are normal there.
* a day with an unknown entry stays out of the averages, as its total is too low.
* after two entries in a row without food, the next "nothing" is asked about.
* none of these is a food, so none of them enters the food bank.
"""

from __future__ import annotations

from typing import TYPE_CHECKING, Final

from diet_guard._coerce import as_float

if TYPE_CHECKING:
    from collections.abc import Iterable, Mapping, Sequence

    Entry = Mapping[str, object]

ROUGH: Final = "rough"
UNSURE: Final = "unsure"
SKIPPED: Final = "skipped"
#: ``source`` of a meal the small model on the phone estimated: food like any
#: other, but less sure than ``claude``.
PHONE_MODEL: Final = "phone model"
#: ``source`` of a meal Claude on the phone estimated, the PC being out.
PHONE_CLAUDE: Final = "phone claude"
#: The kind of an unconfirmed "nothing"; never stored as a ``source``.
NOTHING: Final = "nothing"
#: The kind of everything else.
FOOD: Final = "food"

_STATES: Final = frozenset({ROUGH, UNSURE, SKIPPED})
_UNKNOWN: Final = frozenset({ROUGH, UNSURE})
_NOT_FOOD: Final = frozenset({UNSURE, SKIPPED, NOTHING})

#: Entries in a row without food before "nothing" is asked about.
ASK_AFTER: Final = 2

_TRIM: Final = " \t\r\n.,!?-\u2013\u2014_/"
_NOTHING_WORDS: Final = frozenset(
    {
        "",
        "0",
        "ate nothing",
        "didn't eat",
        "didnt eat",
        "i ate nothing",
        "n",
        "n/a",
        "na",
        "nic",
        "nic nie jadlem",
        "nic nie jadłem",
        "nie jadlem",
        "nie jadłem",
        "nil",
        "no",
        "none",
        "nope",
        "nothing",
        "nothing eaten",
        "zero",
    }
)


def is_nothing(description: str) -> bool:
    """Whether ``description`` is only a way of writing "nothing"."""
    return description.lower().strip(_TRIM) in _NOTHING_WORDS


def entry_kind(entry: Entry) -> str:
    """The entry's state, :data:`NOTHING` when unconfirmed, else :data:`FOOD`."""
    source = str(entry.get("source", ""))
    if source in _STATES:
        return source
    if as_float(entry.get("kcal")) == 0 and is_nothing(str(entry.get("desc", ""))):
        return NOTHING
    return FOOD


def is_blank_day(entries: Iterable[Entry]) -> bool:
    """Whether a day's entries hold no calories and do not confirm that."""
    listed = list(entries)
    if any(as_float(entry.get("kcal")) > 0 for entry in listed):
        return False
    return any(entry_kind(e) in _UNKNOWN | {NOTHING} for e in listed)


def counts_in_average(entries: Iterable[Entry]) -> bool:
    """Whether a day's total is known well enough to be averaged."""
    listed = list(entries)
    if is_blank_day(listed):
        return False
    return not any(entry_kind(entry) in _UNKNOWN for entry in listed)


def should_ask(recent: Sequence[Entry]) -> bool:
    """Whether another "nothing" is suspicious, given entries oldest first."""
    last = recent[-ASK_AFTER:]
    return len(last) == ASK_AFTER and all(entry_kind(e) in _NOT_FOOD for e in last)


def is_bankable(description: str, source: str) -> bool:
    """Whether an entry names a food worth suggesting again.

    A guess of the phone's small model does not: the bank's numbers are taken
    as kuhy's own by every later estimate.
    """
    return source not in _STATES | {PHONE_MODEL} and not is_nothing(description)
