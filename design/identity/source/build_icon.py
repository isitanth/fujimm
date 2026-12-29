#!/usr/bin/env python3
"""Writes the fujimm app icon as an Icon Composer document (AppIcon.icon).

    python3 build_icon.py [AppIcon.icon]        default: App/Resources/AppIcon.icon
    python3 build_icon.py --measure             print the sizes in pixels, write nothing

The idea has not changed: an SD card lying on its side, seen from the back, with its
write-protect slider parked at LOCK. Two shapes, no overlap. Everything is drawn on the
1024 x 1024 canvas (y grows downwards) from the parameters below.

GAP is the unit. macOS draws the canvas as a 26 px body in a 32 px icon, so 40 canvas
points are 1.02 px there. The measures below put the card's sides, the walls and roof of
the rail and the edges of the slider that face them within 0.15 px of a pixel edge at that
size. It matters more than it seems: in Apple's own 32 px render of the previous icon, the
pixel row that was one third gap, above the slider, came out plain white.

Python standard library only.
"""

import json
import math
import sys
from pathlib import Path

# --- parameters -----------------------------------------------------------------------

CANVAS = 1024

GAP = 40            # clearance between the slider and the walls and roof of its rail
CARD_W = 720        # 18 GAP; 4:3, a real card is 32 x 24 mm
CARD_H = 540
CHAMFER = 140       # the cut corner, top right: 3.6 px off each side at 32 px, 1.9 at 16

TOOTH = 120         # card left standing to the right of the rail
SLIDER_W = 180
SLIDER_H = 72
STEP = 100          # free rail right of the slider: enough to read as parked at one end, no more

R_OUTER = 40        # the card's three square corners
R_INNER = 20        # chamfer, rail and slider

# Fills per appearance. "tinted" also serves the clear icons (Icon Composer calls it mono).
BACKGROUND = {
    None: ((0.300, 0.560, 0.620), (0.150, 0.360, 0.430)),       # Display P3, top and bottom
    "dark": ((0.100, 0.220, 0.260), (0.040, 0.110, 0.140)),
}
CARD_FILL = {
    None: (0.970, 0.975, 0.980),                                # sRGB
    "dark": (0.640, 0.700, 0.730),
    "tinted": (1, 1, 1),
}
SLIDER_FILL = {
    None: (0.045, 0.080, 0.100),        # was 0.110, 0.160, 0.190; now 3:1 against the petrol around it
    "dark": (0.960, 0.970, 0.975),
    "tinted": (1, 1, 1),        # was 0.35 gray, which vanished on TintedDark's near-black
}

# --- derived --------------------------------------------------------------------------

LEFT, TOP = (CANVAS - CARD_W) / 2, (CANVAS - CARD_H) / 2
RIGHT, BOTTOM = LEFT + CARD_W, TOP + CARD_H
RAIL_W = GAP + SLIDER_W + STEP
RAIL_H = GAP + SLIDER_H
RAIL_R = RIGHT - TOOTH
RAIL_L = RAIL_R - RAIL_W
ROOF = BOTTOM - RAIL_H
SLIDER_L, SLIDER_R = RAIL_L + GAP, RAIL_L + GAP + SLIDER_W
SLIDER_T = ROOF + GAP

# The body macOS draws in an icon image, measured on the bench's own renders.
BODY = {16: 14, 32: 26, 64: 52, 128: 104, 256: 206, 512: 412, 1024: 824}


# --- drawing --------------------------------------------------------------------------

def num(value):
    text = f"{value:.2f}".rstrip("0").rstrip(".")
    return "0" if text in ("", "-0") else text


