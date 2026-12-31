# Scrapstorm Lab

A goofy build-and-survive game for Roblox. You get a tiny floating platform and a pile of scrap. Build a shelter in 60 seconds, then survive a surprise disaster.

## Play it

1. Download `ScrapstormLab.rbxlx`.
2. In Roblox Studio, choose **File > Open from File** and pick it.
3. Press **Play** (F5). The map builds itself when the game starts.

## Disasters

- **Wind:** gusts shove you and rip off blocks. Hide behind something solid.
- **Meteors:** they chase anyone without a roof.
- **Acid:** it rises, so climb.

Survive to earn coins, and spend them on more scrap. Up to 6 builders per round.

## Change it

| File | What it does |
|---|---|
| `src/Config.lua` | Timings, prices, block strengths and meteor settings |
| `src/GameServer.server.lua` | Map, rounds, building rules, disasters and saving |
| `src/GameClient.client.lua` | Screen display, building controls, wind and bouncing |

After editing a script, run `python3 build.py` to rebuild `ScrapstormLab.rbxlx`.

## Status

Early version. Tested with simulated bot players, not yet in a full Roblox playtest.
