"""The jungle the match is played in: world_tiles.svg (the ground and thicket
tiles) and world_props.svg (trees, rocks, ruins, camp grounds), both in world
px (a hero is about 45 px tall) and imported at 3x.

Corner tiles. A tile lies BETWEEN four grid points and its picture depends on
which of them are covered: bit 1 = top left, 2 = top right, 4 = bottom left,
8 = bottom right, 16 pictures a set. The edge of a covered area crosses a
tile's border at its middle, at a right angle, and whatever lies on a border
is drawn the same in both tiles, so any layout joins without a seam.

The thicket is one shape in three layers, put on top of each other by the map
(tools/map_builder.gd): its shadow, the trunks further down, and the canopy on
top. That height is what makes it read as a wall.

world_props.json tells map_builder.gd where each prop is on the sheet, where it
stands (its anchor) and how big its solid foot is.
"""
import json
import math
import os
import random

from palette import PAL as P, mix
from svgkit import INK, ellipse, f2, leaf, poly, rrect, smooth

ICONS = {}
CELL = 64
PAD = 4             # the art goes on this far past a tile, so filtering never shows a seam
PITCH = CELL + PAD * 2
COLS = 16
OW = 2.4            # ink outline of everything solid, like the rigs' on screen

# Light ground is open, dark growth is solid: the characters' fills are
# brighter than all of it.
GRASS = mix(mix(P["moss"], P["moss_dark"], 0.22), P["stone"], 0.26)
GRASS_DARK = mix(GRASS, P["moss_dark"], 0.30)
GRASS_LIGHT = mix(GRASS, P["moss_light"], 0.20)
DIRT = mix(mix(P["wood_light"], P["stone"], 0.36), P["wood"], 0.16)
DIRT_DARK = mix(DIRT, P["wood_dark"], 0.36)
DIRT_LIGHT = mix(DIRT, P["parchment_dark"], 0.22)
CANOPY = mix(mix(P["moss_dark"], P["teal_dark"], 0.42), INK, 0.10)
CANOPY_HI = mix(CANOPY, P["moss"], 0.42)
CANOPY_LO = mix(CANOPY, INK, 0.38)
TRUNK = mix(P["wood_dark"], INK, 0.42)
TRUNK_HI = mix(P["wood"], INK, 0.34)
LEAVES = mix(P["moss"], P["teal_dark"], 0.22)
LEAVES_HI = mix(P["moss_light"], LEAVES, 0.42)
LEAVES_LO = mix(LEAVES, INK, 0.34)
ROCK = mix(P["stone"], P["stone_light"], 0.28)
ROCK_HI = mix(P["stone_light"], P["stone_hi"], 0.30)
ROCK_LO = mix(P["stone_dark"], INK, 0.12)


# ---------------------------------------------------------------- shapes ----

def disc(cx, cy, r):
    """A circle drawn clockwise: every part of a union has to turn the same
    way (nonzero fill)."""
    return (f"M{f2(cx - r)} {f2(cy)} A{f2(r)} {f2(r)} 0 1 1 {f2(cx + r)} {f2(cy)} "
            f"A{f2(r)} {f2(r)} 0 1 1 {f2(cx - r)} {f2(cy)}Z")


def ring(pts):
    """A polygon, turned clockwise."""
    area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1]))
    return poly(pts if area > 0 else pts[::-1])


CORNERS = ((0, 0), (CELL, 0), (0, CELL), (CELL, CELL))
H = CELL / 2
EDGES = ((0, 1), (0, 2), (1, 3), (2, 3))    # pairs of corners a border joins


def covered(mask):
    return [bool(mask & (1 << i)) for i in range(4)]


def region(mask, inset):
    """The covered area, its edge `inset` px inside the contour (a straight
    line between two borders or a quarter circle round a lone corner), and
    reaching past the tile where the cover goes on."""
    on = covered(mask)
    out = 12
    n = sum(on)
    steps = 10
    if n == 4:
        return ring([(-out, -out), (CELL + out, -out), (CELL + out, CELL + out), (-out, CELL + out)])
    if n == 2 and on[0] != on[3]:
        edge = {(0, 1): (-out, -out, CELL + out, H - inset), (2, 3): (-out, H + inset, CELL + out, CELL + out),
                (0, 2): (-out, -out, H - inset, CELL + out), (1, 3): (H + inset, -out, CELL + out, CELL + out)}
        x0, y0, x1, y1 = edge[tuple(i for i in range(4) if on[i])]
        return ring([(x0, y0), (x1, y0), (x1, y1), (x0, y1)])
    d = []
    for c in range(4):
        if on[c] == (n == 3):
            continue
        cx, cy = CORNERS[c]
        sx, sy = (1 if cx == 0 else -1), (1 if cy == 0 else -1)
        r = H + inset if n == 3 else H - inset
        a = [(cx + sx * r * math.cos(i / steps * math.pi / 2), cy + sy * r * math.sin(i / steps * math.pi / 2))
             for i in range(steps + 1)]
        if n == 3:
            far = [(cx - sx * out, cy + sy * (CELL + out)), (cx + sx * (CELL + out), cy + sy * (CELL + out)),
                   (cx + sx * (CELL + out), cy - sy * out)]
            d.append(ring([(cx + sx * r, cy - sy * out)] + a + [(cx - sx * out, cy + sy * r)] + far))
        else:
            d.append(ring([(cx + sx * r, cy - sy * out)] + a + [(cx - sx * out, cy + sy * r), (cx - sx * out, cy - sy * out)]))
    return "".join(d)