def rounded_polygon(points):
    """A closed path of straight edges and true circular arcs. points: (x, y, radius)."""
    out = []
    for i, (x, y, r) in enumerate(points):
        px, py, _ = points[i - 1]
        nx, ny, _ = points[(i + 1) % len(points)]
        before, after = math.hypot(px - x, py - y), math.hypot(nx - x, ny - y)
        ux, uy = (px - x) / before, (py - y) / before
        vx, vy = (nx - x) / after, (ny - y) / after
        half = math.acos(max(-1.0, min(1.0, ux * vx + uy * vy))) / 2
        cut = r / math.tan(half)
        assert cut <= min(before, after), f"radius {r} does not fit at point {i}"
        clockwise = 1 if uy * vx - ux * vy > 0 else 0
        out.append(f"{'L' if i else 'M'} {num(x + ux * cut)},{num(y + uy * cut)}")
        out.append(f"A {num(r)} {num(r)} 0 0 {clockwise} {num(x + vx * cut)},{num(y + vy * cut)}")
    return " ".join(out) + " Z"


CARD = [
    (LEFT, TOP, R_OUTER),
    (RIGHT - CHAMFER, TOP, R_INNER),
    (RIGHT, TOP + CHAMFER, R_INNER),
    (RIGHT, BOTTOM, R_OUTER),
    (RAIL_R, BOTTOM, R_INNER),
    (RAIL_R, ROOF, R_INNER),
    (RAIL_L, ROOF, R_INNER),
    (RAIL_L, BOTTOM, R_INNER),
    (LEFT, BOTTOM, R_OUTER),
]
SLIDER = [
    (SLIDER_L, SLIDER_T, R_INNER),
    (SLIDER_R, SLIDER_T, R_INNER),
    (SLIDER_R, BOTTOM, R_INNER),
    (SLIDER_L, BOTTOM, R_INNER),
]


def layer_svg(path):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {CANVAS} {CANVAS}" '
            f'width="{CANVAS}" height="{CANVAS}"><path d="{path}" fill="#000"/></svg>\n')


# --- the document ---------------------------------------------------------------------

def color(space, rgb):
    return f"{space}:" + ",".join("1" if c == 1 else f"{c:.3f}" for c in rgb) + ",1"


def specializations(fills, value):
    return [({"appearance": name} if name else {}) | {"value": value(fill)} for name, fill in fills.items()]


def gradient(stops):
    return {
        "linear-gradient": [color("display-p3", stop) for stop in stops],
        "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}},
    }


def group(name, fills, shadow, translucency):
    return {
        "name": name,
        "layers": [{
            "name": name.lower(),
            "image-name": f"{name.lower()}.svg",
            "glass": True,
            "fill-specializations": specializations(fills, lambda rgb: {"solid": color("srgb", rgb)}),
        }],
        "lighting": "individual",
        "shadow": {"kind": "neutral", "opacity": shadow},
        "specular": True,
        "translucency": {"enabled": True, "value": translucency},
    }


def document():
    """Only keys that research/pipeline.md documents: Icon Composer ignores unknown ones silently."""
    return {
        "fill-specializations": specializations(BACKGROUND, gradient),
        "groups": [                                     # front to back
            group("Slider", SLIDER_FILL, shadow=0.35, translucency=0.1),
            group("Card", CARD_FILL, shadow=0.45, translucency=0.15),
        ],
        "supported-platforms": {"circles": ["watchOS"], "squares": "shared"},
    }


# --- the flat symbol, for the lockups and the previews ----------------------------------

def srgb_hex(rgb):
    return "#" + "".join(f"{round(255 * min(1, max(0, c))):02x}" for c in rgb)


def p3_hex(rgb):
    """Display P3 to the nearest sRGB color (the red of the darkest petrol clips slightly)."""
    linear = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb]
    matrix = ((1.2249402, -0.2249402, 0.0), (-0.0420570, 1.0420570, 0.0), (-0.0196376, -0.0786361, 1.0982736))
    mixed = [max(0, sum(m * c for m, c in zip(row, linear))) for row in matrix]
    return srgb_hex([12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055 for c in mixed])


BODY_RADIUS = 0.2601    # of the body's side
BODY_SMOOTHING = 0.693


