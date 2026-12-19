// TESTOL beach bootstrap. The supplied zarena package documents these
// provisional counts and health values in _zarena_waves and _zarena_pve.
//
// 2026-11-26: the schedule below is the user's authored spawn table (16 campaign
// waves plus the first endless step). Area per wave is owned by
// _zarena_pve::region_for_wave (1-4 beach, 5-8 jungle, 9-12 cavern, 13-16
// fortress), so only counts, health pacing and the elite list live here.
//   specials: Crab = 螃蟹怪, Heavy = 丧尸巨人, Dog = 火焰狗,
//             Bugger = 毒液蝙蝠, Keggernaut = 自爆海盗 (species "suicide")
configure()
{
    campaignwaves(17);
    validationroster();
    // Wave: grunts, spawn interval, per-wave health.
    beachwave(15, 6, 150);      // 1 beach, plain zombie only
    beachwave(20, 15, 175);     // 2 first crab
    beachwave(25, 15, 200);     // 3 first heavy
    beachwave(30, 15, 200);     // 4 beach finale
    beachwave(25, 15, 225);     // 5 jungle, crabs gone
    beachwave(30, 15, 225);     // 6 first fire dog
    beachwave(35, 15, 250);     // 7 mixed elites
    beachwave(40, 15, 250);     // 8 jungle finale
    beachwave(35, 15, 275);     // 9 cavern, all species return
    beachwave(40, 15, 300);     // 10 boss wave
    beachwave(40, 15, 300);     // 11 suicide pirates
    beachwave(45, 15, 325);     // 12 cavern finale
    beachwave(35, 15, 325);     // 13 fortress arrives
    beachwave(40, 15, 350);     // 14 mixed
    beachwave(45, 15, 350);     // 15 elites
    beachwave(50, 15, 375);     // 16 fortress finale
    beachwave(55, 15, 400);     // 17 endless kick-off

    // One entry per elite, authored in the table's per-wave order.
    beachspecial(2, "Crab");
    beachspecial(3, "Crab");
    beachspecial(3, "Crab");
    beachspecial(3, "Heavy");
    beachspecial(4, "Crab");
    beachspecial(4, "Crab");
    beachspecial(4, "Crab");
    beachspecial(4, "Heavy");
    beachspecial(4, "Heavy");
    beachspecial(5, "Heavy");
    beachspecial(6, "Dog");
    beachspecial(6, "Dog");
    beachspecial(7, "Dog");
    beachspecial(7, "Dog");
    beachspecial(7, "Dog");
    beachspecial(7, "Heavy");
    beachspecial(7, "Heavy");
    beachspecial(8, "Dog");
    beachspecial(8, "Dog");
    beachspecial(8, "Dog");
    beachspecial(8, "Dog");
    beachspecial(8, "Heavy");
    beachspecial(8, "Heavy");
    beachspecial(8, "Heavy");
    beachspecial(9, "Crab");
    beachspecial(9, "Bugger");
    beachspecial(10, "Crab");
    beachspecial(10, "Bugger");
    beachspecial(11, "Keggernaut");
    beachspecial(11, "Keggernaut");
    beachspecial(11, "Bugger");
    beachspecial(11, "Bugger");
    beachspecial(11, "Dog");
    beachspecial(11, "Dog");
    beachspecial(12, "Crab");
    beachspecial(12, "Bugger");
    beachspecial(12, "Keggernaut");
    beachspecial(12, "Dog");
    beachspecial(12, "Heavy");
    beachspecial(13, "Heavy");
    beachspecial(14, "Dog");
    beachspecial(14, "Dog");
    beachspecial(14, "Keggernaut");
    beachspecial(15, "Heavy");
    beachspecial(15, "Heavy");
    beachspecial(15, "Heavy");
    beachspecial(15, "Dog");
    beachspecial(15, "Dog");
    beachspecial(15, "Dog");
    beachspecial(15, "Dog");
    beachspecial(16, "Crab");
    beachspecial(16, "Bugger");
    beachspecial(16, "Keggernaut");
    beachspecial(16, "Dog");
    beachspecial(16, "Heavy");
    beachspecial(17, "Crab");
    beachspecial(17, "Bugger");
    beachspecial(17, "Keggernaut");
    beachspecial(17, "Dog");
    beachspecial(17, "Heavy");
}