def rim(mask, inset, r_cross, beads):
    """Discs along the contour: one on every border the contour crosses (the
    same in both tiles) and `beads` ((way along it 0-1, px inwards, radius)
    each) between two crossings. (x, y, r) each."""
    on = covered(mask)
    out = []
    n = sum(on)
    for a, b in EDGES:
        if on[a] == on[b]:
            continue
        mx = (CORNERS[a][0] + CORNERS[b][0]) / 2
        my = (CORNERS[a][1] + CORNERS[b][1]) / 2
        c = CORNERS[a] if on[a] else CORNERS[b]
        dx, dy = (c[0] - mx) / H, (c[1] - my) / H
        out.append((mx + dx * inset, my + dy * inset, r_cross))
    if n == 2 and on[0] == on[1]:
        s = 1 if on[0] else -1
        out += [(CELL * t, H - s * (inset + i), r) for t, i, r in beads]
    elif n == 2 and on[0] == on[2]:
        s = 1 if on[0] else -1
        out += [(H - s * (inset + i), CELL * t, r) for t, i, r in beads]
    elif n < 4:
        for c in range(4):
            if on[c] == (n == 3):
                continue
            cx, cy = CORNERS[c]
            sx, sy = (1 if cx == 0 else -1), (1 if cy == 0 else -1)
            # A lone covered corner has a short edge: the biggest bead only.
            own = beads if n == 3 else [max(beads, key=lambda b: b[2])]
            for t, i, r in own:
                q = H + inset + i if n == 3 else H - inset - i
                w = math.pi / 2 * (t if n == 3 else .5)
                out.append((cx + sx * q * math.cos(w), cy + sy * q * math.sin(w), r))
    return out


class Sheet:
    """Cells of one SVG, each clipped to its own rectangle."""

    def __init__(self, w, h):
        self.w, self.h = w, h
        self.defs = []
        self.body = []
        self.n = 0

    def clip(self, d):
        self.n += 1
        self.defs.append(f'<clipPath id="c{self.n}"><path d="{d}"/></clipPath>')
        return f'clip-path="url(#c{self.n})"'

    def cell(self, x, y, w, h, inner):
        c = self.clip(f"M{x} {y}H{x + w}V{y + h}H{x}Z")
        self.body.append(f'<g {c}><g transform="translate({x} {y})">{inner}</g></g>')

    def tile(self, col, row, inner):
        x, y = col * PITCH, row * PITCH
        c = self.clip(f"M{x} {y}H{x + PITCH}V{y + PITCH}H{x}Z")
        self.body.append(f'<g {c}><g transform="translate({x + PAD} {y + PAD})">{inner}</g></g>')

    def svg(self):
        return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.w}" height="{self.h}" viewBox="0 0 {self.w} {self.h}">'
                f'<defs>{"".join(self.defs)}</defs>{"".join(self.body)}</svg>\n')


def fill(d, color, op=1.0):
    return f'<path d="{d}" fill="{color}"' + (f' opacity="{op}"' if op != 1.0 else "") + "/>"


def stroke(d, color, w, op=1.0):
    return (f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{f2(w)}" stroke-linecap="round" '
            f'stroke-linejoin="round"' + (f' opacity="{op}"' if op != 1.0 else "") + "/>")


def inked(d, color, ow=OW):
    """The union of d's parts in one colour with one outline round them all."""
    return (f'<path d="{d}" fill="{INK}" stroke="{INK}" stroke-width="{f2(ow * 2)}" stroke-linejoin="round"/>'
            + fill(d, color))


# ------------------------------------------------------------ the thicket ----

INSET = 10.0
BEADS = ([(.27, 1.0, 13.0), (.66, 1.5, 10.6)], [(.35, 2.0, 10.4), (.71, .5, 13.4)])      # two looks of the edge
CROSS_R = 11.0


def thicket_parts(mask, look):
    edge = rim(mask, INSET, CROSS_R, BEADS[look])
    return edge, region(mask, INSET) + "".join(disc(*e) for e in edge)


def clump(x, y, r, tone=0.0):
    """One head of leaves: shade below, light on its upper left."""
    base = mix(CANOPY, CANOPY_HI, tone)
    return (fill(disc(x, y + 1.6, r + 1.2), CANOPY_LO) + fill(disc(x, y, r), base)
            + fill(smooth([(x - r * .74, y - r * .02), (x - r * .60, y - r * .52), (x - r * .12, y - r * .80),
                           (x + r * .34, y - r * .72), (x - r * .06, y - r * .52), (x - r * .42, y - r * .22)]), CANOPY_HI, 0.85))


def canopy(sheet, mask, look):
    if mask == 0:
        return ""
    on = covered(mask)
    edge, d = thicket_parts(mask, look)
    out = inked(d, CANOPY)
    tops = []
    # Shared with the neighbours: a head on every covered corner and on every
    # border whose two corners are covered.
    for i, c in enumerate(CORNERS):
        if on[i]:
            tops.append((c[0], c[1], 17.0, 0.10))
    for a, b in EDGES:
        if on[a] and on[b]:
            tops.append(((CORNERS[a][0] + CORNERS[b][0]) / 2, (CORNERS[a][1] + CORNERS[b][1]) / 2 + 2, 14.5, 0.0))
    if mask == 15:
        tops.append((H + (3 if look else -3), H + (2 if look else -2), 18.5 if look else 16.5, 0.22 if look else 0.06))
    tops += [(x, y, r - 0.6, 0.30) for x, y, r in edge]
    tops.sort(key=lambda t: (round(t[1], 1), round(t[0], 1)))
    return out + f'<g {sheet.clip(d)}>{"".join(clump(*t) for t in tops)}</g>'


