"""python3 -I tests/test_shake.py"""

import importlib.machinery
import importlib.util
import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "..", "bin", "shake-watch")
loader = importlib.machinery.SourceFileLoader("shake_watch", SCRIPT)
spec = importlib.util.spec_from_loader("shake_watch", loader)
sw = importlib.util.module_from_spec(spec)
loader.exec_module(sw)

STEP = 0.016  # the watcher's polling interval while the pointer moves


def run_2d(points, strength=4):
    """Feed (x, y) positions; return the times a shake fired."""
    d = sw.ShakeDetector(**sw.strength_preset(strength))
    fired, last, t = [], None, 0.0
    for pos in points:
        if pos != last:
            d.moved(t)
            last = pos
        if d.feed(t, pos[0], pos[1]):
            fired.append(round(t, 3))
        t += STEP
    return fired


def run(points, strength=4, axis="x"):
    """Feed positions along one axis; return the times a shake fired."""
    pts = [(v, 500) if axis == "x" else (500, v) for v in points]
    return run_2d(pts, strength=strength)


def sweep(a, b, n):
    return [round(a + (b - a) * i / n) for i in range(1, n + 1)]


def sweep_2d(a, b, n):
    return [
        (round(a[0] + (b[0] - a[0]) * i / n), round(a[1] + (b[1] - a[1]) * i / n))
        for i in range(1, n + 1)
    ]


def shake(legs, width=140, n=6, start=500):
    """`legs` back-and-forth legs of `width` px, `n` samples (n*16ms) each."""
    pts, x = [start], start
    for i in range(legs):
        target = start + (width if i % 2 == 0 else 0)
        pts += sweep(x, target, n)
        x = target
    return pts


def shake_angle(legs, angle_deg, width=140, n=6, start=(500, 500), wobble=0, drift=(0, 0)):
    """Back-and-forth linear shake at an arbitrary angle, with optional
    perpendicular wobble and drift per leg."""
    rad = math.radians(angle_deg)
    ux, uy = math.cos(rad), math.sin(rad)
    vx, vy = -uy, ux
    pts, cur = [start], start
    for i in range(legs):
        sign = 1 if i % 2 == 0 else -1
        w = wobble * (1 if i % 2 == 0 else -1)
        end = (
            cur[0] + sign * width * ux + w * vx + drift[0],
            cur[1] + sign * width * uy + w * vy + drift[1],
        )
        pts += sweep_2d(cur, end, n)
        cur = end
    return pts


def circle(revs=5, rx=100, ry=100, samples_per_rev=14, center=(500, 500), clockwise=True):
    """Circular or oval cursor loop."""
    direction = 1 if clockwise else -1
    total = int(revs * samples_per_rev)
    return [
        (
            round(center[0] + rx * math.cos(direction * 2 * math.pi * i / samples_per_rev)),
            round(center[1] + ry * math.sin(direction * 2 * math.pi * i / samples_per_rev)),
        )
        for i in range(total + 1)
    ]


passed = 0


def test(fn):
    global passed
    fn()
    passed += 1


@test
def a_brisk_shake_fires_once_at_the_default():
    assert len(run(shake(8))) == 1


@test
def a_straight_move_never_fires():
    for s in range(1, 11):
        assert run(sweep(0, 1800, 80), strength=s) == [], s


@test
def small_jitter_never_fires():
    for s in range(1, 11):
        assert run(shake(14, width=20), strength=s) == [], s


@test
def slow_back_and_forth_never_fires():
    # ~400ms legs: pointing back and forth, scrubbing a timeline, selecting.
    for s in range(1, 11):
        assert run(shake(10, n=25), strength=s) == [], s


@test
def a_pause_breaks_the_shake():
    pts = shake(3) + [500] * 30 + shake(3)
    assert run(pts) == []


@test
def strength_orders_how_much_it_takes():
    # A short, narrow flick: only the easy end fires.
    flick = shake(4, width=50)
    assert run(flick, strength=10), "10 should fire"
    assert run(flick, strength=4) == [], "4 should not"
    # A long, wide shake fires everywhere.
    big = shake(9, width=160)
    for s in range(1, 11):
        assert run(big, strength=s), s


@test
def presets_are_monotonic():
    prev = None
    for s in range(1, 11):
        p = sw.strength_preset(s)
        if prev:
            assert p["distance"] <= prev["distance"]
            assert p["reversals"] <= prev["reversals"]
            assert p["max_leg_ms"] >= prev["max_leg_ms"]
        prev = p
    assert sw.strength_preset(0) == sw.strength_preset(1)
    assert sw.strength_preset(99) == sw.strength_preset(10)


@test
def cooldown_spaces_out_repeats():
    fired = run(shake(40))
    assert len(fired) >= 2, fired
    for a, b in zip(fired, fired[1:]):
        assert b - a >= 1.2 - 1e-6, fired


@test
def vertical_shakes_count_too():
    assert len(run(shake(8), axis="y")) == 1


