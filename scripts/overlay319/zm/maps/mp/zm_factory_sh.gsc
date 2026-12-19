// Authored level entry. Both the map vision and ambient FX ship in its zone;
// ambient emitters remain client-owned rather than being spawned twice.
main()
{
	maps\mp\gametypes\_zombiemode::levelMain( "zm_factory_sh" );
	// Light, cool distance haze for the courtyard. Keep nearby combat clear.
	// Sun fog (14 parameters): the map's own sun colour and direction from its worldspawn (suncolor, sundirection),
	// EF's trailing 1 / 0 / 90 kept as scale / begin angle / end angle.
	setExpFog( 128, 2200, 0.48, 0.52, 0.60, 0.35, 0, 0.867, 0.929, 1, anglesToForward( ( -146.5, 311.8, 0 ) ), 0, 90, 1 );
	maps\mp\gametypes\_zombiemode_factory_bridge::init();
}