def face(sheet, mask, look):
    """What the thicket stands on: the same shape in the dark, with stems."""
    if mask == 0:
        return ""
    _, d = thicket_parts(mask, look)
    stems = ""
    for x, w in ((6, 5.0), (19, 3.6), (33, 5.4), (46, 3.8), (57, 4.6)):
        stems += stroke(f"M{x} -6V70", TRUNK_HI, w) + stroke(f"M{f2(x + w * .28)} -6V70", TRUNK, w * .34)
    return inked(d, TRUNK) + f'<g {sheet.clip(d)}>{stems}</g>'


def shadow(_sheet, mask, look):
    if mask == 0:
        return ""
    return fill(thicket_parts(mask, look)[1], INK, 0.30)


# ------------------------------------------------------------- the ground ----

def pebble(x, y, r):
    return (fill(ellipse(x, y + r * .35, r * 1.15, r * .8), DIRT_DARK)
            + fill(ellipse(x, y, r, r * .72), mix(DIRT_LIGHT, P["stone_light"], 0.35)))


def tuft(x, y, s, color):
    return (stroke(f"M{f2(x)} {f2(y)}Q{f2(x - 1.6 * s)} {f2(y - 3 * s)} {f2(x - 3.6 * s)} {f2(y - 4.4 * s)}", color, 1.5 * s)
            + stroke(f"M{f2(x)} {f2(y)}Q{f2(x + .2 * s)} {f2(y - 3.6 * s)} {f2(x + .3 * s)} {f2(y - 6 * s)}", color, 1.6 * s)
            + stroke(f"M{f2(x)} {f2(y)}Q{f2(x + 1.8 * s)} {f2(y - 2.6 * s)} {f2(x + 3.8 * s)} {f2(y - 4 * s)}", color, 1.5 * s))


def grass(_sheet, n, _look=0):
    rng = random.Random(40 + n)
    out = f'<rect x="-6" y="-6" width="76" height="76" fill="{GRASS}"/>'
    for _ in range(n % 4 + 1):
        x, y = rng.uniform(10, 54), rng.uniform(14, 56)
        out += tuft(x, y, rng.uniform(.8, 1.1), GRASS_LIGHT if rng.random() < .5 else GRASS_DARK)
    return out


# ------------------------------------------------------------ flat things ----

def flower(x, y, r, petal, heart, n=5):
    out = fill(ellipse(x, y + r * .9, r * 1.25, r * .7), GRASS_DARK, .8)
    for i in range(n):
        a = math.tau * i / n - math.pi / 2
        out += fill(disc(x + r * .62 * math.cos(a), y + r * .62 * math.sin(a), r * .50), petal)
    return out + fill(disc(x, y, r * .42), heart)


def deko(_sheet, n, _look=0):
    """Flat things on the ground, all of them walked over."""
    rng = random.Random(70 + n)
    cream = mix(P["parchment"], "#FFFFFF", .25)
    red = mix(P["monster"], P["parchment_dark"], .28)
    gold = P["amber"]
    violet = mix(P["monster2"], P["stone_light"], .22)
    out = ""
    if n < 4:                                           # flowers
        petal, heart = ((cream, gold), (red, gold), (gold, P["copper_dark"]), (violet, cream))[n]
        for x, y in ((20, 24), (40, 34), (28, 46))[:3 if n % 2 == 0 else 2]:
            out += tuft(x + 6, y + 5, .8, GRASS_DARK) + flower(x, y, rng.uniform(4.4, 5.4), petal, heart)
    elif n == 4:                                        # broad leaves
        for a in (-160, -110, -62, -20):
            x1, y1 = 32 + 17 * math.cos(math.radians(a)), 38 + 14 * math.sin(math.radians(a))
            out += (fill(leaf(32, 38, x1, y1, .30), GRASS_DARK)
                    + stroke(f"M32 38L{f2(32 + (x1 - 32) * .7)} {f2(38 + (y1 - 38) * .7)}", GRASS, 1.1))
    elif n == 5:                                        # high grass
        for x, y in ((18, 36), (30, 44), (43, 35)):
            out += tuft(x, y, 1.7, GRASS_LIGHT)
    elif n == 6:                                        # clover
        for _ in range(9):
            x, y = rng.uniform(14, 50), rng.uniform(16, 50)
            out += "".join(fill(disc(x + 2 * math.cos(t), y + 2 * math.sin(t), 2), GRASS_LIGHT) for t in (-1.57, .52, 2.62))
    elif n == 7:                                        # little mushrooms
        for x, y, s in ((24, 30, 1.0), (36, 38, 1.3), (27, 44, .8)):
            out += (fill(rrect(x - 1.6 * s, y - 2 * s, 3.2 * s, 6 * s, 1.4 * s), cream)
                    + fill(f"M{f2(x - 5 * s)} {f2(y)}A{f2(5 * s)} {f2(5 * s)} 0 0 1 {f2(x + 5 * s)} {f2(y)}Z", red)
                    + fill(disc(x - 1.4 * s, y - 2.2 * s, .9 * s), cream))
    elif n == 8:                                        # pebbles
        for x, y, r in ((22, 28, 3.4), (31, 33, 2.4), (43, 42, 3.8), (36, 47, 2)):
            out += pebble(x, y, r)
    elif n == 9:                                        # fallen leaves
        tones = (mix(P["copper"], DIRT, .35), mix(P["amber_dark"], DIRT, .3), GRASS_DARK)
        for i, (x, y, a) in enumerate(((18, 24, 20), (38, 30, -60), (27, 44, 140), (46, 46, 60))):
            x1, y1 = x + 9 * math.cos(math.radians(a)), y + 9 * math.sin(math.radians(a))
            out += fill(leaf(x, y, x1, y1, .34), tones[i % 3])
    elif n == 10:                                       # twigs
        out += (stroke("M16 38L44 28M30 33L34 42M38 30L43 20", DIRT_DARK, 2.4)
                + stroke("M17 37L43 27.6", mix(DIRT_LIGHT, P["wood_hi"], .3), .9))
    elif n == 11:                                       # cracks in the dry ground
        out += stroke("M16 26L26 31L30 42L42 45M26 31L38 24M30 42L22 49", DIRT_DARK, 1.5, .8)
    elif n == 12:                                       # hoof prints
        for x, y in ((22, 20), (34, 28), (24, 38), (37, 46)):
            out += "".join(fill(ellipse(x + s * 2.6, y, 1.9, 3.4, s * 14), DIRT_DARK, .75) for s in (-1, 1))
    elif n == 13:                                       # bones
        for c, w, r in ((INK, 6.2, 4.0), (P["parchment"], 3.0, 2.5)):
            out += stroke("M20 40L38 30", c, w)
            out += "".join(fill(disc(x, y, r), c) for x, y in ((19, 37.6), (21.5, 42), (37, 27.6), (39.6, 32)))
    elif n == 14:                                       # roots
        for c, w in ((DIRT_DARK, 5.4), (mix(P["wood"], DIRT, .4), 3.0)):
            out += stroke("M12 24Q26 22 32 32T54 42M32 32Q34 42 28 52", c, w)
    else:                                               # a puddle
        out += (fill(ellipse(32, 35, 17, 9.5), DIRT_DARK) + fill(ellipse(32, 34, 15, 8), mix(P["teal"], P["stone_dark"], .35))
                + fill(ellipse(27, 31.4, 5.4, 1.7), P["teal_light"], .7))
    return out


