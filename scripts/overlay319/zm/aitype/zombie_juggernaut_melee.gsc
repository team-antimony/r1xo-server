main()
{
	self maps\mp\gametypes\_zombiemode_special::heavy_type( false );
}

spawner()
{
	self setspawnerteam( "axis" );
}

precache()
{
	precacheModel( "c_zom_juggernaut_body_red" );
	precacheModel( "c_zom_juggernaut_head_red" );
}
