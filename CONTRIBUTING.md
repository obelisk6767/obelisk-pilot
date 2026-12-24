# Development guide

## Local checks

Use Python 3.9+ and LuaJIT 2.1. The build tools use the Python standard library.
The runtime tests use the `luajit` executable on PATH. On macOS they can fall back
to Balatro's bundled framework. Set `LUA_LIB` to override the shared library path.

```sh
python3 tools/test.py
python3 tools/build.py r2modman
```

The suite runs without a game window. It checks the action encoder, invalid and
stale replies, settings migration, score recovery, restarts, stats and HUD geometry.
Fault tests deliberately reject sparse target lists and non-finite model scores.
For Obelisk 1.0, 64 decisions and target masks must agree with PyTorch. Three fixed positions
also check 17 action probabilities. On macOS the tests require both Accelerate
and portable math. The game can still fall back to portable math if Accelerate fails to load.

## Packaging

Use the [build commands](README.md#build-from-source) or pass `--output DIRECTORY`
to choose a destination. Both packages use `RUNTIME_FILES` and the model hashes in
[the builder](tools/build.py). Keep that list in sync with [Pilot](Pilot) so source
archives build without Git and exclude local files.

- **r2modman** creates a mod directory in the active profile. Keep `lovely.toml`,
  the model and the scripts at their original paths relative to `Pilot/` in the ZIP.
  The builder adds a [README and icon](packaging/r2modman) and generates the
  [Thunderstore manifest](https://wiki.thunderstore.io/mods/creating-a-package).
  Check the [Lovely dependency](https://thunderstore.io/c/balatro/p/Thunderstore/lovely/)
  when changing its version.
- **macOS** bundles the same files under `Resources/Pilot/`. The builder caches
  verified Lovely archives in `.build/cache/` for offline rebuilds. It checks both
  architectures, the app signature and the disk image. The [launcher tests](tests/launcher.py)
  use a [native test host](tests/launcher_stub.c) and an inert library in a temporary
  app copy to check cleanup and error reporting. CI also launches the signed package
  with the real Lovely loader and LuaJIT. To run that check locally, set
  `PILOT_TEST_LUA` to a native LuaJIT 2.1 dynamic library when building the DMG.
  The test host and LuaJIT stay outside the disk image.

Run `python3 tools/build.py all` on a Mac for a matched pair of packages.
Verify with `(cd dist && shasum -a 256 -c SHA256SUMS)`. Building one target
retains the other if its previous checksum matches.

On macOS, `"./Play Pilot.command" --check` validates a local build and game path.
Set `BALATRO_APP` to override detection. Omit `--check` to play using your regular
save. The launcher writes the latest failure report to
`~/Library/Logs/Obelisk Pilot/last-failure.log`. Review personal paths before sharing.

## Releases

[Build](.github/workflows/build.yml) tests and builds both packages on pull
requests, pushes to `main`, version tags and manual runs. CI compiles a pinned
LuaJIT release from verified source. On pushes and manual runs, **Verify**
downloads the original files, checks both formats and the packaged versions,
and uploads `SHA256SUMS`. Use **Actions → Build → Run workflow** to rehearse
these steps without publishing. Select the Intel option to test the backup Mac.

If GitHub reports that no Apple Silicon runner picked up the first macOS job
and the ZIP job passed, [Retry macOS](.github/workflows/retry-macos.yml) requests
one Intel retry. It reads job metadata with `checks: read` and requests the retry
with `actions: write`. It skips pull requests, manual cancellations and test
failures. GitHub also reruns dependent jobs, including publication for an eligible tag.

### Before the first release

In **Settings → Rules → Rulesets**, [import](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/creating-rulesets-for-a-repository)
[release-tags.json](.github/release-tags.json) and activate the ruleset.
It permits creating `v*` tags and restricts updates and deletions. Committing the
file alone does not enable protection. GitHub checks the tag and publishes the
release in separate requests, so the ruleset protects the interval between them.

### Publish a version

**Pushing a new version tag publishes a public GitHub Release.** Set
`[manifest].version` in [lovely.toml](Pilot/lovely.toml) to `MAJOR.MINOR.PATCH`.
Use decimal components without leading zeros. Keep `[manifest]` first for
Python 3.9 and 3.10 builds. Python 3.11+ uses the standard TOML parser.
Push the tested commit to `main`, then tag that commit with the matching version.
For example, with version `1.0.2` at `HEAD`, run

```sh
git tag -a v1.0.2 -m "Obelisk Pilot 1.0.2"
git push origin refs/tags/v1.0.2
```

Only **Release** has `contents: write` through the built-in `GITHUB_TOKEN`.
It compares both packages with `SHA256SUMS`, checks the tag, uploads all three
assets to a new draft, verifies the uploaded digests and checks the tag again
just before publishing. A failed upload or tag check can leave a draft for inspection.

### Project images

Both READMEs use the captures in [docs](docs). GitHub resolves relative paths.
The [Thunderstore listing](packaging/r2modman/README.md) uses [public HTTPS links](https://wiki.thunderstore.io/mods/markdown-guide#images)
to those files on `main`. Check that the GIF and both screenshots load without
signing in before uploading the ZIP. The installer does not need these images.

## Runtime map

- [Bootstrap](Pilot/bootstrap.lua) installs the Lovely hooks and reads the path
  supplied by the patch. Keep settings and save keys stable across upgrades.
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
Results are grouped by the exact model name, deck and stake. A new name starts
a separate record, even if the weights are identical. Keep training checkpoints,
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
Format runtime Lua with StyLua. Leave generated fixtures unchanged unless the
reference data changes.
