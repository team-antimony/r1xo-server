#!/usr/bin/env python3
"""Static and structural regression tests for zhunt fallback parity and Tower Defence (td).

SPDX-License-Identifier: AGPL-3.0-or-later
"""

from __future__ import annotations

import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class ZhuntAndTdRegressionTest(unittest.TestCase):
    def test_c_td_addon_and_category_routing(self) -> None:
        xmodel_c = (ROOT / "src" / "codol" / "assets" / "codol_sv_xmodel.c").read_text(encoding="utf-8")
        self.assertIn('!Q_stricmp(zone, "td")', xmodel_c)

        sv_main_c = (ROOT / "src" / "sv_main.c").read_text(encoding="utf-8")
        self.assertIn('!Q_stricmp(sv_g_gametype->string, "td")', sv_main_c)

        actor_cpp = (ROOT / "src" / "codol" / "player" / "codol_actor_scripts.cpp").read_text(encoding="utf-8")
        self.assertIn('"td_zombie"', actor_cpp)
        self.assertIn("prefer_consolidated", actor_cpp)

    def test_zhunt_empty_addon_fallbacks(self) -> None:
        flow = (ROOT / "scripts" / "overlay319" / "zhunt" / "maps" / "mp" / "gametypes" / "_zhunt_flow.gsc").read_text(encoding="utf-8")
        self.assertIn("buildFallbackRoute()", flow)
        self.assertIn("syntheticProtege", flow)
        self.assertNotIn("missing_route_trigger", flow)

        player = (ROOT / "scripts" / "overlay319" / "zhunt" / "maps" / "mp" / "gametypes" / "_zhunt_player.gsc").read_text(encoding="utf-8")
        self.assertNotIn("addon has no zh_spawn_start", player)

        chap1 = (ROOT / "scripts" / "overlay319" / "zhunt" / "maps" / "mp" / "gametypes" / "_zhunt_chapter1.gsc").read_text(encoding="utf-8")
        self.assertIn("if ( !isDefined( level.zhunt_vehicle ) )\n\t\treturn true;", chap1)

    def test_td_scripts_spdx_and_lint_clean(self) -> None:
        td_root = ROOT / "scripts" / "overlay319" / "td"
        td_files = sorted(td_root.rglob("*.gsc")) + [ROOT / "scripts" / "overlay319" / "maps" / "mp" / "gametypes" / "td.gsc"]
        self.assertGreaterEqual(len(td_files), 15)
        for p in td_files:
            txt = p.read_text(encoding="utf-8")
            self.assertIn("SPDX-License-Identifier: AGPL-3.0-or-later", txt, f"missing SPDX in {p}")

        core = (td_root / "maps" / "mp" / "gametypes" / "_r1xo_td319.gsc").read_text(encoding="utf-8")
        for csv_name in ("mp/td_base_config.csv", "mp/tdbasearea.csv", "mp/tddaynightcycle.csv", "mp/tdturrets.csv"):
            self.assertIn(csv_name, core)
        self.assertIn("destroyPlayerHud()", core)

        lint = subprocess.run(
            [sys.executable, str(ROOT / "tools" / "lint_gsc.py"), "--forbid-numeric-font",
             str(td_root), str(ROOT / "scripts" / "overlay319" / "maps" / "mp" / "gametypes" / "td.gsc")],
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(lint.returncode, 0, f"lint_gsc failed:\n{lint.stdout}\n{lint.stderr}")

    def test_bouncingbetty_includes_common_utility(self) -> None:
        bb = (ROOT / "scripts" / "overlay319" / "maps" / "mp" / "equipment" / "_bouncingbetty.gsc").read_text(encoding="utf-8")
        self.assertIn(r"#include common_scripts\utility;", bb)


if __name__ == "__main__":
    unittest.main()
