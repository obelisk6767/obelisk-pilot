<p align="center">
  <img src="docs/icon.png" width="92" height="92" alt="">
</p>

<h1 align="center">Obelisk Pilot</h1>

<p align="center">
  An offline AI assistant for Balatro.<br>
  Preview the next move, play it with one key, or let Pilot finish the run.
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#controls">Controls</a> ·
  <a href="#model">Model</a> ·
  <a href="#build-from-source">Build</a>
</p>

![Pilot marks five cards for an ace-high straight and shows the G shortcut.](docs/hint.png)

Press **G** to play the straight marked in blue, or choose your own hand.
Pilot also suggests discards, blinds, purchases, card order and consumable targets.
**Obelisk 1.0** runs on your CPU without Python, an API key or Steamodded.

## Install

Close the Steam edition of Balatro. Choose one package from a successful
**Actions → Build** run or [build it locally](#build-from-source).
Keep only one copy of Pilot active.

### Windows with r2modman

1. In [r2modman](https://thunderstore.io/c/balatro/p/ebkr/r2modman/), select **Balatro** and open a profile.
2. Install [Lovely 0.10.0](https://thunderstore.io/c/balatro/p/Thunderstore/lovely/) in that profile.
3. Open **Settings → Profile → Import local mod** and select `Obelisk-Pilot-r2modman.zip`. Keep the ZIP intact.
4. Enable both mods and click **Start modded**.

To uninstall, remove Pilot from the profile. Keep Lovely if other mods use it.

### macOS on Apple Silicon or Intel

1. Open `Obelisk-Pilot-macOS.dmg` and drag **Obelisk Pilot** to **Applications**.
2. Start Steam, then open **Obelisk Pilot**. Select `Balatro.app` if prompted.

The app bundles [Lovely 0.10.0](https://github.com/ethangreen-dev/lovely-injector/releases/tag/v0.10.0)
and uses a temporary mod directory. It is ad hoc signed and has no Apple notarization.
Launch Balatro directly from Steam to bypass Pilot. Replace the app to upgrade
or move it to Trash to uninstall.

## Controls

Pilot starts in **Hint**. Blue arrows mark plays, red crosses mark discards and
gold stars mark targets. Corners frame buttons and shop items. Red corners mark a sale.

| Key | Action |
| --- | --- |
| **G** | Execute the displayed move once, including its targets. |
| **F7** | Switch between Hint and Auto. |
| **F8** | Open or close Settings. Automation pauses while Settings is open. |
| **F8 → K** | Rebind the step key. Escape cancels. |
| **F8 → B** | Allow Auto to play in the background. |
| **F8 → N** | Toggle automatic restarts on the same deck and stake with a fresh seed. |
| **F8 → S** | View wins and losses by model, deck and stake. |

Click **Pilot** above the deck to open Settings. Some Mac keyboards require **Fn**
with the function keys.

**Auto acts on your current save.** It can spend money, sell jokers and skip blinds.
Leaving a run, changing profiles or manually starting or loading a run returns
Pilot to Hint. Background play and automatic restarts are off by default.
Press **F7** during the three-second countdown to cancel a restart.

## Model

Obelisk 1.0 uses the exponential moving average weights from training step 320,000.
It chooses the highest-scoring legal action and its targets. Pilot works best with
vanilla Balatro and skips unsupported positions, including hands larger than 16 cards.

The model won **561 of 1,000 simulated runs (56.1%)** on Red Deck, Gold Stake.
The same [evaluation seeds](CONTRIBUTING.md#obelisk-10-evaluation) tracked progress
during training. Live games can draw different cards and tags from the same seed.

## Saves and results

Pilot saves the last scored hand with the run. A result counts when one model
makes every move through **G** or **Auto**. A manual move, a manual sort or a
second model's move excludes the run. Results under `u320k` appear as Obelisk 1.0.

Find `pilot-settings.txt` and `<profile>/pilot-results.tsv` in the Balatro save folder.

- Windows — `%APPDATA%\Balatro`
- macOS — `~/Library/Application Support/Balatro`

If **Pilot stats unsaved. Retrying** appears, automatic restarts pause.
Keep the game open until the warning clears. Quitting discards pending results.

## Build from source

The [weights](Pilot/weights/obelisk-1.0.bin) are included in a regular clone.
Run these commands from the repository root with Python 3.9+.
On Windows, use `python` in place of `python3`.

| Target | Command | Requirements |
| --- | --- | --- |
| r2modman ZIP | `python3 tools/build.py r2modman` | Python standard library, offline on any platform |
| macOS DMG | `python3 tools/build.py macos` | Mac with Apple Command Line Tools |
| Both | `python3 tools/build.py all` | Same as macOS |

The macOS build downloads and verifies Lovely on first use. Find the packages
and `SHA256SUMS` in `dist/`. See [Development](CONTRIBUTING.md) for tests,
local launching and model integration.

## Project status

Obelisk Pilot is an independent single-player mod. Balatro is sold separately.
Licensing for the code and model weights is undecided.
Bundled third-party components retain their own licenses.
