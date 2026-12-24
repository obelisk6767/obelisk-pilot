<p align="center">
  <img src="docs/icon.png" width="92" height="92" alt="">
</p>

<h1 align="center">Obelisk Pilot</h1>

<p align="center">
  An offline AI assistant for Balatro.<br>
  See the next move, play it with one key, or let Pilot finish the run.
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#controls">Controls</a> ·
  <a href="#model">Model</a> ·
  <a href="#build-from-source">Build</a>
</p>

![Pilot marks the ace, king, queen, jack and ten for a straight. The panel shows Play 5 and the G key.](docs/hint.png)

The blue arrows suggest an ace-high straight. Press **G** to play all five cards or
choose your own hand. Pilot starts in **Hint** on every launch.

Pilot also handles discards, blinds, shops, packs, consumables and card order.
**Obelisk 1.0** runs locally on your CPU. No Python, API key or Steamodded is needed to play.

## Install

Use the desktop Steam edition of Balatro. Close the game and choose one installation method.
[Build from a checkout](#build-from-source) or download a platform artifact
from a successful **Actions → Build** run on GitHub. Keep the Nexus Mods and
Thunderstore ZIPs intact for mod managers. Extract the other Actions artifacts first.

| Platform | Package | First launch |
| --- | --- | --- |
| Windows x64 | `Obelisk-Pilot-Windows-x64.exe` | Run the installer. Select `Balatro.exe` if prompted, then launch from Steam. |
| macOS, Apple Silicon or Intel | `Obelisk-Pilot-macOS.dmg` | Drag **Obelisk Pilot** to **Applications**. Open Steam, then open **Obelisk Pilot**. Choose `Balatro.app` if prompted. |
| Nexus Mods | `Obelisk-Pilot-Nexus.zip` | Manage Balatro with the [Vortex extension](https://www.nexusmods.com/site/mods/1315). Install the ZIP, enable Pilot and deploy. |
| Thunderstore | `Obelisk-Pilot-Thunderstore.zip` | Use a Balatro profile in Thunderstore Mod Manager or r2modman. Enable Pilot and Lovely, then launch modded. |
| Existing Lovely setup | `Obelisk-Pilot-Mod.zip` | Move any previous `Pilot` folder outside `Mods`. Extract the ZIP so the manifest is at `Mods/Pilot/lovely.toml`. |

Both installers include [Lovely 0.10.0](https://github.com/ethangreen-dev/lovely-injector/releases/tag/v0.10.0).
The EXE is unsigned. The Mac app is ad hoc signed and has no Apple notarization.

The store ZIPs include the model and require Lovely in the active profile.
For a manual Nexus install, extract into `Mods` so the patch is at
`Mods/Pilot/lovely/obelisk-pilot.toml`. For a manual Thunderstore install,
extract into a new `Mods/Pilot` folder so the patch is at `Mods/Pilot/lovely.toml`.
Remove the previous copy before switching methods.

## Controls

Start a run. Click **Pilot** above the deck or press **F8** to open Settings and
pause automation. Some Mac keyboards require **Fn** with the function keys.

| Key | Action |
| --- | --- |
| **G** | Execute the displayed move once, including its targets. |
| **F7** | Switch between Hint and Auto. |
| **F8** | Open or close Settings. |
| **F8 → K** | Rebind the step key. Escape cancels. |
| **F8 → B** | Allow Auto to keep playing in the background. |
| **F8 → N** | Toggle automatic restarts on the same deck and stake with a fresh seed. |
| **F8 → S** | View results by model, deck and stake. |

Blue arrows mark plays, red crosses mark discards and gold stars mark targets.
Corners frame the next button or item. Red corners indicate a sale.

**Auto acts on your current save.** It previews each move, rechecks the board, then
acts. It can spend money and sell jokers. Leaving the run, changing profiles,
or manually starting or loading a run returns Pilot to Hint. Only a restart
requested by Pilot on the same profile keeps Auto enabled.

Background play and automatic restart are off by default. Press **F7** during
the three-second countdown to cancel a restart.

## Model

**Obelisk 1.0** is a local policy trained with reinforcement learning. It uses the
320,000-step exponential moving average weights and chooses the highest-scoring
available action, then its targets. The [inference file](Pilot/weights/obelisk-1.0.bin)
is included in a normal Git clone.

The model won **561 of 1,000 simulated runs (56.1%)** on Red Deck, Gold Stake.
Training used the same [evaluation seeds](CONTRIBUTING.md#obelisk-10-evaluation)
to monitor successive checkpoints. Live games can draw different cards and tags
from the same seed. Pilot targets vanilla Balatro and skips unsupported positions,
including hands larger than 16 cards.

## Saves and upgrades

Pilot stores the last scored hand in the run. For a win or loss to count, use one
model for every move. Both **G** and **Auto** qualify. A manual move, a manual sort
or executing a second model's move excludes the run.

Find `pilot-settings.txt` and `<profile>/pilot-results.tsv` in the Balatro save directory.

- **Windows** — `%APPDATA%\Balatro`
- **macOS** — `~/Library/Application Support/Balatro`

Existing runs and results recorded under `u320k` appear as Obelisk 1.0. Pilot
leaves earlier ledger entries intact and keeps results from other models separate.

If a result cannot be saved, Pilot shows **Pilot stats unsaved. Retrying** in
either mode and pauses automatic restarts. Keep the game open until the warning
clears. Press **F7** during a countdown to cancel the restart. Retries continue
even if you switch profiles. Quitting discards any results still waiting to save.

<details>
<summary><strong>Upgrade, troubleshoot or uninstall</strong></summary>

- **Windows** — Close Balatro and run the EXE again. **Cancel** at any prompt or
  file picker leaves everything unchanged.
  - Choose **Yes** to update, repair or resume an interrupted setup. Reinstalling
    skips identical files and creates no backups. During an update, setup disables
    Pilot until all required files are in place. If setup stops, close Balatro,
    rerun the same EXE and choose **Yes** to finish.
  - Setup stops before overwriting edited or unmanaged files, a different
    `winmm.dll` or a legacy `version.dll`. If a previous installer cannot prove
    which files it wrote, setup leaves those files in place. Move conflicting
    files outside `Mods` before retrying.
  - Choose **No** to uninstall, then confirm. You can also open the confirmation
    directly with `.\Obelisk-Pilot-Windows-x64.exe --uninstall` in PowerShell.
    Setup checks ownership and file contents against `Mods/Pilot/.obelisk-install.json`.
    It preserves edits, extra files, saves, settings, results and old backups.
    If removal stops, rerun the same EXE and choose **No** to finish. Setup
    checks the identity of each remaining file so a replacement with identical
    contents stays in place.
    If an edited or extra Lovely manifest still loads Pilot, move that manifest
    outside `Mods` and retry.
  - **Keep Lovely** if another Windows account or mod manager profile might use
    this game. At the separate loader prompt, **No** (default) removes Pilot
    alone. **Yes** also removes `winmm.dll` if setup can verify its own unchanged
    copy and sees no other mods in your current profile.
  - Early EXEs had no install record. Setup recognizes a complete matching copy
    including both licenses. Continue only if you used the EXE. Its existing
    Lovely loader stays in place.
- **macOS** — Replace the app to upgrade or move it to Trash to uninstall. The launcher
  uses a temporary mod directory. Launching from Steam bypasses this copy of Pilot.
  If Balatro exits unexpectedly, the launcher reports the exit code or signal and
  saves one diagnostic (up to 64 KiB) at
  `~/Library/Logs/Obelisk Pilot/last-failure.log`. Review it for personal paths
  before sharing it.
- **Portable** — Move `Mods/Pilot` outside the mod directory to remove it.
- **Mod managers** — Disable or remove Pilot in the active profile. Deploy changes
  in Vortex. Leave Lovely installed if another mod uses it.
- **No panel** — Start a run, confirm the launch method and check for nested or
  duplicate Pilot folders. If a prediction fails, open Settings and retry in Hint.

</details>

## Build from source

From a fresh checkout, run one command at the repository root. The builder uses
Python 3.9+ and the standard library. ZIP builds work offline. Native installer
builds download Lovely once with curl and verify its SHA-256 hash.

| Build | Command | Additional tools |
| --- | --- | --- |
| macOS DMG | `python3 tools/build.py macos` | A Mac with Apple Command Line Tools |
| Windows EXE | `python tools/build.py windows` | Go 1.23+ on Windows, macOS or Linux |
| Portable ZIP | `python3 tools/build.py mod` | None |
| Nexus Mods and Thunderstore ZIPs | `python3 tools/build.py stores` | None |
| All packages | `python3 tools/build.py all` | A Mac with both toolchains |

Find the packages and `SHA256SUMS` in `dist/`. No Git LFS, training checkout or
model download is required. See [Development](CONTRIBUTING.md) for tests, local
launching and the model interface.

## Project status

Obelisk Pilot is an independent single-player mod. Balatro is required and is not
included. Licensing for the project code and model weights is undecided.
Bundled third-party components retain their own licenses.
