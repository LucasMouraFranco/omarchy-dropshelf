"""python3 -I tests/test_pointer_target.py"""

import importlib.machinery
import importlib.util
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "..", "bin", "pointer-target")
loader = importlib.machinery.SourceFileLoader("pointer_target", SCRIPT)
spec = importlib.util.spec_from_loader("pointer_target", loader)
pt = importlib.util.module_from_spec(spec)
loader.exec_module(pt)

MONITORS = [
    {"activeWorkspace": {"id": 1}, "specialWorkspace": {"id": 0}},
    {"activeWorkspace": {"id": 3}, "specialWorkspace": {"id": -98}},
]


def client(cls, ws, at, size, **extra):
    c = {"class": cls, "workspace": {"id": ws}, "at": at, "size": size, "mapped": True, "hidden": False}
    c.update(extra)
    return c


CLIENTS = [
    client("nautilus", 1, [0, 30], [1200, 1300]),
    client("hidden-tab", 1, [1200, 30], [1200, 1300], hidden=True),
    client("other-workspace", 2, [1200, 30], [1200, 1300]),
    client("chromium", 3, [2400, 0], [2560, 1440]),
    client("scratchpad", -98, [100, 100], [300, 300]),
]

passed = 0


def test(fn):
    global passed
    fn()
    passed += 1


@test
def finds_a_shown_window():
    assert pt.window_at(600, 600, CLIENTS, MONITORS) == "nautilus"
    assert pt.window_at(3000, 500, CLIENTS, MONITORS) == "chromium"


@test
def ignores_hidden_and_other_workspaces():
    assert pt.window_at(1800, 600, CLIENTS, MONITORS) is None


@test
def counts_a_shown_special_workspace():
    junk = [c for c in CLIENTS if c["class"] == "scratchpad"]
    assert pt.window_at(150, 150, junk, MONITORS) == "scratchpad"


@test
def nothing_under_the_bar_gap():
    assert pt.window_at(600, 10, CLIENTS, MONITORS) is None


@test
def survives_junk():
    assert pt.window_at(1, 1, None, None) is None
    assert pt.window_at(1, 1, [{"at": "x"}, 5, {}], MONITORS) is None


print("pointer-target: %d passed" % passed)
