# Development guide

## Local checks

Use Python 3.9+ and LuaJIT 2.1. The build tools use the Python standard library.
The runtime tests use the `luajit` executable on PATH. On macOS they can fall back
to Balatro's bundled framework. Set `LUA_LIB` to override the shared library path.

```sh
python3 tools/test.py
python3 tools/build.py mod
```

The suite runs without a game window. It checks the action encoder, invalid and
stale replies, settings migration, score recovery, restarts, stats and HUD geometry.
Fault tests deliberately reject sparse target lists and non-finite model scores.
For Obelisk 1.0, 64 decisions and target masks must agree with PyTorch. Three fixed positions
also check 17 action probabilities. macOS runs both Accelerate and portable math.

## Packages

See the [build targets](README.md#build-from-source) for commands and prerequisites.
To change the output directory, pass `--output DIRECTORY`. Windows users can use
`python` in place of `python3`.

List each runtime file in `RUNTIME_FILES` in [the builder](tools/build.py).
All packages use that list, including builds from a source archive without Git.
The builder checks the model hashes and caches verified Lovely archives in
`.build/cache/`. A warm cache supports offline builds. The Windows target runs the
Go installer tests with the embedded payload in temporary game directories.
They cover shared game folders, cancellation, manifest conflicts, file renames,
rollback and recovery after each step of an interrupted install, upgrade or removal.
The Mac target checks both architectures, the app signature and the disk image.
It runs the signed launcher against a stub game in a temporary home to test path
detection, cleanup and failure reports. Verify a build on macOS with
`(cd dist && shasum -a 256 -c SHA256SUMS)`. Separate builds in the same directory
retain verified packages. If a previous package has changed, rebuild that target
or use a fresh output directory. Use `all` to build every package from one revision.

Windows setup stores file hashes and ownership in a versioned receipt. During
an update, it disables the verified manifest before changing dependencies and
restores it last. Recovery checks the staged file's identity at its destination
and verifies its hash. Before removing the manifest, setup records the identity
and hash of each verified removal target, including Lovely if selected. Restoring
a deleted file during rollback updates its identity before publication. A failed
rollback keeps the recovery record.

Only the embedded package and [pinned releases](installers/windows/releases.go)
can supply paths to remove. Keep the original inventory intact for early EXEs
without receipts. Before retiring a shipped path, ensure it is covered by a
pinned inventory and test the upgrade and direct uninstall with the new EXE.

On macOS, `"./Play Pilot.command" --check` validates a local build and game path.
Omit `--check` to play using your regular save. Set `BALATRO_APP` to the full
path of `Balatro.app` to override detection.

[GitHub Actions](.github/workflows/build.yml) tests pull requests and builds on
pushes to `main`, version tags (`v*`) and manual runs. Successful non-PR jobs
upload artifacts. The workflow has read-only repository permissions.

For a release, set `version` under `[manifest]` in [lovely.toml](Pilot/lovely.toml)
to `MAJOR.MINOR.PATCH`. The builder uses that value for the Windows installer title,
both macOS bundle versions and Thunderstore metadata. Tag the same commit with a `v` prefix, such as
`v1.0.0`. A mismatched tag stops packaging. The model name is independent of the
mod version.

### Store packages

Run `python3 tools/build.py stores` for both ZIPs, or use `nexus` or `thunderstore`
for one. Each ZIP is a separate upload. Actions builds and checks the archives
without publishing to either site.

- **Nexus Mods** — Keep the `Pilot/` wrapper. The builder moves the patch into
  `Pilot/lovely/` for [Vortex](https://www.nexusmods.com/site/mods/1315).
  List Lovely as a requirement and disclose the use of generative AI for code
  and documentation under the [submission guidelines](https://help.nexusmods.com/article/28-file-submission-guidelines).
- **Thunderstore** — Keep the runtime at the archive root. The manager creates the
  install folder. Edit the [store README](installers/thunderstore/README.md) and
  [256 × 256 icon](installers/thunderstore/icon.png) here. The builder generates
  [manifest.json](https://wiki.thunderstore.io/mods/creating-a-package#manifest)
  with the same Lovely version as the native installers. Check that the matching
  [Lovely package](https://thunderstore.io/c/balatro/p/Thunderstore/lovely/) exists
  before updating it.

## Runtime map

- [Bootstrap](Pilot/bootstrap.lua) installs the Lovely hooks and reads the path
  supplied by the patch. Keep the manual install folder `Pilot` and the settings
  and save keys stable across upgrades.
- [Controller](Pilot/controller.lua) captures legal actions, sends observations to
  the [worker](Pilot/worker.lua) and revalidates the response before execution.
  Live game objects stay on the main thread.
- [Game](Pilot/game) owns actions, score history, the run ledger and restart logic.
  [HUD](Pilot/hud.lua) routes input. [UI](Pilot/ui) draws panels and card markers.
- [Profiles](Pilot/models/profiles.lua) pairs each adapter with an inference engine.
  The first entry is the default. An adapter implements `encode(snapshot)`. Its
  engine returns a predictor that emits `{index = 1, picks = {2, 5}}` using one-based
  positions in the offered actions and hand. Target lists must be dense, with
  no gaps or duplicate picks. Use an empty list for untargeted moves.

## Obelisk 1.0 evaluation

The greedy EMA policy at update 320,000 won 561 games and lost 439 on Red Deck,
Gold Stake. All 1,000 seeds were distinct. The simulator recorded zero refusals
and zero truncations. The same panel tracked progress across training checkpoints.

| Evaluation input | Value |
| --- | --- |
| BalatroNet and simulator revision | `371604f015f37b88ded836810b83d93427a95971` |
| Evaluation | `blind1000_4m_v2_shaping025_u320000_latest` |
| Frozen panel | `b_red-s8-blind1000` |
| Limits | 2,500 steps, 4 free moves |
| Checkpoint SHA-256 | `ea29827747a020204215d29019713907da4608cb8a971099351442e3faac0908` |
| Results SHA-256 | `5ac53863b14417a79576c899677023d63ba871dc7df68a6199389ac8e4e3a0d6` |

To reconstruct the panel, hash the ASCII string `balatronet-blind-b_red-s8:N`
with SHA-256 for each decimal index `N` from 0 through 999. Read the first
eight bytes as an unsigned little-endian integer. Take eight base-35 digits,
least significant first, using `123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ` as the
alphabet. For the results digest, sort by seed and hash the concatenated ASCII
rows `seed<TAB>won<LF>`, where `won` is 1 for a win and 0 for a loss.

Replaying the full evaluation requires the original simulator and checkpoint.
The [reference tests](tests/policy.lua) check inference on fixed positions.
They do not measure a live-game win rate.

## Changing a model

[The exporter](tools/export.py) needs the training environment, including PyTorch,
BalatroNet and its simulator. These dependencies are only needed for new exports.

```sh
python3 tools/export.py checkpoint.pt > Pilot/weights/example.bin
python3 tools/export.py checkpoint.pt --vectors 64 > tests/fixtures/example.lua
```

Register the profile, allow the file in [the ignore list](.gitignore), pin its
SHA-256 in [the builder](tools/build.py), and update
the fixed-position expectations in [the replay fixture](tests/fixtures/pc5si46r.lua).
Use a new model name to keep historical results separate. Reserve `legacy_name`
for a rename of identical weights. Keep training checkpoints,
personal saves and logs out of commits.

## Submitting changes

Keep each commit focused on one change. Write the subject in English using
[Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/).
Use a short imperative phrase without a final period. A scope is optional.

```text
feat: add a shortcut for the next move
fix(stats): count a resumed run only once
ci: verify the macOS launcher
```

When the reason for a change is unclear from the subject, leave a blank line and
explain it in the body. Mark breaking changes with `!` before the colon and
describe how to upgrade.

Before submitting a change, run the tests and build the affected targets. Describe
the behavior, platform and verification steps. For UI changes include a screenshot.
Format runtime Lua with StyLua and Go with gofmt. Leave generated fixtures unchanged
unless the reference data changes.
