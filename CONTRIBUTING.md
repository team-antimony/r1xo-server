# Contributing

Changes stay inside the project's scope (see [License.md](License.md) and [README.md](README.md)): a dedicated
server for the retail `3.19.26.22` client, built from this source, with no game files and no tooling that decrypts,
unpacks or circumvents game protection. Game-derived data is staged locally and shipped in the release package; it is
kept untracked.

This tree is `AGPL-3.0-or-later`; new source files carry `SPDX-License-Identifier: AGPL-3.0-or-later`.

## Commits, changelogs and documentation

Follow the shared workspace guide at [`../../CONTRIBUTING.md`](../../CONTRIBUTING.md): commit subject/body format,
`CHANGELOG.md` entries (including the `## Unreleased` section), and which document each kind of text belongs in
(player, server host, modder, developer). Branch, staging, release-candidate tag and revert rules are in
[`../../AGENTS.md`](../../AGENTS.md) §6. Engineering rules — 32-bit ABI, NASM parity, debug builds, live-server
safety — are in [../../AGENTS.md](../../AGENTS.md).

The history includes game-derived GSC (`34c848e`; see [Copyright.md](Copyright.md#game-derived-scripts)). A change
to `scripts/overlay319` edits that baseline, not this project's own code; `scripts/r1` and `src/` are AGPL-3.0.