# Rows of world_tiles.svg; map_builder.gd has the same table (its ROW_* consts).
ROWS = [("canopy", canopy, 2), ("face", face, 2), ("shadow", shadow, 1)]


def _tiles():
    rows = sum(looks for _, _, looks in ROWS) + 2
    s = Sheet(COLS * PITCH, rows * PITCH)
    y = 0
    for _, draw, looks in ROWS:
        for look in range(looks):
            for m in range(16):
                s.tile(m, y, draw(s, m, look))
            y += 1
    for n in range(16):
        s.tile(n, y, grass(s, n))
        s.tile(n, y + 1, deko(s, n))
    return s.svg()


# ------------------------------------------------------------------ props ----
# Each draws in its own box; its foot is the anchor (where it stands, what it
# is y-sorted by) and its solid half axes are the ground it blocks (0 = flat).

def heads(discs, hi=LEAVES_HI, base=LEAVES, lo=LEAVES_LO):
    """A tree top: the union of its heads with one outline, then each head
    with its own shade and light, the far ones first."""
    out = inked("".join(disc(x, y, r) for x, y, r in discs), base)
    for x, y, r in sorted(discs, key=lambda t: t[1]):
        out += (fill(disc(x + .4, y + 1.8, r - .4), lo, .85) + fill(disc(x - .4, y - .8, r - 1.6), base)
                + fill(smooth([(x - r * .78, y - r * .02), (x - r * .62, y - r * .56), (x - r * .10, y - r * .84),
                               (x + r * .42, y - r * .72), (x - r * .02, y - r * .50), (x - r * .42, y - r * .16)]), hi, .9))
    return out


def trunk(x, y, w, h, flare=1.0):
    d = (f"M{f2(x - w * .42)} {f2(y - h)}C{f2(x - w * .46)} {f2(y - h * .5)} {f2(x - w * .5)} {f2(y - h * .3)} {f2(x - w * .95 * flare)} {f2(y - 1)}"
         f"Q{f2(x - w * .5)} {f2(y + 3)} {f2(x - w * .22)} {f2(y - 1)}Q{f2(x)} {f2(y + 5)} {f2(x + w * .28)} {f2(y - 1)}"
         f"Q{f2(x + w * .6)} {f2(y + 3)} {f2(x + w * .95 * flare)} {f2(y - 2)}"
         f"C{f2(x + w * .5)} {f2(y - h * .3)} {f2(x + w * .46)} {f2(y - h * .5)} {f2(x + w * .42)} {f2(y - h)}Z")
    return (inked(d, P["wood"])
            + stroke(f"M{f2(x - w * .12)} {f2(y - h * .9)}Q{f2(x - w * .2)} {f2(y - h * .4)} {f2(x - w * .4)} {f2(y - 5)}", P["wood_light"], w * .16)
            + stroke(f"M{f2(x + w * .2)} {f2(y - h * .9)}Q{f2(x + w * .2)} {f2(y - h * .4)} {f2(x + w * .42)} {f2(y - 5)}", P["wood_dark"], w * .18))


def ground_shadow(x, y, rx, ry, op=.28):
    return fill(ellipse(x, y, rx, ry), INK, op)