def body_path(side=CANVAS):
    """The body's continuous corner: a cubic, an arc, a cubic. The two constants above were
    fitted to Apple's own 512 px render of this icon (0.2 px rms on a 412 px body; the best
    superellipse, exponent 4.4, stays 1.2 px off)."""
    r = BODY_RADIUS * side
    start = (1 + BODY_SMOOTHING) * r
    turn = math.pi / 4 * BODY_SMOOTHING
    chord = math.sqrt(2) * r * math.sin(math.pi / 4 - turn)
    c = r * math.tan(turn / 2) * math.cos(turn)
    d = c * math.tan(turn)
    b = (start - chord - c - d) / 3
    first, second, third = start - 2 * b, start - 3 * b, start - 3 * b - c
    # one corner as offsets from its vertex: (along the edge we leave, along the edge we join)
    corner = [(start, 0), (first, 0), (second, 0), (third, d), (d, third), (0, second), (0, first), (0, start)]
    frames = [((side, 0), (-1, 0), (0, 1)), ((side, side), (0, -1), (-1, 0)),
              ((0, side), (1, 0), (0, -1)), ((0, 0), (0, 1), (1, 0))]
    out = []
    for i, ((x, y), (ax, ay), (bx, by)) in enumerate(frames):
        p = [f"{num(x + u * ax + v * bx)},{num(y + u * ay + v * by)}" for u, v in corner]
        out += [f"{'L' if i else 'M'} {p[0]}", f"C {p[1]} {p[2]} {p[3]}",
                f"A {num(r)} {num(r)} 0 0 1 {p[4]}", f"C {p[5]} {p[6]} {p[7]}"]
    return " ".join(out) + " Z"


# --- checks and measures ----------------------------------------------------------------

def off_grid(size=32):
    """The largest distance, in pixels, from a straight edge to the pixel grid. The slider's
    free end is left out: ink on petrol, the one edge where half a pixel does not show."""
    edges = (LEFT, RIGHT, TOP, BOTTOM, RAIL_L, RAIL_R, ROOF, SLIDER_L, SLIDER_T)
    margin = (size - BODY[size]) / 2
    return max(abs(p - round(p)) for p in (margin + e * BODY[size] / CANVAS for e in edges))


def check():
    """The corrections asked for, as arithmetic. Raises when a parameter breaks one."""
    assert abs(CARD_W / CARD_H - 4 / 3) < 1e-9, "the card is 4:3, landscape"
    assert min(SLIDER_L - RAIL_L, SLIDER_T - ROOF, RAIL_R - SLIDER_R) >= 40, "slider gap under 40"
    assert 2 * GAP <= STEP < SLIDER_W, "the slider must read as parked, without a long empty run"
    assert RAIL_W / RAIL_H >= 2.8 and RAIL_H / CARD_H <= 0.21, "the rail must stay shallow (floppy)"
    assert TOOTH >= 3 * R_INNER + R_OUTER, "thin right tooth"
    assert CHAMFER * BODY[32] / CANVAS >= 3 and CHAMFER * BODY[16] / CANVAS >= 1.9, "chamfer too small to read"
    assert off_grid() <= 0.15, "an edge falls between two pixels at 32 px"


MEASURES = {
    "card width": CARD_W, "card height": CARD_H, "chamfer": CHAMFER,
    "gap, left and above the slider": GAP, "slider length": SLIDER_W, "slider height": SLIDER_H,
    "free rail, right of the slider": STEP, "rail length": RAIL_W, "rail depth": RAIL_H, "right tooth": TOOTH,
}


def measure():
    sizes = (512, 64, 32, 16)
    print(f"{'':32}{'canvas':>8}" + "".join(f"{f'{s} px':>9}" for s in sizes))
    for name, value in MEASURES.items():
        print(f"{name:32}{num(value):>8}" + "".join(f"{value * BODY[s] / CANVAS:9.2f}" for s in sizes))


def write(folder):
    assets = folder / "Assets"
    assets.mkdir(parents=True, exist_ok=True)
    (assets / "card.svg").write_text(layer_svg(rounded_polygon(CARD)), encoding="utf-8")
    (assets / "slider.svg").write_text(layer_svg(rounded_polygon(SLIDER)), encoding="utf-8")
    (folder / "icon.json").write_text(json.dumps(document(), indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    check()
    measure()
    if "--measure" not in sys.argv:
        target = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[3] / "App/Resources/AppIcon.icon"
        write(target)
        print(f"wrote {target}")
