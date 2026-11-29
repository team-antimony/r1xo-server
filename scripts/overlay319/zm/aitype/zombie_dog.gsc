// Build164 actor_zombie_dog / zombie_wolf / zombie_dog.atr.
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
	self setModel( "zombie_wolf" );
	self setEngagementMinDist( 0, 0 );
	self setEngagementMaxDist( 64, 128 );
}

spawner()
{
	self setspawnerteam( "axis" );
}

precache()
{
	precacheModel( "zombie_wolf" );
}
