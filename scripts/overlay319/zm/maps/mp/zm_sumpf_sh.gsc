// Authored level entry, using the same category-specific initialization as
// Prototype and Asylum. The client owns the map's ambient FX emitters.
main()
{
	maps\mp\gametypes\_zombiemode::levelMain( "zm_sumpf_sh" );
	// Light, cool distance haze. Keep nearby combat clear.
	// Sun fog (14 parameters): the map's own sun colour and direction from its worldspawn (suncolor, sundirection),
	// EF's trailing 1 / 0 / 90 kept as scale / begin angle / end angle.
	setExpFog( 128, 2200, 0.48, 0.52, 0.60, 0.35, 0, 1, 0.96, 0.70, anglesToForward( ( -30, -340, 0 ) ), 0, 90, 1 );
}