def vine(x, y, n, swing=2.0):
    d = f"M{f2(x)} {f2(y)}q{f2(swing)} {f2(n * .5)} 0 {f2(n)}"
    return (stroke(d, INK, 4.0) + stroke(d, LEAVES, 1.8)
            + fill(leaf(x, y + n - 2, x + 2, y + n + 7, .4), INK) + fill(leaf(x, y + n - 1, x + 1.6, y + n + 5.4, .34), LEAVES_HI))


def tree_round():
    return (ground_shadow(66, 137, 40, 11) + trunk(64, 138, 22, 46) + vine(34, 84, 14) + vine(92, 86, 10, -2)
            + heads([(64, 34, 25), (36, 52, 24), (92, 52, 24), (50, 74, 22), (80, 74, 22), (64, 58, 24)]))


def tree_tall():
    return (ground_shadow(58, 159, 34, 10) + trunk(56, 160, 19, 62) + vine(30, 90, 18) + vine(84, 88, 12, -2)
            + heads([(56, 26, 21), (36, 44, 20), (78, 44, 20), (24, 68, 17), (90, 68, 17), (44, 82, 18), (70, 82, 18), (56, 62, 23)]))


def tree_small():
    return (ground_shadow(45, 95, 26, 8) + trunk(44, 96, 14, 32)
            + heads([(44, 24, 19), (25, 42, 17), (63, 42, 17), (44, 50, 19)]))


CROWN = mix(LEAVES, CANOPY, 0.46)
CROWN_HI = mix(LEAVES_HI, CANOPY, 0.52)
CROWN_LO = mix(LEAVES_LO, CANOPY_LO, 0.5)


def crown_round():
    """Crowns that stand out of the thicket: no trunk, darker than a tree one
    can walk around."""
    return (fill(ellipse(66, 78, 60, 30), INK, .30)
            + heads([(64, 30, 24), (34, 46, 23), (94, 46, 23), (48, 66, 21), (82, 66, 21), (64, 50, 24)], CROWN_HI, CROWN, CROWN_LO))


def crown_tall():
    return (fill(ellipse(52, 92, 46, 22), INK, .30)
            + heads([(50, 26, 21), (30, 46, 20), (72, 46, 20), (36, 72, 19), (66, 72, 19), (50, 56, 22)], CROWN_HI, CROWN, CROWN_LO))


def crown_palm():
    out = fill(ellipse(62, 66, 48, 26), INK, .30)
    for k, (x, y) in enumerate(((6, 52), (18, 20), (46, 5), (80, 7), (108, 24), (117, 56), (98, 86), (62, 96), (24, 84))):
        out += (inked(leaf(60, 48, x, y, .25, .15 if x < 58 else -.15), CROWN if k % 2 else CROWN_LO)
                + stroke(f"M60 48L{f2(60 + (x - 60) * .8)} {f2(48 + (y - 48) * .8)}", CROWN_HI, 1.9))
    return out + inked(disc(60, 48, 7), CROWN_HI, 2)


def tree_dead():
    d = "M36 106Q40 76 34 56L14 34M34 56Q42 40 40 12M38 66Q56 52 66 32M54 48L60 60"
    return (ground_shadow(40, 106, 24, 7) + trunk(38, 107, 14, 30) + stroke(d, INK, 12.5) + stroke(d, P["wood"], 7.6)
            + stroke("M35 92Q38 74 32 57M39 40Q41 26 39 15", P["wood_light"], 2.2))


def palm():
    out = ground_shadow(62, 117, 24, 7)
    t = "M62 116Q66 84 58 52"
    out += stroke(t, INK, 15) + stroke(t, P["wood_light"], 10)
    out += "".join(stroke(f"M{f2(57 + i * .4)} {104 - i * 11}q5 3 10 0", P["wood_dark"], 1.8) for i in range(5))
    tips = ((6, 60), (18, 24), (46, 6), (80, 8), (108, 28), (116, 64), (34, 78), (88, 80))
    for k, (x, y) in enumerate(tips):
        out += (inked(leaf(58, 48, x, y, .25, .15 if x < 58 else -.15), LEAVES if k < 6 else LEAVES_LO)
                + stroke(f"M58 48L{f2(58 + (x - 58) * .8)} {f2(48 + (y - 48) * .8)}", LEAVES_HI, 1.9))
    return out + "".join(inked(disc(x, y, 5), P["wood"], 2) for x, y in ((54, 53), (64, 54)))


def rock(pts, lit, crack=None, moss=None):
    out = inked(smooth(pts, True, .55), ROCK) + fill(smooth(lit, True, .5), ROCK_HI, .85)
    if crack:
        out += stroke(crack, ROCK_LO, 2)
    if moss:
        out += fill(smooth(moss), LEAVES)
    return out


def rock_big():
    return (ground_shadow(48, 65, 44, 12)
            + rock([(8, 58), (12, 34), (28, 14), (52, 8), (76, 20), (88, 44), (86, 62), (62, 68), (30, 68)],
                   [(20, 36), (30, 20), (50, 14), (62, 20), (44, 26), (30, 40)], "M62 26L56 38L66 48L62 60M56 38L44 44",
                   [(54, 9.5), (74, 20), (83, 36), (72, 32), (62, 24), (48, 17), (44, 10.5)]))


def rock_small():
    return (ground_shadow(27, 36, 24, 7)
            + rock([(5, 32), (8, 16), (22, 6), (38, 10), (48, 26), (44, 37), (20, 39)],
                   [(12, 20), (22, 10), (33, 12), (22, 18), (15, 27)], "M32 14L30 24L37 30"))


