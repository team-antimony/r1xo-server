// codoMP_319: every zm actor runs this death script (the native species table names it "dog_death"), and it only
// played the DOG's death pose, which a zombie's animation tree does not have: the zombie froze where it died, and
// the corpse conversion removed it a moment later (live log 2026-11-19: no animation line after "animscript ->
// dog_death", the actor count dropping 4, 3, 2).  Zombies take T5's zombie_death clip + ragdoll path instead.
main()
{
	// A dying zombie stays in the world for its whole death clip; it must not block the player meanwhile
	// (reported 2026-11-19: "obstacle block too long after dying").
	self notSolid();
	if ( isDefined( self.animname ) && self.animname == "zombie" )
		self maps\mp\animscripts\zombie_death::main();
	else
		self maps\mp\animscripts\zm_dog::death();
}
