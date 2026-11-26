"""python3 -I tests/test_shake.py"""

import importlib.machinery
import importlib.util
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "..", "bin", "shake-watch")
loader = importlib.machinery.SourceFileLoader("shake_watch", SCRIPT)
spec = importlib.util.spec_from_loader("shake_watch", loader)
sw = importlib.util.module_from_spec(spec)
loader.exec_module(sw)

STEP = 0.016  # the watcher's polling interval while the pointer moves


def run(points, strength=4, axis="x"):
    """Feed positions along one axis; return the times a shake fired."""
    d = sw.ShakeDetector(**sw.strength_preset(strength))
    fired, last, t = [], None, 0.0
    for v in points:
        if v != last:
            d.moved(t)
            last = v
        x, y = (v, 500) if axis == "x" else (500, v)
        if d.feed(t, x, y):
            fired.append(round(t, 3))
        t += STEP
    return fired


def sweep(a, b, n):
    return [round(a + (b - a) * i / n) for i in range(1, n + 1)]


def shake(legs, width=140, n=6, start=500):
    """`legs` back-and-forth legs of `width` px, `n` samples (n*16ms) each."""
    pts, x = [start], start
    for i in range(legs):
        target = start + (width if i % 2 == 0 else 0)
        pts += sweep(x, target, n)
        x = target
    return pts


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


print("shake: %d passed" % passed)
