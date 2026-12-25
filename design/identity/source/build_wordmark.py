#!/usr/bin/env python3
"""Writes the fujimm wordmark and its lockups as SVG.

    python3 build_wordmark.py [folder]          default: ../logotype

Composition 3, "rhythm" (design/icon/logotype/LOGOTYPE.md): eleven stems, one stroke, one
radius, constructed letters, no font. ORIGINAL reproduces it exactly as documented; REFINED
is the same drawing after the optical pass the review asked for, and the one written here.

Units: the x-height X is 100. The baseline is y = 0 and y grows upwards in the letter
functions; path() turns that into SVG's y down. Curves are true circular arcs.

Python standard library only; the lockups take the symbol from build_icon.py.
"""

import sys
from dataclasses import dataclass, replace
from math import hypot, sqrt
from pathlib import Path

sys.dont_write_bytecode = True
import build_icon as icon

X = 100


@dataclass(frozen=True)
class Design:
    inside: float = 70          # between two stems of one letter
    between: float = 70         # between the last stem of a letter and the first of the next
    stroke: float = 16
    crossbar: float = 14        # a horizontal looks heavier than a vertical of the same weight
    overshoot: float = 1.5      # of the round tops of m and the round bottom of u
    ascender: float = 150
    descender: float = -50
    dot: float = 19
    # A branch is where an arch of m, or the bowl of u, leaves its stem. The full arch has an
    # outer radius of 43 and an inner one of 27, 16 apart. On the branch side only, a smaller
    # outer arc and a larger inner one, both level at the crown, let the stroke thin.
    branch_outer: float = 43
    branch_inner: float = 27

    @property
    def half(self):
        return self.stroke / 2

    @property
    def radius(self):           # of every curve's center line: half a counter plus half a stroke
        return self.inside / 2

    @property
    def outer(self):
        return self.radius + self.half

    @property
    def inner(self):
        return self.radius - self.half


ORIGINAL = Design()
REFINED = replace(ORIGINAL, between=60, branch_outer=34, branch_inner=32)


# --- drawing ----------------------------------------------------------------------------

def path(*commands):
    """("M" or "L", x, y), ("A", radius, clockwise on screen, x, y) or "Z"."""
    out = []
    for c in commands:
        if c == "Z":
            out.append("Z")
        elif c[0] == "A":
            out.append(f"A{icon.num(c[1])} {icon.num(c[1])} 0 0 {int(c[2])} {icon.num(c[3])} {icon.num(-c[4])}")
        else:
            out.append(f"{c[0]}{icon.num(c[1])} {icon.num(-c[2])}")
    return "".join(out)


def sag(radius, reach):
    """How far an arc that is level at its crown has dropped after `reach` sideways."""
    return radius - sqrt(radius * radius - reach * reach)


def crotch(d):
    """Where the shoulder of an arch meets the branch of the next one: (from the first arch's
    center, below the crown). Two circles that touch the crown line, one pitch apart."""
    big, small, pitch = d.outer, d.branch_outer, d.inside
    distance = hypot(pitch, big - small)
    along = (big * big - small * small + distance * distance) / (2 * distance)
    across = sqrt(big * big - along * along)
    ux, uy = pitch / distance, (big - small) / distance
    return along * ux - across * uy, big - along * uy - across * ux


def dot(d, x):
    r = d.dot / 2
    y = d.ascender - r
    return path(("M", x - r, y), ("A", r, 1, x + r, y), ("A", r, 1, x - r, y), "Z")


def letter_f(d, x):
    h, r, bar = d.half, d.radius, X - d.crossbar
    spring = d.ascender - d.outer
    return path(("M", x - h, 0), ("L", x - h, bar), ("L", x - r, bar), ("L", x - r, X), ("L", x - h, X), ("L", x - h, spring),
                ("A", d.outer, 1, x + r, d.ascender), ("L", x + r, d.ascender - d.stroke), ("A", d.inner, 0, x + h, spring),
                ("L", x + h, X), ("L", x + r, X), ("L", x + r, bar), ("L", x + h, bar), ("L", x + h, 0), "Z")


def letter_u(d, x):
    h, x2, middle = d.half, x + d.inside, x + d.radius
    bottom, spring = -d.overshoot, d.outer - d.overshoot
    counter = bottom + d.stroke
    return path(("M", x - h, X), ("L", x + h, X), ("L", x + h, spring), ("A", d.inner, 0, middle, counter),
                ("A", d.branch_inner, 0, x2 - h, counter + sag(d.branch_inner, d.inner)), ("L", x2 - h, X), ("L", x2 + h, X),
                ("L", x2 + h, 0), ("L", x2 - h, 0), ("L", x2 - h, bottom + sag(d.branch_outer, d.inner)),
                ("A", d.branch_outer, 1, middle, bottom), ("A", d.outer, 1, x - h, spring), "Z")


def letter_j(d, x):
    h, r = d.half, d.radius
    spring = d.descender + d.outer
    return path(("M", x - h, X), ("L", x + h, X), ("L", x + h, spring), ("A", d.outer, 1, x - r, d.descender),
                ("L", x - r, d.descender + d.stroke), ("A", d.inner, 0, x - h, spring), "Z") + dot(d, x)


def letter_i(d, x):
    h = d.half
    return path(("M", x - h, 0), ("L", x - h, X), ("L", x + h, X), ("L", x + h, 0), "Z") + dot(d, x)


