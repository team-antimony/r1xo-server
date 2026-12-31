#!/usr/bin/env python3
"""Fail-Before / Pass-After regression guards for Classic ZM & Zarena Island
retail 3.19 spawnpoint, riser/chaser, region, and difficulty CSV parity.

SPDX-License-Identifier: AGPL-3.0-or-later
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import lint_gsc  # noqa: E402


def read_text(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8", errors="replace")


class ZmAndZarenaSpawnParityTests(unittest.TestCase):
    def test_zm_util_reads_difficulty_column_from_csv(self):
        util = read_text("scripts/overlay319/zm/maps/mp/gametypes/_zm_util.gsc")
        self.assertIn("zm_difficulty_column", util, "_zm_util.gsc must map level.zm_difficulty to CSV columns 1..4")
        self.assertIn("tableLookup( table, 0, key, col )", util)
        self.assertIn("tableLookup( zm_health_table(), 0, key, col )", util)

    def test_zm_zones_binds_risers_and_event_spawners(self):
        zones = read_text("scripts/overlay319/zm/maps/mp/gametypes/_zm_zones.gsc")
        self.assertIn("bind_zone_rise_spawners", zones, "_zm_zones.gsc must bind *_spawners_rise per zone")
        self.assertIn('"_rise"', zones)
        self.assertIn("zombie_spawner_door", zones, "must bind zm_prototype_sh zombie_spawner_door")
        self.assertIn("southwest_initial_zombies", zones, "must bind zm_sumpf_sh southwest_initial_zombies")
        self.assertIn("get_active_rise_spawner_points", zones)

    def test_zm_spawner_handles_riser_and_chaser_tags(self):
        spawner = read_text("scripts/overlay319/zm/maps/mp/gametypes/_zm_spawner.gsc")
        self.assertIn("zm_is_riser_spawn", spawner, "_zm_spawner.gsc must detect riser spawnpoints")
        self.assertIn("zm_is_chaser_spawn", spawner, "_zm_spawner.gsc must detect zombie_chaser spawnpoints")
        self.assertIn('"zombie_chaser"', spawner)
        self.assertIn('"riser_door"', spawner)
        self.assertIn("get_active_rise_spawner_points", spawner)

    def test_zarena_waves_uses_retail_island_wave_csvs(self):
        waves = read_text("scripts/overlay319/zarena/maps/mp/gametypes/_zarena_waves.gsc")
        for csv_name in (
            "mp/zarena_island_waves_recruit.csv",
            "mp/zarena_island_waves_veteran.csv",
            "mp/zarena_island_waves_hero.csv",
            "mp/zarena_island_waves_unlimited.csv",
        ):
            self.assertIn(csv_name, waves, f"_zarena_waves.gsc must reference {csv_name}")
        self.assertIn("island_csv_special_pool", waves)
        self.assertIn("island_csv_lane_mask", waves)

    def test_zarena_spawner_uses_retail_island_volumes_and_event_spawns(self):
        spawner = read_text("scripts/overlay319/zarena/maps/mp/gametypes/_zarena_spawner.gsc")
        self.assertIn("info_volume_zaspawnroom", spawner, "_zarena_spawner.gsc must query retail info_volume_zaspawnroom")
        self.assertIn('"norandom"', spawner, "must honor script_string=norandom on lane_7")
        self.assertIn("wraith_spawn_points", spawner, "must wire retail wraith_spawn_points")
        self.assertIn("monkey_spawns", spawner, "must wire retail monkey_spawns")

    def test_modified_gsc_files_pass_lint(self):
        targets = [
            "scripts/overlay319/zm/maps/mp/gametypes/_zm_util.gsc",
            "scripts/overlay319/zm/maps/mp/gametypes/_zm_zones.gsc",
            "scripts/overlay319/zm/maps/mp/gametypes/_zm_spawner.gsc",
            "scripts/overlay319/zm/maps/mp/gametypes/_zombiemode.gsc",
            "scripts/overlay319/zarena/maps/mp/gametypes/_zarena_waves.gsc",
            "scripts/overlay319/zarena/maps/mp/gametypes/_zarena_spawner.gsc",
        ]
        for rel in targets:
            errs = lint_gsc.lint_file(ROOT / rel)
            self.assertEqual([], errs, f"lint_gsc errors in {rel}: {errs}")


if __name__ == "__main__":
    unittest.main()
