"""Deck lists from the clipboard: parse the text, then look the cards up on Scryfall.

Understands the common export format (Moxfield / MOXGATE / Archidekt):

    Commander
    1 Y'shtola, Night's Blessed (FIC) 7

    Deck
    1 Sol Ring (SOC) 128
    4 Plains (HOB) 194
    1 Cut a Deal (PLST) ONC-63

also plain "4 Lightning Bolt" lines. Sideboard / Maybeboard sections are skipped (they are not played).
"""
from __future__ import annotations

import re
from dataclasses import dataclass

LINE = re.compile(r"^(\d+)\s*x?\s+(.+?)\s+\(([A-Za-z0-9]{2,6})\)\s+(\S+?)(?:\s+\*\w+\*)?\s*$")
PLAIN = re.compile(r"^(\d+)\s*x?\s+(.+?)\s*$")
SKIP = {"sideboard", "maybeboard", "considering", "tokens"}
KEEP_SECTIONS = {"commander", "deck", "companion", "mainboard", "main"}


@dataclass
class Want:
    qty: int
    name: str
    set: str = ""
    number: str = ""
    commander: bool = False


def parse(text: str) -> list[Want]:
    """The cards wanted, merged by (name, set, number). Empty if the text is not a deck list."""
    wants: dict[tuple, Want] = {}
    section = "deck"
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("//") or line.startswith("#"):
            continue
        word = line.rstrip(":").lower()
        if word in SKIP | KEEP_SECTIONS:
            section = word
            continue
        if section in SKIP:
            continue
        m = LINE.match(line)
        if m:
            qty, name, st, num = int(m[1]), m[2], m[3].lower(), m[4]
        else:
            m = PLAIN.match(line)
            if not m:
                continue
            qty, name, st, num = int(m[1]), m[2], "", ""
        key = (name.lower(), st, num)
        w = wants.setdefault(key, Want(0, name, st, num, section == "commander"))
        w.qty += qty
        w.commander = w.commander or section == "commander"
    return list(wants.values())


def looks_like_deck(text: str) -> bool:
    return len(parse(text)) > 0


def resolve(wants: list[Want], post) -> tuple[list[tuple[Want, dict]], list[Want]]:
    """Look the cards up. `post(url, body) -> dict` does the HTTP POST (rate limited by the caller).
    Exact printing first (set + collector number); whatever misses is tried again by name alone.
    Returns (found [(want, card)], missing [want])."""
    found: dict[int, dict] = {}

    def batch(items: list[tuple[int, dict]]):
        for i in range(0, len(items), 75):
            chunk = items[i:i + 75]
            data = post("https://api.scryfall.com/cards/collection", {"identifiers": [ident for _, ident in chunk]})
            cards = data.get("data", [])
            for idx, ident in chunk:
                w = wants[idx]
                for c in cards:
                    if "set" in ident:
                        ok = c.get("set") == ident["set"] and str(c.get("collector_number", "")).lower() == ident["collector_number"].lower()
                    else:
                        ok = c.get("name", "").lower() == w.name.lower() or c.get("name", "").lower().startswith(w.name.lower() + " //")
                    if ok:
                        found[idx] = c
                        break

    exact = [(i, {"set": w.set, "collector_number": w.number}) for i, w in enumerate(wants) if w.set and w.number]
    batch(exact)
    rest = [(i, {"name": w.name}) for i, w in enumerate(wants) if i not in found]
    batch(rest)
    return ([(wants[i], found[i]) for i in sorted(found)], [wants[i] for i in range(len(wants)) if i not in found])
