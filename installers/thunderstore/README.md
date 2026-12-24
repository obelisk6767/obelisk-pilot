# Obelisk Pilot

Get a second opinion on your next hand, press **G** to play it, or watch
**Obelisk 1.0** take a run from the first blind to the final boss.
The model runs on your CPU. It needs no API key, Python environment or
network connection to make predictions.

## Install

Use the Steam desktop edition of Balatro. Close the game and keep only one
copy of Pilot in your active profile.

- **Mod manager** — Install Obelisk Pilot and its Lovely dependency in the same
  profile. Launch the game through the manager with mods enabled.
- **Manual** — Install [Lovely 0.10.0](https://github.com/ethangreen-dev/lovely-injector/releases/tag/v0.10.0).
  Create a `Pilot` folder in your Lovely mod directory and extract this package
  inside it. On Windows, check for `%APPDATA%\Balatro\Mods\Pilot\lovely.toml`.

Pilot works without Steamodded. For best results, use a profile with vanilla
cards and rules. Pilot skips unsupported positions, including hands with more
than 16 cards.

## Play

Pilot starts in **Hint**. Blue arrows mark cards to play, red crosses mark
discards and gold stars mark targets. Corners highlight buttons and shop items.

| Key | Action |
| --- | --- |
| **G** | Execute the highlighted move once |
| **F7** | Toggle Hint and Auto |
| **F8** | Pause automation and open Settings |
| **F8 → K** | Rebind the step key |
| **F8 → B** | Toggle background play |
| **F8 → N** | Toggle automatic restarts on the same deck and stake |
| **F8 → S** | See wins and losses by model, deck and stake |

**Auto plays on your current save.** It can spend money, sell jokers and
skip blinds. Changing profiles, leaving a run, or starting or loading a run
yourself returns Pilot to Hint. Background play and automatic restarts start
disabled. Press **F7** during the three-second countdown to cancel a restart.

Results count only when one model makes every move. Both the step key and
Auto qualify. A manual move or sort excludes the run. If Pilot reports unsaved
stats, keep the game open until the warning clears.

To uninstall, disable Pilot in your profile or move its folder outside
the mod directory. Your saves, settings and result history stay in place.

## Credits

Obelisk 1.0 is a local policy trained with reinforcement learning. Generative
AI was used to write code and documentation. Pilot is an independent
single-player mod. Balatro is required and is sold separately.