def rocks():
    return (ground_shadow(48, 56, 42, 11)
            + rock([(40, 50), (44, 22), (60, 8), (78, 16), (88, 40), (84, 56), (56, 58)],
                   [(50, 28), (60, 14), (72, 18), (60, 24), (54, 36)], "M70 22L66 34L74 44")
            + rock([(6, 54), (10, 34), (24, 26), (42, 34), (48, 52), (40, 60), (14, 60)],
                   [(14, 40), (24, 31), (34, 36), (22, 42)], None, [(24, 27.6), (34, 31), (41, 38), (30, 37), (19, 31.6)]))


def stump():
    return (ground_shadow(34, 40, 30, 8)
            + inked("M14 18Q12 32 4 40Q18 44 24 40Q34 48 42 40Q52 44 62 38Q52 30 52 18Z", P["wood"])
            + stroke("M20 24Q19 32 15 37M44 26Q44 33 48 37", P["wood_dark"], 2.4)
            + inked(ellipse(33, 17, 19.5, 9), P["wood_hi"]) + stroke(ellipse(33, 17, 12, 5.2), P["wood_light"], 1.6)
            + stroke(ellipse(33, 17, 5, 2), P["wood_light"], 1.6) + fill(smooth([(14, 22), (20, 27), (17, 34), (13, 31)]), LEAVES))


def log():
    return (ground_shadow(50, 42, 46, 8) + inked("M16 14H80Q92 16 92 28Q92 40 80 42H16Q6 40 6 28Q6 16 16 14Z", P["wood"])
            + stroke("M26 24H70M34 34H82", P["wood_dark"], 2.2) + stroke("M24 17.5H50", P["wood_light"], 2.4)
            + inked(ellipse(16, 28, 10, 14), P["wood_hi"]) + stroke(ellipse(16, 28, 5.4, 8), P["wood_light"], 1.7)
            + inked(smooth([(52, 13), (64, 8), (76, 13), (72, 22), (60, 20)]), LEAVES, 2) + fill(disc(62, 13, 3), LEAVES_HI))


def bush():
    berry = mix(P["monster"], P["copper"], .3)
    return (ground_shadow(36, 44, 32, 8) + heads([(18, 30, 15), (54, 30, 15), (36, 20, 17), (36, 34, 15)])
            + "".join(inked(disc(x, y, 2.6), berry, 1.3) for x, y in ((22, 25), (44, 19), (51, 34), (34, 33))))


def fern():
    out = ground_shadow(34, 46, 27, 7)
    for k, (x, y) in enumerate(((4, 30), (12, 12), (30, 3), (48, 8), (63, 26), (14, 44), (54, 44))):
        out += (inked(leaf(34, 44, x, y, .24), LEAVES if k < 5 else LEAVES_LO, 2)
                + stroke(f"M34 44L{f2(34 + (x - 34) * .75)} {f2(44 + (y - 44) * .75)}", LEAVES_HI, 1.4))
    return out


STONE = mix(P["stone_light"], P["parchment_dark"], .25)
STONE_LO = mix(STONE, INK, .34)
STONE_HI = mix(STONE, P["parchment"], .45)


def pillar(h, broken):
    top = 96 - h
    out = ground_shadow(34, 98, 30, 8) + inked(rrect(8, 84, 50, 15, 3), STONE) + stroke("M13 88H50", STONE_HI, 2)
    cap = (f"M16 {top + 8}L24 {top}L31 {top + 7}L40 {top - 3}L50 {top + 9}V86H16Z" if broken
           else f"M16 {top + 8}H50V86H16Z")
    out += inked(cap, STONE) + fill(f"M41 {top + 10}H50V86H41Z", STONE_LO, .7) + stroke(f"M21 {top + 14}V80", STONE_HI, 2.6)
    out += stroke(f"M16 {top + 30}H50M16 {top + 52}H50" if h > 60 else f"M16 {top + 28}H50", STONE_LO, 1.8)
    if not broken:
        out += inked(rrect(10, top - 4, 46, 13, 3), STONE) + stroke(f"M15 {top}H48", STONE_HI, 2)
    out += inked(smooth([(45, 60), (53, 64), (54, 78), (47, 82), (43, 72)]), LEAVES, 1.8)
    return out + vine(20, top + 12, 22, 3)


def totem():
    out = (ground_shadow(32, 99, 26, 7) + inked(rrect(12, 14, 38, 86, 9), P["wood"])
           + fill(rrect(38, 16, 11, 82, 6), P["wood_dark"], .7))
    for y, c in ((20, P["copper"]), (58, P["teal"])):
        out += inked(rrect(8, y, 46, 30, 8), c)
        out += "".join(inked(disc(x, y + 11, 5), P["parchment"], 1.8) + fill(disc(x, y + 11, 2), INK) for x in (21, 41))
        out += inked(f"M18 {y + 20}H44L40 {y + 27}L35 {y + 22}L31 {y + 27}L27 {y + 22}L22 {y + 27}Z", P["parchment"], 1.6)
    return out + inked("M12 18L2 4L24 12ZM50 18L60 4L38 12Z", P["amber"], 2)