@test
def diagonal_shakes_count_at_any_angle():
    for angle in (22.5, 45, 67.5, 110, 135, 160):
        assert len(run_2d(shake_angle(8, angle, width=140))) == 1, angle


@test
def human_wobble_and_drift_still_count():
    # Slight perpendicular wobble (~10 deg) during a horizontal or diagonal shake.
    wobbly = shake_angle(8, 35, width=150, wobble=20)
    assert len(run_2d(wobbly)) == 1
    # Shaking horizontally while drifting downward (e.g. mid-drag).
    drifting = shake_angle(8, 0, width=150, drift=(0, 15))
    assert len(run_2d(drifting)) == 1


@test
def shake_right_after_fast_perpendicular_drag_counts():
    # Fast vertical file drag immediately followed by a horizontal shake.
    drag = sweep_2d((500, 100), (500, 500), 8)
    pts = drag + shake_angle(8, 0, width=140, start=(500, 500))[1:]
    assert len(run_2d(pts)) == 1


@test
def circular_movements_never_fire():
    for s in range(1, 11):
        for r in (50, 100, 180):
            for spr in (10, 14, 20):
                for cw in (True, False):
                    pts = circle(revs=6, rx=r, ry=r, samples_per_rev=spr, clockwise=cw)
                    assert run_2d(pts, strength=s) == [], (s, r, spr, cw)


@test
def oval_movements_never_fire():
    # Imperfect human circles (up to 3:1 ovals), both horizontal and vertical.
    for s in range(1, 11):
        for rx, ry in ((120, 80), (140, 70), (150, 60), (150, 50), (60, 150)):
            pts = circle(revs=6, rx=rx, ry=ry, samples_per_rev=14)
            assert run_2d(pts, strength=s) == [], (s, rx, ry)


@test
def spirals_never_fire():
    for s in range(1, 11):
        pts = []
        for i in range(90):
            r = 40 + 1.8 * i
            a = 2 * math.pi * i / 14
            pts.append((round(500 + r * math.cos(a)), round(500 + r * math.sin(a))))
        assert run_2d(pts, strength=s) == [], s


@test
def square_and_triangle_loops_never_fire():
    sq_corners = [(400, 400), (560, 400), (560, 560), (400, 560)]
    square = [sq_corners[0]]
    for i in range(24):
        square += sweep_2d(sq_corners[i % 4], sq_corners[(i + 1) % 4], 4)

    tri_corners = [(500, 380), (640, 600), (360, 600)]
    triangle = [tri_corners[0]]
    for i in range(24):
        triangle += sweep_2d(tri_corners[i % 3], tri_corners[(i + 1) % 3], 5)

    for s in range(1, 11):
        assert run_2d(square, strength=s) == [], ("square", s)
        assert run_2d(triangle, strength=s) == [], ("triangle", s)


@test
def figure_eight_never_fires():
    pts = [
        (
            round(500 + 140 * math.sin(2 * math.pi * i / 16)),
            round(500 + 60 * math.sin(4 * math.pi * i / 16)),
        )
        for i in range(96)
    ]
    for s in range(1, 11):
        assert run_2d(pts, strength=s) == [], s


@test
def stuttering_one_way_drag_never_fires():
    pts, x = [(100, 500)], 100
    for _ in range(6):
        pts += sweep_2d((x, 500), (x + 400, 500), 6)
        x += 400
        pts += sweep_2d((x, 500), (x - 95, 500), 5)
        x -= 95
    assert run_2d(pts, strength=4) == []


@test
def shake_immediately_after_circles_still_fires():
    pts = circle(revs=3, rx=100, ry=100, samples_per_rev=14)
    pts += shake_angle(8, 0, width=150, start=pts[-1])[1:]
    assert len(run_2d(pts, strength=4)) == 1


@test
def casual_moderate_back_and_forth_does_not_fire_at_default():
    # ~75px at ~224ms/leg: casual mouse movement, not a deliberate shake.
    assert run(shake(10, width=75, n=14), strength=4) == []


@test
def a_drag_shows_as_dnd_on_any_monitor():
    idle = {"name": "eDP-1", "solitaryBlockedBy": ["WINDOWED", "CANDIDATE"]}
    dragging = {"name": "DP-1", "solitaryBlockedBy": ["WINDOWED", "DND"]}
    assert sw.drag_state([idle]) == "nodrag"
    assert sw.drag_state([idle, dragging]) == "drag"
    assert sw.drag_state([{"name": "eDP-1", "solitaryBlockedBy": []}]) == "nodrag"


@test
def no_answer_from_hyprland_is_unknown():
    assert sw.drag_state([{"name": "eDP-1"}]) == "unknown"
    assert sw.drag_state([]) == "unknown"
    assert sw.drag_state({"error": "nope"}) == "unknown"
    assert sw.drag_state([{"name": "eDP-1", "solitaryBlockedBy": "DND"}]) == "unknown"


print("shake: %d passed" % passed)
