# Contributing

Changes stay inside the project's scope (see [LICENSE](LICENSE), [NOTICE.md](NOTICE.md), and [README.md](README.md)): a dedicated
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

The history includes adapted baseline GSC (`34c848e`; see
[NOTICE.md](NOTICE.md#game-script-and-baseline-archive-provenance)). Newly authored or clean-room rewritten modules under
`scripts/overlay319`, `scripts/r1xo`, and `src/` must carry `SPDX-License-Identifier: AGPL-3.0-or-later` (add the header
to existing unheadered clean-room overlays when next touched; see `NOTICE.md`).

Clean-room rule for Ember Forge references: `native-scripts` and `codol_dedrun.exe` are behavioral references only,
never source to copy—do not paste, translate, or lightly reword their script bodies, comments, or structure. Any port
must preserve the restored legacy base scripts' public contracts and pass the GSC runtime/verification gate in
[../../docs/ENGINEERING.md](../../docs/ENGINEERING.md) and [../../docs/SERVER-VERIFICATION.md](../../docs/SERVER-VERIFICATION.md)
(lint, isolated debug server with 0 compile/runtime errors, human-visible checks or explicitly pending). Provenance and
the unresolved license conflict are documented in [NOTICE.md](NOTICE.md#game-script-and-baseline-archive-provenance) and
[../../AGENTS.md](../../AGENTS.md) §1.
