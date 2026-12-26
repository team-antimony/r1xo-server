// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\gametypes\_zhunt_chapter1::levelMain();
	maps\mp\gametypes\_zhunt_hog_intro::precache();
	level.zhunt_boss_scene = maps\mp\gametypes\_zhunt_hog_intro::play;
}