def tent():
    return (ground_shadow(62, 88, 58, 11) + inked("M62 10L116 86H8Z", mix(P["parchment"], P["wood_hi"], .28))
            + fill("M62 10L116 86H82Z", mix(P["parchment_dark"], P["wood"], .3))
            + inked("M62 30L80 86H44Z", mix(P["wood_dark"], INK, .4))
            + inked("M62 30L44 86H34Q52 60 62 30Z", mix(P["parchment"], P["wood_hi"], .12), 1.8)
            + stroke("M62 10L56 2M62 10L69 2", INK, 5.4) + stroke("M62 10L56 2M62 10L69 2", P["wood_hi"], 2.6)
            + stroke("M24 71L38 71M90 60L101 76", P["copper"], 3.4))


def _hearth(stones):
    return "".join(rock([(x - 6, y + 4), (x - 5, y - 3), (x + 1, y - 6), (x + 6, y - 1), (x + 6, y + 5)],
                        [(x - 3, y - 1), (x, y - 4), (x + 3, y - 2)]) for x, y in stones)


def campfire():
    out = fill(ellipse(34, 40, 30, 12), DIRT_DARK, .8) + _hearth(((12, 33), (26, 28), (44, 28), (57, 34)))
    out += "".join(stroke(q, INK, 10) + stroke(q, P["wood"], 5.4) for q in ("M18 46L50 34", "M50 46L18 34"))
    out += (inked("M34 4Q44 16 46 26Q48 40 34 41Q20 40 22 27Q23 20 28 16Q29 22 32 23Q36 14 34 4Z", P["copper"], 2.2)
            + fill("M34 18Q42 27 40 34Q38 39 34 39Q28 38 28 32Q29 28 31 26Q32 30 34 30Q35 25 34 18Z", P["amber"])
            + fill(ellipse(34, 35, 3, 3.6), P["amber_light"]))
    return out + _hearth(((11, 47), (27, 53), (44, 53), (58, 46)))


def banner():
    return (ground_shadow(26, 85, 14, 5) + stroke("M24 84V6", INK, 8) + stroke("M24 84V6", P["wood_hi"], 4)
            + inked("M26 12H56L49 25L56 38H26Z", P["hero"]) + fill("M26 30H52L56 38H26Z", P["hero_dark"], .55)
            + inked(leaf(31, 31, 47, 17, .34), P["moss"], 1.5) + inked(disc(24, 6, 4), P["amber"], 2))


def patch(rng, cx, cy, rx, ry, n, wob):
    return smooth([(cx + (rx + rng.uniform(-wob, wob * .7)) * math.cos(t * math.tau / n),
                    cy + (ry + rng.uniform(-wob * .7, wob * .5)) * math.sin(t * math.tau / n)) for t in range(n)])


def bat_ground():
    """A bat camp: a burnt-violet hollow with droppings and toadstools."""
    rng = random.Random(5)
    v = mix(P["monster_purple_dark"], DIRT, .58)
    out = fill(patch(rng, 112, 80, 96, 66, 14, 8), mix(v, GRASS, .35)) + fill(patch(rng, 112, 80, 74, 49, 12, 8), v)
    for _ in range(9):
        a, r = rng.uniform(0, math.tau), rng.uniform(.2, .8)
        out += fill(ellipse(112 + 74 * r * math.cos(a), 80 + 48 * r * math.sin(a), rng.uniform(3, 8), rng.uniform(1.6, 3.4)),
                    mix(v, INK, .25), .7)
    cap = mix(P["monster2"], P["stone"], .2)
    for x, y, s in ((36, 64, 1.5), (46, 76, 1.0), (182, 108, 1.6), (172, 118, 1.0), (150, 30, 1.1)):
        out += (inked(rrect(x - 2 * s, y - 2 * s, 4 * s, 8 * s, 1.6 * s), P["parchment"], 1.5)
                + inked(f"M{f2(x - 6.4 * s)} {f2(y)}A{f2(6.4 * s)} {f2(6 * s)} 0 0 1 {f2(x + 6.4 * s)} {f2(y)}Z", cap, 1.5)
                + fill(disc(x - 2 * s, y - 2.6 * s, 1.2 * s), P["monster2_light"]))
    return out


def hog_ground():
    """A hog camp: a wallow of wet mud."""
    rng = random.Random(8)
    mud = mix(P["wood_dark"], DIRT, .42)
    out = fill(patch(rng, 118, 84, 106, 72, 14, 9), DIRT_DARK) + fill(patch(rng, 118, 84, 84, 54, 12, 9), mud)
    for x, y, rx, ry in ((86, 70, 30, 12), (142, 98, 36, 14), (120, 56, 18, 6)):
        out += (fill(ellipse(x, y, rx, ry), mix(mud, INK, .28))
                + fill(ellipse(x - rx * .25, y - ry * .3, rx * .4, ry * .22), mix(P["stone_light"], mud, .45), .8))
    for x, y in ((40, 96), (60, 112), (176, 60), (192, 76)):
        out += "".join(fill(ellipse(x + s * 3, y, 2.2, 4, s * 14), mix(mud, INK, .35), .85) for s in (-1, 1))
    return out


MEADOW = mix(GRASS, GRASS_DARK, 0.42)


def meadow(n):
    """A patch of a second green, so the open ground is not one flat colour."""
    rng = random.Random(60 + n)
    out = fill(patch(rng, 110, 72, 98, 60, 11, 14), MEADOW)
    for _ in range(5):
        a, q = rng.uniform(0, math.tau), rng.uniform(.1, .7)
        out += tuft(110 + 96 * q * math.cos(a), 74 + 56 * q * math.sin(a), rng.uniform(.8, 1.2), GRASS if n else GRASS_DARK)
    return out


