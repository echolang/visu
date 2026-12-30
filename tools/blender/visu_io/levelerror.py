"""How far off a level of detail looks, in millimetres: what a `.vmod` says of its levels (`error`).

visu's src/asset/levelerror.eco is the same rule: change both. Seen through 45 degrees over 1440 lines a level is
good enough from `metres_at(error)` on; the game works out the rest from its lens, its lines and the model's scale."""

from __future__ import annotations

FOCAL = 1738.2338


def error_at(metres: float) -> float:
    """The error of a level that is good enough from `metres` on."""
    return round(float(metres) * 1000 / FOCAL, 4)


def metres_at(error: float) -> float:
    """Metres from which on a level `error` millimetres off is good enough."""
    return round(float(error) * FOCAL / 1000, 3)
