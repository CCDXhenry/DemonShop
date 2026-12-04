"""Deterministic horror recipes for the project-local audio mastering pipeline."""
import json
from pathlib import Path

import numpy as np

SPECS = json.loads(Path(__file__).with_name("horror_sfx_catalog.json").read_text("utf-8"))

CUES = {
    # Fundamental Hz, brightness, onset positions as fractions of clip length.
    "NightStart": (91, .05, (.01,)), "DayStart": (440, .02, (.02, .23, .44)),
    "FogWarn": (105, .12, (.02, .24, .47)), "FogApproach": (93, .38, (.03, .32, .53)),
    "FogSpotted": (170, .70, (.03, .30)), "FogChase": (65, .50, (.02, .26)),
    "FogCleared": (293, .24, (.02, .46)), "RitualAppear": (130, .51, (.01, .28)),
    "RitualErase": (190, 1.2, (.015,)), "RitualComplete": (330, .12, (.02, .32)),
    "RitualSummon": (54, .55, (.01, .22)), "EggMutate": (82, .55, (.01, .32, .63)),
    "EggEscape": (272, .92, (.015, .23, .34)), "EggSpawn": (98, .28, (.015, .22)),
    "EggWarn": (320, .63, (.025,)), "EggShellKnock": (158, .19, (.02,)),
    "EggHit": (220, .56, (.012, .16)), "EggBreak": (163, .85, (.015, .17, .26, .39)),
    "EggHatch": (67, 1.05, (.016, .19, .28, .35, .48)),
}

MONSTERS = {
    "A": (82, .45), "B": (230, .83), "C": (48, .31),
}

MONSTER_ACTIONS = {
    "Footstep": (.80, .54, (.016,)), "Roar": (1.02, 1.0, (.02,)),
    "Alert": (1.25, .62, (.015, .24)), "Attack": (.89, 1.38, (.015, .26)),
    "Despawn": (.77, 1.16, (.06, .29, .52)), "Die": (.69, .88, (.02, .45)),
}


def low_pass(noise, width):
    kernel = np.ones(width) / width
    padded = np.pad(noise, (width // 2, width // 2), mode="wrap")
    return np.convolve(padded, kernel, mode="valid")[:len(noise)]


def periodic(t, duration, hz, phase=0):
    return np.sin(2 * np.pi * round(hz * duration) * t / duration + phase)


def synthesize_loop(name, t, duration, noise, slow):
    phase = t / duration
    if name.endswith("Heartbeat"):
        beats = 2
        heart = np.zeros(len(t))
        for offset, level, width in ((.18, 1, .032), (.33, .61, .027)):
            cycle = (phase * beats - offset + .5) % 1 - .5
            heart += level * np.exp(-(cycle / width) ** 2)
        hz = 56 if name == "ChaseHeartbeat" else 43
        return heart * (.84 * periodic(t, duration, hz) + 1.6 * slow)

    if name == "BGMNight":
        motif = np.sin(2 * np.pi * phase) ** 8
        chord = sum(weight * periodic(t, duration, hz) for hz, weight in
                    ((55, .42), (82.4, .16), (110.15, .13), (130.81, .11)))
        return (.73 + .18 * periodic(t, duration, .12)) * chord + motif * (
            .13 * periodic(t, duration, 146.83) + .08 * periodic(t, duration, 164.81)
        ) + 2.4 * slow

    if name.startswith("Monster"):
        hz, grit = MONSTERS[name[7]]
        breath = .52 + .44 * periodic(t, duration, {"A": .4, "B": .8, "C": .2}[name[7]])
        return breath ** 2 * (4 * slow + grit * 2 * low_pass(noise, 12)
                              + .12 * periodic(t, duration, hz))

    if name.startswith("Ritual"):
        danger = name == "RitualDanger"
        flutter = .75 + .24 * periodic(t, duration, 7 if danger else .5)
        hz = 87 if danger else 64
        return flutter * (.41 * periodic(t, duration, hz)
                          + .13 * periodic(t, duration, 2.04 * hz) + 2 * slow)

    hz, air, motor = {"DayAmbience": (116, 3.2, .13),
                      "NightAmbience": (71, 4.3, .09),
                      "FogAmbience": (42, 7.4, .13)}[name]
    swell = .67 + .19 * periodic(t, duration, .23) + .10 * periodic(t, duration, .44, 1.3)
    return swell * (air * slow + .9 * low_pass(noise, 19) + motor * periodic(t, duration, hz))


def synthesize(spec, sample_rate):
    name, duration = spec["name"], spec["duration"]
    t = np.arange(round(sample_rate * duration)) / sample_rate
    noise = np.random.default_rng(spec["seed"]).uniform(-1, 1, len(t))
    slow = low_pass(noise, 121)
    if spec["loop"]:
        return synthesize_loop(name, t, duration, noise, slow)

    monster = name.startswith("Monster")
    if monster:
        hz, grit = MONSTERS[name[7]]
        scale, texture, strikes = MONSTER_ACTIONS[name[8:]]
        hz *= scale
        grit *= texture
        if name[7] == "B" and name[8:] in {"Alert", "Despawn"}:
            strikes = (.025, .18, .33, .48)
    else:
        hz, grit, strikes = CUES[name]

    result = np.zeros(len(t))
    grain = .65 * noise + 3.4 * low_pass(noise, 23) + 3.6 * slow
    rising = name in {"DayStart", "RitualComplete", "FogApproach"}
    for index, onset in enumerate(strikes):
        elapsed = t - duration * onset
        age = np.maximum(elapsed, 0)
        partial = hz * ((1.18 if rising else .81) ** index)
        pitch = 2 * np.pi * (partial * age + .19 * partial * -np.expm1(-13 * age) / 13)
        attack = -np.expm1(-age * (48 if name.endswith("Roar") else 310))
        tail = np.exp(-age * (5.4 + index * 1.8) / duration)
        body = .8 * np.sin(pitch) + .24 * np.sin(pitch * 2.06) + .1 * np.sin(pitch * 3.35)
        texture = grit * grain * np.exp(-age * (2 if name.endswith("Roar") else 8))
        result += attack * tail * (body + texture)
    result -= np.average(result)
    return result

