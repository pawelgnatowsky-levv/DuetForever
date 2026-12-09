# Duet Forever

Addon for **World of Warcraft: Forever** (interface 16001) for playing in a duo and solo: partner, pings, shared goals, quest comparison, buff and seal reminders.

## Installation via WowUp (recommended)

1. Install [WowUp](https://wowup.io) and add your **World of Warcraft: Forever** client in it.
2. In WowUp: **Get Addons → Install from URL**, paste this repository's address and click **Import**.
3. Updates will appear in the **My Addons** tab, like for any other addon.

## Manual installation

Download `DuetForever-<version>-forever.zip` from [Releases](../../releases) and unpack it to
`World of Warcraft/_forever_/Interface/AddOns/` (this creates the `DuetForever` folder).

## Releasing a new version

1. Change `## Version:` in `DuetForever/DuetForever.toc` and add a section to `DuetForever/CHANGELOG.md` (`## <version> (date) – description`).
2. Commit and push to `main`.
3. GitHub Actions (`.github/workflows/release.yml`) sees the new version, builds `DuetForever-<version>-forever.zip` and `release.json` (flavor `forever`), and publishes a release tagged `v<version>`. WowUp shows the update automatically. A push without a version change releases nothing.

Locally, `scripts/build-release.sh` builds the zip (output in `dist/`).

## Tests

`scripts/run-tests.sh` runs all tests (run it from the repo root; it must end with `ALL OK`).

The `tests/` folder holds Lua 5.1 simulations, e.g. `lua5.1 tests/sim.lua DuetForever/DuetForever.lua`.

Recipe book data: LibCrafts-1.0 (MIT, Roman Kharitonov) and Ackis Recipe List facts, see docs/RECIPE-DATA.md.
