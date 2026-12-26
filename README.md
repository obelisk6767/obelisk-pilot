<p align="center">
  <img src="docs/icon.png" width="92" height="92" alt="">
</p>

<h1 align="center">Obelisk Pilot</h1>

<p align="center">
  An offline AI assistant for Balatro.<br>
  Preview a move in <strong>Hint</strong>, press <kbd>G</kbd> to play it, or switch to <strong>Auto</strong> with <kbd>F7</kbd>.
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#controls">Controls</a> ·
  <a href="#model">Win rate</a> ·
  <a href="#build-from-source">Build</a>
</p>

![In Auto, Pilot marks the ace through ten with blue arrows, plays the straight and scores 324 chips.](docs/auto.gif)

*The blue arrows mark an ace-high straight. Auto scores **324 chips** against a
target of **300**, clearing the Small Blind with three hands to spare.*

**Obelisk 1.1** comes with Pilot and runs on your CPU. You can play offline
without Python, an API key or Steamodded.

## Reading a hint

Pilot starts in **Hint** and waits for you. Press **G** to take just the marked
action, or make your own move and Pilot will update its suggestion.

| Buffoon Pack | Big Blind |
| --- | --- |
| [![Gold corners frame the Joker on the right in a two-card pack.](docs/pack.png)](docs/pack.png) | [![Red crosses mark both nines, the four and the three for discard.](docs/hint.png)](docs/hint.png) |
| **Choose #2** · Gold corners frame the Joker on the right. | **Discard 4** · Keep both jacks and both tens. |

Blue arrows mark cards to play. Gold stars mark targets for a consumable.
Pilot also points out blind skips, shop purchases, sales and card swaps.

## Install

Open [GitHub Releases](https://github.com/obelisk6767/obelisk-pilot/releases)
and choose the r2modman ZIP or macOS DMG under **Assets**. For development
builds, use a successful **Actions → Build** run or [build locally](#build-from-source).
Close the Steam edition of Balatro before installing. Keep only one copy of Pilot active.

### Windows with r2modman

1. In [r2modman](https://thunderstore.io/c/balatro/p/ebkr/r2modman/), select **Balatro** and open a profile.
2. Install [Lovely 0.10.0](https://thunderstore.io/c/balatro/p/Thunderstore/lovely/) in that profile.
3. Open **Settings → Profile → Import local mod** and select `Obelisk-Pilot-r2modman.zip`. Keep the ZIP intact.
4. Enable both mods and click **Start modded**.

To uninstall, remove Pilot from the profile. Keep Lovely if other mods use it.

### macOS on Apple Silicon or Intel

1. Download `Obelisk-Pilot-macOS.dmg` and `SHA256SUMS` from the same release.
   In Terminal, run `shasum -a 256 ~/Downloads/Obelisk-Pilot-macOS.dmg`.
   Compare the result with the DMG entry in `SHA256SUMS`. Stop if they differ.
2. Open the DMG and drag **Obelisk Pilot** to **Applications**.
3. Start Steam, then open **Obelisk Pilot**. Select `Balatro.app` if prompted.

**First launch** — Pilot is ad hoc signed and has no Apple notarization.
If macOS cannot verify the developer, check the download source and checksum
before following [Apple's guidance](https://support.apple.com/en-us/102445)
under **System Settings → Privacy & Security**. Stop if macOS reports malware or damage.

The app bundles [Lovely 0.10.0](https://github.com/ethangreen-dev/lovely-injector/releases/tag/v0.10.0)
and uses a temporary mod directory.
Launch Balatro directly from Steam to bypass Pilot. Replace the app to upgrade
or move it to Trash to uninstall.

## Controls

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

The [Obelisk 1.1 benchmark](CONTRIBUTING.md#obelisk-11-evaluation) covers
**1,000 simulated runs**, each with a different seed.

| Deck | Stake | Wins | Losses | Win rate |
| --- | --- | ---: | ---: | ---: |
| Red Deck | Gold Stake | 629 | 371 | **62.9%** |

The same seed can produce different cards and tags in a live game.
Press **F8**, then **S** to check your own results by deck and stake.

Pilot works best with vanilla Balatro. For hands larger than 16 cards, Obelisk
chooses from the leftmost 16 in their current order. As cards leave, others
move into view. Pilot always includes the card forced by Cerulean Bell when
selecting cards, even if it falls outside that window. All held cards still
count toward the game's effects.

## Saves and results

Pilot saves the last scored hand with the run. A result counts when one model
makes every move through **G** or **Auto**. A manual move, a manual sort or a
second model's move excludes the run.

Find `pilot-settings.txt` and `<profile>/pilot-results.tsv` in the Balatro save folder.

- Windows — `%APPDATA%\Balatro`
- macOS — `~/Library/Application Support/Balatro`

If **Pilot stats unsaved. Retrying** appears, automatic restarts pause.
Keep the game open until the warning clears. Quitting discards pending results.

## Build from source

The [weights](Pilot/weights/obelisk-1.1.bin) are included in a regular clone.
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
