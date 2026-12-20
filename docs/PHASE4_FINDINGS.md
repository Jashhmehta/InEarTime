# Phase 4: what the iPhone really does

Measured on 20 December 2026 on the real hardware: iPhone 16 (iOS 27.0.1),
AirPods Pro 2 (USB-C), with the Mac's one-second BLE advertisement log as
independent ground truth. The Mac reads `buds_in_ear` and `buds_in_case`
straight from the proximity-pairing advertisement, so it can say where the
buds physically were without relying on anyone's memory or button taps.

This document exists because the original Phase 4 mapping in `CLAUDE.md` was
written from assumptions, and three of its five rules turned out to be wrong.

## The decisive runs

### Buds on a desk, not in the case

| Time | Mac (BLE) | iPhone |
|---|---|---|
| 18:07:22.5 | `ear=2 case=0` | motion streaming, ~50/s |
| 18:07:24.6 | `ear=1 case=0` | disconnect flapping |
| 18:07:27.7 | `ear=0 case=0` | route gone, motion stopped |
| 18:07:27 → 18:14:48 | `ear=0 case=0`, 184 readings | **nothing logged, 7m 21s** |

### Buds in a trouser pocket, walking

| Time | Mac (BLE) | iPhone |
|---|---|---|
| 18:14:48.4 | `ear=0 case=0` | route appears, brief reconnect |
| 18:14:51.9 | `ear=0 case=0` | `rot avg 11.37 rad/s, 0.93 g` — violent handling |
| 18:14:51.8 | `ear=0 case=0` | route gone, motion stopped |
| 18:14:52 → 18:20:38 | `ear=0 case=0` | **nothing logged, 5m 45s** |

The Mac's RSSI fell to −65 dBm around 18:15–18:16 and recovered to −44 dBm by
18:20, which independently confirms the buds moved away and came back. They
were genuinely being carried, and they disconnected anyway.

In both runs the Mac reports `case=0` throughout, so the buds were out of the
case as well as out of the ears. The iPhone cannot distinguish those two runs
from each other, nor from the buds being in the case.

## Conclusions

1. **Motion streaming is a reliable `in_ear` signal.** It stops within about
   1.5 s of the buds leaving the ears and stays stopped for as long as they
   are out, whether stationary or carried.
2. **The phone cannot detect `in_case`.** Desk, pocket and case all produce
   exactly the same thing: route gone, motion gone. The original rule, that a
   route disappearing within 15 s of a motion disconnect means `in_case`, is
   wrong on both counts — the route goes in about 1 s, not 15, and its going
   says nothing about the case. `in_case` stays the Mac's job.
3. **"Motion stopped while the route is still present" never happened.** The
   route always vanished together with the motion, so the `out_of_case` branch
   is retained only for completeness.
4. **Holding the buds in your hand can read as `in_ear`** for a few seconds.
   On 20 Dec at 17:39 motion streamed for 22 s with both buds out of the ears
   and held in the hand. The likely cause is fingers over the skin sensors
   fooling ear detection. It self-corrects on putting them down.

## Rejected: inferring the ear from how still the bud is

The idea was that a bud on a desk is perfectly still while a bud in an ear
never is, so the variance of the motion data might separate them. It was
implemented and measured before being rejected, and the logging is still in
`DebugProbe.swift`.

Wearing them while sitting deliberately still gave a gravity wander of
0.44–0.55° and a rotation rate average of about 0.017 rad/s, which is low but
measurable. No desk figure was ever obtained, and none can be: the buds
disconnect when set down, so **no motion data arrives at all**. There is
nothing to classify.

The idea fails in principle too. Motion flows in exactly two situations: a bud
in an ear, or a bud out of an ear being moved. A bud in a pocket during a walk
moves far more than one in a stationary head, so stillness would rank it as
*more* alive, not less. The signal cannot help where help is needed.

## Still unverified

Whether the silent `.playback` + `.mixWithOthers` audio session interrupts or
ducks YouTube and Instagram reels. Nothing tested so far touches this, and it
decides whether the iPhone tracker is viable at all.
