# Obelisk Pilot

Get a second opinion on a tricky hand. Press **G** to play the suggested move
once, or **F7** to let **Auto** take over. Obelisk Pilot is an offline AI
assistant for the Steam edition of Balatro. It runs on your CPU.

![Auto marks five cards with blue arrows, then plays an ace-high straight for 324 chips.](https://raw.githubusercontent.com/obelisk6767/obelisk-pilot/main/docs/auto.gif)

*The Small Blind needs 300 chips. Auto plays the straight for 324 and clears it in one hand.*

The included **Obelisk 1.1** model won **629 of 1,000 simulated runs (62.9%)**
on **Red Deck** at **Gold Stake**. The benchmark uses a fixed set of seeds.
Live results can differ, even on the same seed.

## What do the highlights mean?

Pilot starts in **Hint**. You can follow a suggestion with **G** or play your
own move. The hint updates as the cards change.

**In a pack**, gold corners frame the recommended pick. Here, **Choose #2**
points to the Joker on the right.

![Pilot frames the second of two Jokers in a Buffoon Pack.](https://raw.githubusercontent.com/obelisk6767/obelisk-pilot/main/docs/pack.png)

**At the next blind**, red crosses mark four cards to discard. Pressing **G**
keeps both jacks and both tens. Blue arrows mark cards to play, and gold stars
mark targets for a consumable.

![Four red crosses mark the two nines, the four and the three. The two pairs on the left stay in hand.](https://raw.githubusercontent.com/obelisk6767/obelisk-pilot/main/docs/hint.png)

## Play with r2modman

1. Open a Balatro profile in r2modman and install **Obelisk Pilot** with its [Lovely](https://thunderstore.io/c/balatro/p/Thunderstore/lovely/) dependency.
2. Enable one copy of Pilot, click **Start modded** and begin a run. You can play without Steamodded.

For a local ZIP, install Lovely first, then use **Settings → Profile → Import local mod**.

| Key | Action |
| --- | --- |
| **G** | Execute one suggested move |
| **F7** | Switch between Hint and Auto |
| **F8** | Open Settings and pause automation |
| **F8 → K** | Rebind the step key |
| **F8 → B** | Toggle background play |
| **F8 → N** | Toggle automatic restarts on the same deck and stake |
| **F8 → S** | View results by model, deck and stake |

Your record includes a run only when one model makes every move through
**G** or **Auto**. A manual move or sort excludes the run.

**Auto plays on your current save.** It can spend money, sell jokers and skip
blinds. Background play and automatic restarts are off by default. Press **F7**
during the three-second countdown to cancel a restart.

Use vanilla cards and rules for best results. To uninstall, remove Pilot from
the profile. Leave Lovely enabled if other mods use it.

## Credits

Generative AI helped write code and documentation. This independent mod
requires a separate copy of Balatro.
