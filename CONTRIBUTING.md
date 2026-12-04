# Contributing

Changes stay inside the project's scope (see [License.md](License.md) and [README.md](README.md)): a dedicated
server for the retail `3.19.26.22` client, built from this source, with no game files and no tooling that decrypts,
unpacks or circumvents game protection. Game-derived data is imported locally with `tools/import-data.ps1` and
kept untracked.

This tree is `AGPL-3.0-or-later`; new source files carry `SPDX-License-Identifier: AGPL-3.0-or-later`.

## Commits, changelogs and documentation

Follow the shared workspace guide at [`../../CONTRIBUTING.md`](../../CONTRIBUTING.md): commit subject/body format,
`CHANGELOG.md` entries (including the `## Unreleased` section), and which document each kind of text belongs in
(player, server host, modder, developer). Engineering rules — 32-bit ABI, NASM parity, debug builds, live-server
safety — are in [../../AGENTS.md](../../AGENTS.md).

Reminder: this history contains locally derived GSC (`34c848e`). Do not push or publish it.
