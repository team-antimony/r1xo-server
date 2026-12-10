// Build164 zarena dog — native species row "zombie_dog" (animtree
// zombie_dog.atr selector 4, animscripts maps/mp/animscripts/zm_dog_*).
// The addon references zombie_dog_dlc, but the island mount does not resolve
// it. The island's salty dog body resolves and binds to the stock dog tree.
body_model()
{
	if ( codol_isModelMounted( "zombie_dog_dlc" ) )
		return "zombie_dog_dlc";
	if ( codol_isModelMounted( "za_island_salty_dog" ) )
		return "za_island_salty_dog";
	if ( codol_isModelMounted( "zombie_dog_arena" ) )
		return "zombie_dog_arena";
	return undefined;
}

main()
{
	self.animTree = "zombie_dog.atr";
	self.team = "axis";
	self.type = "zombie_dog";
	self.health = 150;
	self.weapon = "";
	self.secondaryweapon = "";
	self.sidearm = "";
	self.grenadeWeapon = "";
	self.grenadeAmmo = 0;
	self.csvInclude = "";
	model = body_model();
	if ( isDefined( model ) )
		self setModel( model );
	self setEngagementMinDist( 0, 0 );
	self setEngagementMaxDist( 64, 128 );
}

spawner()
{
	self setspawnerteam( "axis" );
}

precache()
{
	model = body_model();
	if ( isDefined( model ) )
		precacheModel( model );
}