def ruin_floor():
    """Old paving under the ruins in the middle of the map."""
    rng = random.Random(3)
    out = fill(patch(rng, 130, 92, 122, 84, 16, 8), DIRT_DARK)
    slab = mix(STONE, DIRT, .38)
    for j in range(5):
        for i in range(7):
            x, y = 22 + i * 32 + (16 if j % 2 else 0), 20 + j * 30
            if ((x + 14 - 130) / 112) ** 2 + ((y + 12 - 92) / 76) ** 2 > .92 or rng.random() < .12:
                continue
            j3 = [rng.uniform(0, 3) for _ in range(8)]
            q = [(x + j3[0], y + j3[1]), (x + 28 - j3[2], y + j3[3]), (x + 28 - j3[4], y + 26 - j3[5]), (x + j3[6], y + 26 - j3[7])]
            c = mix(slab, (STONE_HI, STONE_LO, GRASS_DARK)[rng.randrange(3)], rng.uniform(.05, .3))
            out += f'<path d="{ring(q)}" fill="{c}" stroke="{mix(DIRT_DARK, INK, .3)}" stroke-width="2" stroke-linejoin="round"/>'
            if rng.random() < .3:
                out += fill(ellipse(x + rng.uniform(4, 22), y + rng.uniform(4, 20), 6, 3), GRASS_DARK, .9)
    return out


def camp_ground():
    """Trodden ground under the heroes' camp."""
    rng = random.Random(12)
    out = fill(patch(rng, 120, 81, 112, 72, 15, 7), mix(DIRT, DIRT_DARK, .45)) + fill(patch(rng, 120, 82, 100, 60, 15, 6), DIRT_LIGHT)
    return out + "".join(fill(ellipse(rng.uniform(50, 190), rng.uniform(40, 120), rng.uniform(7, 16), rng.uniform(2.5, 5)),
                              DIRT, .6) for _ in range(8))


# name: (draw, width, height, foot x, foot y, solid half width, solid half height)
PROPS = {
    "tree_round": (tree_round, 132, 152, 64, 137, 19, 10),
    "tree_tall": (tree_tall, 114, 172, 56, 159, 17, 9),
    "tree_small": (tree_small, 88, 106, 44, 95, 13, 7),
    "tree_dead": (tree_dead, 78, 116, 38, 106, 13, 7),
    "palm": (palm, 122, 126, 62, 115, 10, 6),
    "rock_big": (rock_big, 98, 80, 48, 60, 41, 14),
    "rock_small": (rock_small, 56, 46, 27, 33, 22, 9),
    "rocks": (rocks, 96, 70, 47, 52, 41, 12),
    "stump": (stump, 68, 50, 33, 36, 25, 8),
    "log": (log, 100, 54, 49, 36, 44, 9),
    "bush": (bush, 74, 54, 36, 42, 28, 8),
    "fern": (fern, 68, 56, 34, 43, 17, 7),
    "pillar": (lambda: pillar(86, False), 68, 110, 33, 93, 26, 9),
    "pillar_broken": (lambda: pillar(52, True), 68, 110, 33, 93, 26, 9),
    "totem": (totem, 64, 110, 31, 96, 21, 8),
    "tent": (tent, 124, 102, 62, 82, 54, 13),
    "campfire": (campfire, 70, 64, 34, 44, 28, 11),
    "banner": (banner, 62, 94, 24, 84, 7, 5),
    "crown_round": (crown_round, 130, 112, 64, 52, 0, 0),
    "crown_tall": (crown_tall, 104, 118, 50, 56, 0, 0),
    "crown_palm": (crown_palm, 124, 102, 60, 50, 0, 0),
    "bat_ground": (bat_ground, 224, 160, 112, 80, 0, 0),
    "hog_ground": (hog_ground, 236, 168, 118, 84, 0, 0),
    "meadow_a": (lambda: meadow(0), 220, 144, 110, 72, 0, 0),
    "meadow_b": (lambda: meadow(1), 220, 144, 110, 72, 0, 0),
    "ruin_floor": (ruin_floor, 260, 184, 130, 92, 0, 0),
    "camp_ground": (camp_ground, 240, 164, 120, 82, 0, 0),
}


def _props():
    """Rows of boxes, the tall ones first, 6 px apart."""
    gap, width = 6, 768
    table, x, y, row = {}, gap, gap, 0
    for n in sorted(PROPS, key=lambda k: (-PROPS[k][2], k)):
        w, h = PROPS[n][1:3]
        if x + w + gap > width:
            x, y, row = gap, y + row + gap, 0
        table[n] = (x, y)
        x += w + gap
        row = max(row, h)
    s = Sheet(width, y + row + gap)
    meta = {}
    for n, (draw, w, h, fx, fy, sx, sy) in PROPS.items():
        s.cell(*table[n], w, h, draw())
        meta[n] = {"region": [*table[n], w, h], "foot": [fx, fy], "solid": [sx, sy]}
    return s.svg(), meta


ICONS["world_tiles"] = _tiles()
ICONS["world_props"], META = _props()


# The trails are drawn by the map (lines), in these colours.
META["colors"] = {"trail": DIRT, "trail_edge": DIRT_DARK}


def write_meta(folder):
    with open(os.path.join(folder, "world_props.json"), "w", newline="\n") as f:
        json.dump(META, f, indent=1, sort_keys=True)
        f.write("\n")
