"""Exercise the production snapshot audio block with Lune and a recording sound sink."""
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class CarrySoundTest(unittest.TestCase):
    def test_stack_and_landing_feedback(self):
        client = (ROOT / "Scripts-Game/ReplicatedStorage/Scripts/Client/Processing/ClientHudAndNoticeController.luau").read_text("utf-8")
        start = client.index("local currentHeld = callbacks.held()")
        end = client.index("local waiting = state.waitingHits", start)
        harness = """
local player = {UserId = 1}
local calls = {}
local Sound = {Play = function(name) table.insert(calls, name) end}
local positions = {}
local self = {bodies = {}}
function self:Held() return self.top end
function self.bodies:HasManualImpactPlayed() return self.played == true end
local state = self
local callbacks = { held = function() return self:Held() end }
local function step(previousItems, nextItems, top, animate, expected)
    calls = {}
    self.top = top
    local snapshot = {pool=0}
""" + client[start:end] + """
    assert(table.concat(calls, ",") == expected, "expected [" .. expected .. "] got [" .. table.concat(calls, ",") .. "]")
end
local a = {id="a", kind="Body", holder=1}
local b = {id="b", kind="Body", holder=1}
local ground = {id="b", kind="Body", location="Ground"}
local tossed = {id="b", kind="Body", location="Thrown", toss={started=123}}
step({}, {a=a}, a, false, "")
step({a=a}, {a=a,b=b}, b, true, "BodyPickup")
step({a=a,b=b}, {a=a,b=b}, b, true, "")
step({a=a,b=b}, {a=a,b=b}, a, true, "")
step({a=a,b=b}, {a=a,b=b}, b, true, "")
step({a=a,b=b}, {a=a,b=ground}, a, true, "BodyDrop")
step({a=a,b=ground}, {a=a,b=b}, b, true, "BodyPickup")
step({a=a,b=b}, {a=a,b=tossed}, a, true, "")
step({a=a,b=tossed}, {a=a,b=ground}, a, true, "BodyDrop")
step({a=a,b=tossed}, {a=a,b=ground}, a, false, "")
self.bodies.played = true
step({a=a,b=tossed}, {a=a,b=ground}, a, true, "")
"""
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp) / "carry-sfx.luau"
            script.write_text(harness, encoding="utf-8")
            subprocess.run(["lune", "run", str(script)], check=True)

