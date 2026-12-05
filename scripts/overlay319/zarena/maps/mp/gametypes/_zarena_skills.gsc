ready_ultimate()
{
	if ( !isDefined( self.zarena_selected_skills ) )
		return undefined;
	ids = [];
	ids[ 0 ] = 7;
	ids[ 1 ] = 107;
	ids[ 2 ] = 207;
	ids[ 3 ] = 307;
	if ( !isDefined( self.zarena_ultimate_ready_at ) )
	{
		for ( i = 0; i < ids.size; i++ )
		{
			candidate = ids[ i ];
			if ( self has( candidate ) )
				return candidate;
		}
	}
	else
	{
		// Prefer snipers after the first activation so a remaining 107 stays reachable.
		for ( i = 0; i < ids.size; i++ )
		{
			candidate = ids[ i ];
			if ( self has( candidate ) &&
			     ( !isDefined( self.zarena_ultimate_ready_at[ candidate ] ) ||
			       self.zarena_ultimate_ready_at[ candidate ] <= getTime() ) )
				return candidate;
		}
	}
	return undefined;
}

mark_ultimate_used( id )
{
	if ( !isDefined( self.zarena_ultimate_ready_at ) )
		self.zarena_ultimate_ready_at = [];
	self.zarena_ultimate_ready_at[ id ] = getTime() + 60000;
}

show_help()
{
	self iPrintLn( "Talents: waves 2/4/6/8/10/12. Ultimate: action slot 1 after wave 13 unlock. " );
	self iPrintLn( "Hold Scores for teammate talents. Use the crystal for Gambler rolls." );
	self iPrintLn( "Your talents: " + self skill_ids() );
}

show_teammates()
{
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !isDefined( player ) || player == self || player.sessionteam != self.sessionteam )
			continue;
		self iPrintLn( player.name + "  " + player skill_ids() );
	}
}

skill_ids()
{
	if ( !isDefined( self.zarena_selected_skills ) || !self.zarena_selected_skills.size )
		return "-";
	ids = "";
	foreach ( skill in self.zarena_selected_skills )
		ids += " " + skill;
	return ids;
}

// Match-local talent ownership. Backpacks and inventory are independent.
active_player( player )
{
	return isDefined( player ) && isPlayer( player ) && isAlive( player ) &&
	       ( !isDefined( player.laststand ) || !player.laststand ) &&
	       !level.gameEnded && ( !isDefined( level.zarena_transitioning ) || !level.zarena_transitioning );
}

has( id )
{
	if ( !isDefined( self.zarena_selected_skills ) )
		return false;
	foreach ( owned in self.zarena_selected_skills )
	{
		if ( owned == id )
			return true;
	}
	return false;
}

ultimate( id )
{
	return id == 7 || id == 107 || id == 207 || id == 307;
}

can_pick( id, wave )
{
	if ( !active_player( self ) || self has( id ) )
		return false;
	isult = ultimate( id );
	if ( isult && wave != 13 )
		return false;
	if ( !isult && ( wave == 13 || ( wave != 2 && wave != 4 && wave != 6 && wave != 8 && wave != 10 && wave != 12 ) ) )
		return false;
	if ( id >= 401 || id < 1 )
		return false;
	// Weapon backpacks do not constrain the talent branch selected in the menu.
	branch = int( id / 100 );
	rank = id - branch * 100;
	return branch >= 0 && branch < 4 && rank >= 1 && rank <= 7;
}