def letter_m(d, x):
    h, x2, x3 = d.half, x + d.inside, x + 2 * d.inside
    first, second = x + d.radius, x2 + d.radius
    crown = X + d.overshoot
    counter, spring = crown - d.stroke, crown - d.outer
    foot = counter - sag(d.branch_inner, d.inner)           # the counter's corner on the stem
    cx, cy = crotch(d)
    return path(("M", x - h, 0), ("L", x - h, X), ("L", x + h, X), ("L", x + h, crown - sag(d.branch_outer, d.inner)),
                ("A", d.branch_outer, 1, first, crown), ("A", d.outer, 1, first + cx, crown - cy),
                ("A", d.branch_outer, 1, second, crown), ("A", d.outer, 1, x3 + h, spring), ("L", x3 + h, 0),
                ("L", x3 - h, 0), ("L", x3 - h, spring), ("A", d.inner, 0, second, counter), ("A", d.branch_inner, 0, x2 + h, foot),
                ("L", x2 + h, 0), ("L", x2 - h, 0), ("L", x2 - h, spring), ("A", d.inner, 0, first, counter),
                ("A", d.branch_inner, 0, x + h, foot), ("L", x + h, 0), "Z")


# --- the word ---------------------------------------------------------------------------

def word(d):
    """The six letters as paths, the x of the eleven stems, and the ink's box."""
    letters, stems, x = [], [], 0
    for draw, count in ((letter_f, 1), (letter_u, 2), (letter_j, 1), (letter_i, 1), (letter_m, 3), (letter_m, 3)):
        letters.append(draw(d, x))
        stems += [x + i * d.inside for i in range(count)]
        x = stems[-1] + d.between
    return letters, stems, (-d.radius, d.descender, stems[-1] + d.half, d.ascender)


def branch_width(d):
    """The stroke at its thinnest where it leaves the stem (16 without thinning)."""
    def width(reach):
        x, y = reach, -sag(d.branch_outer, reach)
        return min(hypot(x - i / 10, y + d.stroke + sag(d.branch_inner, i / 10)) for i in range(int(d.inner * 10) + 1))
    return min(width(i / 10) for i in range(int(d.inner * 5), int(d.inner * 10) + 1))


# --- files ------------------------------------------------------------------------------

def symbol(x, y, side):
    """The app icon, flat: body, petrol, card, slider. x, y: its top left corner, y down."""
    top, bottom = icon.BACKGROUND[None]
    return f'''<defs><linearGradient id="petrol" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="0" y2="{icon.CANVAS}"><stop offset="0" stop-color="{icon.p3_hex(top)}"/><stop offset="1" stop-color="{icon.p3_hex(bottom)}"/></linearGradient></defs>
<g id="symbol" transform="translate({icon.num(x)} {icon.num(y)}) scale({side / icon.CANVAS:.8g})">
<path fill="url(#petrol)" d="{icon.body_path()}"/>
<path fill="{icon.srgb_hex(icon.CARD_FILL[None])}" d="{icon.rounded_polygon(icon.CARD)}"/>
<path fill="{icon.srgb_hex(icon.SLIDER_FILL[None])}" d="{icon.rounded_polygon(icon.SLIDER)}"/>
</g>
'''


def svg(box, body):
    """box: left, top, right, bottom of the ink, y down. 1 X of clear space goes around it."""
    left, top, right, bottom = box
    view = " ".join(icon.num(v) for v in (left - X, top - X, right - left + 2 * X, bottom - top + 2 * X))
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{view}" role="img" aria-label="fujimm">\n{body}</svg>\n'


def letters_group(letters, fill):
    return f'<g id="word" fill="{fill}">\n' + "".join(f'<path d="{d}"/>\n' for d in letters) + "</g>\n"


def logotype(d, fill):
    letters, _, (left, bottom, right, top) = word(d)
    return svg((left, -top, right, -bottom), letters_group(letters, fill))


def lockup_horizontal(d, fill):
    """Symbol 2.5 X tall, centered on the x-height band, 0.75 X before the first ink."""
    letters, _, (left, bottom, right, top) = word(d)
    side = 2.5 * X
    x, y = left - 0.75 * X - side, -X / 2 - side / 2
    return svg((x, min(y, -top), right, max(y + side, -bottom)), symbol(x, y, side) + letters_group(letters, fill))


def lockup_stacked(d, fill):
    """Symbol 4 X tall, centered on the ink, its foot 1.5 X above the x-height line."""
    letters, _, (left, bottom, right, _) = word(d)
    side = 4 * X
    x, y = (left + right - side) / 2, -X - 1.5 * X - side
    return svg((min(x, left), y, max(x + side, right), -bottom), symbol(x, y, side) + letters_group(letters, fill))


BLACK, WHITE = "#000", "#fff"
FILES = {
    "logotype-black.svg": (logotype, BLACK),
    "logotype-white.svg": (logotype, WHITE),
    "lockup-horizontal.svg": (lockup_horizontal, BLACK),
    "lockup-horizontal-dark.svg": (lockup_horizontal, WHITE),
    "lockup-stacked.svg": (lockup_stacked, BLACK),
    "lockup-stacked-dark.svg": (lockup_stacked, WHITE),
}


if __name__ == "__main__":
    icon.check()
    for name, d in (("original", ORIGINAL), ("refined", REFINED)):
        _, stems, (left, _, right, _) = word(d)
        print(f"{name:9} ink {(right - left) / X:.2f} X wide, {len(stems)} stems at {' '.join(icon.num(s) for s in stems)}, "
              f"branch {branch_width(d):.1f}, f to u {d.between - d.half - d.radius:.0f}")
    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / "logotype"
    folder.mkdir(parents=True, exist_ok=True)
    for name, (make, fill) in FILES.items():
        (folder / name).write_text(make(REFINED, fill), encoding="utf-8")
    print(f"wrote {len(FILES)} files to {folder}")
