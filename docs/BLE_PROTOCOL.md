# AirPods proximity-pairing advertisement (verified on Jash's AirPods Pro 2 USB-C)

Read with CoreBluetooth: `CBCentralManager.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])`, then `advertisementData[CBAdvertisementDataManufacturerDataKey]`.

## Byte layout (index into the manufacturer data, including the company ID)

| Byte | Meaning |
|---|---|
| 0-1 | Apple company ID `4C 00` |
| 2 | Type `0x07` = proximity pairing |
| 3 | Length `0x19` |
| 4 | Prefix |
| 5-6 | Model, little-endian. `0x2024` = AirPods Pro 2 (USB-C) |
| 7 | Status flags |
| 8 | Bud batteries: high nibble / low nibble, value x10 = %, `0xF` = unavailable |
| 9 | High nibble = charging flags, low nibble = case battery (`0xF` = unavailable) |
| 10 | Lid / misc (changes often, not needed for v1) |

Each bud broadcasts its own advertisement, so packets alternate between the two buds. Counts below are the same whichever bud is broadcasting.

## Verified decoding

| Signal | Rule | Evidence |
|---|---|---|
| Buds in ear | `bit1 + bit3` of byte 7 (`0x02` this bud, `0x08` other bud) | `0x2B` and `0x0B` seen with both buds in ears; `0x53`, `0x13`, `0x73`, `0x03` with one |
| Buds in case | `popcount((byte9 >> 4) & 0b11)` | charging nibble `1011` both in case, `1001` / `1010` one out, `1000` both out |
| Case battery unavailable | byte 9 low nibble = `0xF` | appears when the broadcasting bud is out of the case |

Not decoded and not needed: the left/right flip bit and byte 10. Lid close stops the broadcasts entirely (treat as silence).

## Real samples (status byte / charging nibble) for parser tests

| Situation | status | chg nibble | expected in_ear | expected in_case |
|---|---|---|---|---|
| Both in case, lid open | `0x55`, `0x35`, `0x75`, `0x15`, `0x14` | `1011` | 0 | 2 |
| One bud out, not in ear | `0x71`, `0x11` | `1001` / `1010` | 0 | 1 |
| One bud in ear, other in case | `0x73`, `0x13`, `0x53` | `1001` / `1010` | 1 | 1 |
| One in ear, other out of case | `0x03` | `1000` | 1 | 0 |
| Both in ears | `0x2B`, `0x0B` | `1000` | 2 | 0 |
| Both out, neither in ear | `0x00` | `1000` | 0 | 0 |

Captured with `scripts/airpods_scan.swift` on 2026-12-19.
