# InEarTime

Personal tracker for how long my AirPods Pro 2 are in my ears and out of the case.

- **Mac menu bar app** reads the AirPods' Bluetooth broadcasts (exact in-ear and in-case state per bud)
- **iPhone app** uses headphone motion in the background when I'm away from the Mac
- **Supabase** merges both into sessions in real time
- **iPhone widgets** show today's in-ear time with a live ticking timer

Not for the App Store. Built with Claude Code; see `CLAUDE.md` for the architecture, backend contract and tracking rules, and `docs/CHECKLIST.md` for setup.

Quick look at the raw signal: `swift scripts/airpods_scan.swift`
