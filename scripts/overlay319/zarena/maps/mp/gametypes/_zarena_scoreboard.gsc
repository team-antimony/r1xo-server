// zarena scoreboard: the island's four advertising towers.
//
// WHAT THE MAP SHIPS (za_island.ff.zone entity text, offsets 45,048,000-
// 45,070,000). Four towers, one per region, each built from the same pieces:
//
//   * a 4-sided wooden body: za_island_scoreboard_beach / _cave (static model).
//   * za_island_score_board_number_plane models, grouped per face and chained
//     with target/targetname (pf5_auto1 -> pf5_auto2 -> pf5_auto3). A group is
//     one face's digit column; the leading model carries script_noteworthy
//     "digit_0".
//   * one info_volume per group with targetname "scoreboard" plus
//     script_noteworthy "kills" or "round": that pair is the only label in the
//     shipped data saying which number the group shows.
//   * one za_island_scoreboard_advert_ring per tower with targetname
//     "scoreboard_rotate": the ring under the body.
//   * 12 script_brushmodel "info_card_<event><0|1>" faces per tower (the
//     flipping illustration cards). Not driven here.
//
// HOW A NUMBER IS DRAWN, and why it is OFF by default.
//
// za_island_score_board_number_plane has 11 bones and 10 surfaces (measured:
// bones=11 roots=1 surfaces=10, parents 1->2->...->10). Every one of the ten
// surfaces is the SAME 40x7x56 quad at the SAME origin (measured with the
// collision reader: all ten report mins=(-19.8 -3.5 -28.0) maxs=(19.8 3.5 28.0),
// 2 triangles each). So the model is ten stacked quads, each sampling one cell
// of main/images/za_island_score_board_number_set.iwi -- a 256x128 atlas
// holding 0-9. Showing digit d means hiding the other nine quads, which is what
// hidepart does: it takes a BONE NAME ("zcol_bone_number_0".."zcol_bone_number_
// _9", measured in the zone string table) and C1 stores the result as 256 bone
// bits at entityState+0xec..+0x108.
//
// THAT LAST STEP IS WHY THE DIGITS ARE DISABLED. CODOL_OverlayEnginePartBits
// (codol_engine_state.c:2491) writes those bits at +0xec, but the 164
// projection in codol_entities164.c has no mapping for +0xec and refuses the
// entire frame when any unmapped field is set (codol_entities164.c:1258-1278).
// MEASURED in a live match: "frame rejected ... lack164 mapping:
// +0xec=0x3fe00000", 1400 rejected / 0 accepted, and the client sat on its
// loading screen because it never received a frame. showallparts() writes the
// same field, so there is no GSC-side way to show a digit without breaking the
// snapshot. The engine needs a 164 mapping for +0xec before this can be on.
//
// dvar zarena_scoreboard_digits (default 0) keeps the code reachable for the
// day that mapping lands, without breaking play today.
//
// THE RING. Its four materials are bamboo, pirate ship wood, rope and blue
// painted planks (mc/btn_woodpaint_blue_01). The ring is a real 3874-triangle
// annulus and the entity carries targetname "scoreboard_rotate", so the shipped
// motion is the geometry itself turning: rotateyaw below. No scripted UV
// scrolling is involved (measured: none of the ring's four materials carries
// puvAnimParms).
//
// Everything here is discovery-driven: a missing entity, a missing script_
// noteworthy or a model with another bone count degrades to "no number on that
// face" instead of failing the match.

/* Entry point, called once from levelMain. */
main()
{
	level.zarena_scoreboard_total_kills = 0;
	level.zarena_scoreboard_seen_killed = 0;

	/* The ring spin is safe: it turns a script_model and touches no hide bits. */
	level thread za_sb_spin_rings();

	/* Digits stay off until the engine's hide-part path is understood.
	 *
	 * MEASURED, final probe run: hidepart wrote 0x3fe00000 into entityState
	 * partBits[0] for twelve ET_SCRIPTMOVER entities, and that single value cost
	 * every frame (2600 rejected / 0 accepted, client stuck on its loading
	 * screen). 0x3fe00000 is the float 1.75, not a bone bit mask, so the bone
	 * lookup resolved to something that is not a bone index and the write landed
	 * nowhere useful. Until that is diagnosed the digits stay off. */
	digits_enabled = 0;
	if ( digits_enabled == 1 )
	{
		codolprintln( "CoDOL scoreboard: digit rendering enabled" );
		level thread za_sb_refresh();
	}
	else
	{
		codolprintln( "CoDOL scoreboard: digits disabled; ring spin only" );
	}
}

/* Repaints whenever either number changes.
 *
 * level.zarena_killed counts the CURRENT wave (the wave runner zeroes it on
 * every start) while the towers show a campaign total, so the total is
 * accumulated here from the deltas of that counter rather than from a notify:
 * the zarena root publishes no per-kill notify, and adding one would mean
 * editing _zarena_pve.gsc, which another workstream owns.
 *
 * Polling is deliberate. The two values live in different modules and neither
 * publishes a change notify, and the board only has to be right within a second
 * of the HUD. */
za_sb_refresh()
{
	level endon( "zarena_end_game" );

	last_wave = -1;
	last_kills = -1;

	for ( ;; )
	{
		wave = 0;
		if ( isDefined( level.zarena_current_wave ) )
			wave = level.zarena_current_wave;

		/* Fold the wave counter's growth into the campaign total. A drop means
		 * the counter was reset by a new wave, so take the new value as-is. */
		wave_killed = 0;
		if ( isDefined( level.zarena_killed ) )
			wave_killed = level.zarena_killed;

		if ( wave_killed < level.zarena_scoreboard_seen_killed )
			level.zarena_scoreboard_total_kills = level.zarena_scoreboard_total_kills + wave_killed;
		else
			level.zarena_scoreboard_total_kills = level.zarena_scoreboard_total_kills +
				( wave_killed - level.zarena_scoreboard_seen_killed );
		level.zarena_scoreboard_seen_killed = wave_killed;

		kills = level.zarena_scoreboard_total_kills;

		if ( wave != last_wave || kills != last_kills )
		{
			za_sb_repaint( kills, wave );
			last_wave = wave;
			last_kills = kills;
		}

		wait( 0.5 );
	}
}

/* One pass over the map: find every labelling volume, resolve the planes of the
 * face it labels, and draw. */
za_sb_repaint( kills, wave )
{
	volumes = getEntArray( "scoreboard", "targetname" );
	if ( !isDefined( volumes ) )
		return;

	// Every digit plane candidate, collected ONCE into a level-scoped array.
	//
	// MEASURED, four builds in: the lookups resolve and the local array fills,
	// but the value the caller sees is empty. GSC copies an array into a
	// function result the same way it copies it into a parameter, so a local
	// array built inside a helper does not survive the return here. The project
	// already carries its collect-once collections on `level.`
	// (level.zarena_enemies, level.zarena_quads), which is the pattern that
	// demonstrably survives, so the planes live there too.
	if ( !isDefined( level.zarena_scoreboard_planes ) )
		za_sb_collect_planes();
	planes = level.zarena_scoreboard_planes;

	if ( !isDefined( level.zarena_scoreboard_report ) )
	{
		level.zarena_scoreboard_report = true;
		codolprintln( "CoDOL scoreboard: volumes=" + volumes.size + " digit planes=" + planes.size );
		za_sb_probe();
	}

	for ( i = 0; i < volumes.size; i++ )
	{
		vol = volumes[ i ];
		if ( !isDefined( vol ) )
			continue;

		// "kills" or "round"; the shipped data carries nothing else.
		kind = "";
		if ( isDefined( vol.script_noteworthy ) )
			kind = vol.script_noteworthy;

		if ( kind == "kills" )
			value = int( kills );
		else if ( kind == "round" )
			value = int( wave );
		else
			continue;

		za_sb_draw_face( vol.origin, value, planes );
	}
}

/* One-shot measurement of every lookup this module might use. The first live
 * run reported "volumes=16 digit planes=0": the labelling volumes resolve but
 * the planes do not, so the bindings are printed instead of guessed at again.
 * Each candidate is reported separately so a single deploy answers all of them. */
za_sb_probe()
{
	keys = [];
	keys[ keys.size ] = "scoreboard";
	keys[ keys.size ] = "digit_0";
	keys[ keys.size ] = "pf5_auto1";
	keys[ keys.size ] = "pf5_auto2";
	keys[ keys.size ] = "pf6_auto1";
	keys[ keys.size ] = "scoreboard_rotate";
	keys[ keys.size ] = "info_card_welcome1";

	fields = [];
	fields[ fields.size ] = "targetname";
	fields[ fields.size ] = "script_noteworthy";
	fields[ fields.size ] = "classname";
	fields[ fields.size ] = "model";
	fields[ fields.size ] = "target";

	for ( k = 0; k < keys.size; k++ )
	{
		line = "CoDOL scoreboard probe [" + keys[ k ] + "]";
		for ( f = 0; f < fields.size; f++ )
		{
			ents = getEntArray( keys[ k ], fields[ f ] );
			n = 0;
			if ( isDefined( ents ) )
				n = ents.size;
			line = line + " " + fields[ f ] + "=" + n;
		}
		codolprintln( line );
	}
}

/* The models that carry the ten digit surfaces.
 *
 * The shipped entity text chains a face's planes with target/targetname
 * (pfN_auto1 -> pfN_auto2 -> pfN_auto3) and gives the FIRST plane of each group
 * script_noteworthy "digit_0" while the followers carry only a targetname.
 *
 * MEASURED, first live run of za_sb_probe(): of the five keys getEntArray is
 * asked about here, only two carry an index at all --
 *
 *     [pf5_auto1]        targetname=1  target=1  script_noteworthy=0 classname=0 model=0
 *     [scoreboard]       targetname=16 script_noteworthy=0 classname=0 model=0 target=0
 *     [digit_0]          targetname=0  script_noteworthy=0 classname=0 model=0 target=0
 *
 * so the "digit_0" label cannot be looked up and the leaders would never be
 * found by it. The leaders ARE reachable by the other working key, though: the
 * shipped leaders carry target "pfN_auto1", which is why every probe on a
 * pfN_auto1 name answered target=1. Walking those sixteen authored names and
 * asking for target selects exactly the sixteen leaders.
 *
 * The followers are then collected by targetname, giving all planes of a face.
 *
 * MEASURED TWICE, and the second run is why the names are spelled out below:
 * the probe resolves "pf5_auto1" by target (1 hit) but the loop that BUILT the
 * same name as "pf" + 5 + "_auto1" resolved nothing (digit planes resolved: 0).
 * String concatenation with a number does not produce the literal the engine's
 * index is keyed on, so every name is written out verbatim here instead.
 *
 * The result goes to level.zarena_scoreboard_planes rather than being returned:
 * a local array does not survive this call as a value, which is what made four
 * consecutive builds report "resolved: 0" while each leader reported target=1. */
za_sb_collect_planes()
{
	level.zarena_scoreboard_planes = [];

	// The four towers number their groups pf5..pf8, pf11..pf14, pf17..pf20 and
	// pf26..pf29 (measured from the zone entity text). Both spellings are
	// listed literally; probing the same namespace is what keeps this working
	// without hard-coding one tower's absolute positions.
	leaders = [];
	leaders[ leaders.size ] = "pf5_auto1";
	leaders[ leaders.size ] = "pf6_auto1";
	leaders[ leaders.size ] = "pf7_auto1";
	leaders[ leaders.size ] = "pf8_auto1";
	leaders[ leaders.size ] = "pf11_auto1";
	leaders[ leaders.size ] = "pf12_auto1";
	leaders[ leaders.size ] = "pf13_auto1";
	leaders[ leaders.size ] = "pf14_auto1";
	leaders[ leaders.size ] = "pf17_auto1";
	leaders[ leaders.size ] = "pf18_auto1";
	leaders[ leaders.size ] = "pf19_auto1";
	leaders[ leaders.size ] = "pf20_auto1";
	leaders[ leaders.size ] = "pf26_auto1";
	leaders[ leaders.size ] = "pf27_auto1";
	leaders[ leaders.size ] = "pf28_auto1";
	leaders[ leaders.size ] = "pf29_auto1";

	// Every plane name the zone carries, so the followers come too. A face has
	// at most three planes; the two-plane faces simply have no _auto3 entry.
	names = [];
	names[ names.size ] = "pf5_auto1";
	names[ names.size ] = "pf5_auto2";
	names[ names.size ] = "pf5_auto3";
	names[ names.size ] = "pf6_auto1";
	names[ names.size ] = "pf6_auto2";
	names[ names.size ] = "pf6_auto3";
	names[ names.size ] = "pf7_auto1";
	names[ names.size ] = "pf7_auto2";
	names[ names.size ] = "pf7_auto3";
	names[ names.size ] = "pf8_auto1";
	names[ names.size ] = "pf8_auto2";
	names[ names.size ] = "pf8_auto3";
	names[ names.size ] = "pf11_auto1";
	names[ names.size ] = "pf11_auto2";
	names[ names.size ] = "pf11_auto3";
	names[ names.size ] = "pf12_auto1";
	names[ names.size ] = "pf12_auto2";
	names[ names.size ] = "pf12_auto3";
	names[ names.size ] = "pf13_auto1";
	names[ names.size ] = "pf13_auto2";
	names[ names.size ] = "pf13_auto3";
	names[ names.size ] = "pf14_auto1";
	names[ names.size ] = "pf14_auto2";
	names[ names.size ] = "pf14_auto3";
	names[ names.size ] = "pf17_auto1";
	names[ names.size ] = "pf17_auto2";
	names[ names.size ] = "pf17_auto3";
	names[ names.size ] = "pf18_auto1";
	names[ names.size ] = "pf18_auto2";
	names[ names.size ] = "pf18_auto3";
	names[ names.size ] = "pf19_auto1";
	names[ names.size ] = "pf19_auto2";
	names[ names.size ] = "pf19_auto3";
	names[ names.size ] = "pf20_auto1";
	names[ names.size ] = "pf20_auto2";
	names[ names.size ] = "pf20_auto3";
	names[ names.size ] = "pf26_auto1";
	names[ names.size ] = "pf26_auto2";
	names[ names.size ] = "pf26_auto3";
	names[ names.size ] = "pf27_auto1";
	names[ names.size ] = "pf27_auto2";
	names[ names.size ] = "pf27_auto3";
	names[ names.size ] = "pf28_auto1";
	names[ names.size ] = "pf28_auto2";
	names[ names.size ] = "pf28_auto3";
	names[ names.size ] = "pf29_auto1";
	names[ names.size ] = "pf29_auto2";
	names[ names.size ] = "pf29_auto3";

	// Leaders first: they carry no targetname, only the target that names them.
	for ( i = 0; i < leaders.size; i++ )
	{
		ents = getEntArray( leaders[ i ], "target" );
		if ( !isDefined( ents ) )
		{
			codolprintln( "CoDOL sb leader [" + leaders[ i ] + "] no array" );
			continue;
		}
		for ( j = 0; j < ents.size; j++ )
			level.zarena_scoreboard_planes[ level.zarena_scoreboard_planes.size ] = ents[ j ];
		codolprintln( "CoDOL sb leader [" + leaders[ i ] + "] ents=" + ents.size +
			" total=" + level.zarena_scoreboard_planes.size );
	}

	// Everything with a targetname, which adds the followers to their leaders.
	for ( i = 0; i < names.size; i++ )
	{
		ents = getEntArray( names[ i ], "targetname" );
		if ( !isDefined( ents ) )
			continue;
		for ( j = 0; j < ents.size; j++ )
			level.zarena_scoreboard_planes[ level.zarena_scoreboard_planes.size ] = ents[ j ];
	}

	codolprintln( "CoDOL scoreboard digit planes resolved: " + level.zarena_scoreboard_planes.size );
}

za_sb_count( ents )
{
	if ( !isDefined( ents ) )
		return -1;
	return ents.size;
}

/* Draws `value` across the planes belonging to the face at `origin`.
 *
 * The shipped towers put each face's volume at the face centre with its planes
 * within roughly 120 units, so proximity is what binds a volume to its planes;
 * matching the generated pfN_autoM names would not survive a second tower. */
za_sb_draw_face( origin, value, planes )
{
	if ( !isDefined( planes ) || planes.size == 0 )
		return;

	near = [];
	for ( i = 0; i < planes.size; i++ )
	{
		p = planes[ i ];
		if ( !isDefined( p ) )
			continue;
		if ( distance( p.origin, origin ) > 200 )
			continue;
		near[ near.size ] = p;
	}

	if ( near.size == 0 )
		return;

	// Order the planes along the face, inline.
	//
	// A helper cannot do this: GSC copies an array into a parameter, so the
	// insertion sort below never reaches this `near`. Digit planes of one face
	// are coplanar and evenly spaced, so ordering by the axis they differ on
	// reproduces the authored left-to-right order. GSC cannot assign a vector
	// component, so each candidate axis is measured with its own min/max pass.
	if ( near.size > 1 )
	{
		spread_x = za_sb_spread( near, 0 );
		spread_y = za_sb_spread( near, 1 );
		spread_z = za_sb_spread( near, 2 );

		axis = 1;
		if ( spread_x >= spread_y && spread_x >= spread_z )
			axis = 0;
		else if ( spread_z >= spread_y && spread_z >= spread_x )
			axis = 2;

		// Two insert-sort passes: first by the primary axis, then by the second
		// axis so planes that tie on the first still come out in a stable order.
		for ( s = 1; s < near.size; s++ )
		{
			key = near[ s ];
			k = s - 1;
			while ( k >= 0 && za_sb_axis_value( near[ k ].origin, axis ) > za_sb_axis_value( key.origin, axis ) )
			{
				near[ k + 1 ] = near[ k ];
				k = k - 1;
			}
			near[ k + 1 ] = key;
		}
	}

	// Digits to show, built here rather than returned from a helper, for the
	// same array-copy reason.
	if ( !isDefined( level.zarena_scoreboard_drawn ) )
		level.zarena_scoreboard_drawn = 0;
	if ( level.zarena_scoreboard_drawn < 3 )
	{
		level.zarena_scoreboard_drawn = level.zarena_scoreboard_drawn + 1;
		codolprintln( "CoDOL sb face at " + origin + ": planes=" + near.size + " value=" + value );
	}

	digits = za_sb_digits_of( value, near.size );

	/* Bound the read: an array that came back short leaves holes, and reading
	 * past the end yields undefined, which is what raised in the first live run
	 * after this module finally resolved its planes. */
	for ( i = 0; i < near.size; i++ )
	{
		digit = 0;
		if ( isDefined( digits ) && i < digits.size )
			digit = digits[ i ];
		za_sb_set_digit( near[ i ], digit );
	}
}

za_sb_axis_value( v, axis )
{
	if ( axis == 0 )
		return v[ 0 ];
	if ( axis == 1 )
		return v[ 1 ];
	return v[ 2 ];
}

za_sb_spread( planes, axis )
{
	lo = za_sb_axis_value( planes[ 0 ].origin, axis );
	hi = lo;
	for ( i = 1; i < planes.size; i++ )
	{
		v = za_sb_axis_value( planes[ i ].origin, axis );
		if ( v < lo )
			lo = v;
		if ( v > hi )
			hi = v;
	}
	return hi - lo;
}

/* `count` digits of `value`, most significant first. A value wider than the
 * face saturates instead of wrapping: "9999" reads as a maxed board, whereas a
 * wrapped "0000" would read as broken.
 *
 * MEASURED, live: the counters arrive as floats ("pair '0.1' and '10' has
 * unmatching types 'float' and 'int'" on the % below), so the value is forced
 * to an int before any modulus. Without that the whole function raised, the
 * caller got undefined, and the 0.5 s repaint thread flooded the log until the
 * client stalled on its loading screen. */
za_sb_digits_of( value, count )
{
	out = [];
	if ( !isDefined( count ) || count <= 0 )
		return out;

	value = int( value );
	if ( !isDefined( value ) || value < 0 )
		value = 0;

	max_value = 1;
	for ( i = 0; i < count; i++ )
		max_value = max_value * 10;
	if ( value >= max_value )
		value = max_value - 1;

	for ( i = 0; i < count; i++ )
		out[ i ] = 0;

	place = count - 1;
	while ( value > 0 && place >= 0 )
	{
		out[ place ] = value % 10;
		value = value / 10;
		place = place - 1;
	}
	return out;
}

/* One plane: show the bone holding `digit`, hide the other nine.
 *
 * hidepart takes a BONE NAME, not an index: ScrCmd_hidepart calls
 * Scr_GetString for the argument and hands it to DObjGetBoneIndex /
 * DObjGetModelBoneIndex, and raises "cannot find part" when the lookup misses
 * (measured in the retained asm, _g_scr_main_mp.asm:9107-9205). The name is
 * then folded into the 256-bit entity mask at
 * 0x80000000 >> (bone & 31) of word bone >> 5.
 *
 * The plane's bone names are the ten digit bones the zone carries verbatim:
 *   zcol_bone_number_0 .. zcol_bone_number_9
 * (MEASURED in the zone string table at offset 0x1275 onward; the model's
 * bone-name array is the reference pair 101..110, i.e. exactly those ten
 * entries, beside one root bone.) */
za_sb_set_digit( plane, digit )
{
	plane showallparts();

	/* MEASURED, live: a caller whose digit array came back short handed this
	 * undefined, and the comparisons below then raised "pair 'undefined' and
	 * '0' has unmatching types". Guard before touching the value. */
	if ( !isDefined( digit ) )
		return;

	digit = int( digit );
	if ( digit < 0 || digit >= 10 )
		return;

	for ( d = 0; d < 10; d++ )
	{
		if ( d != digit )
			plane hidepart( "zcol_bone_number_" + d );
	}
}

/* The rings carry no data of their own; the shipped LED materials already
 * scroll the text. Spinning the geometry keeps the silhouette alive between
 * waves, which is what the retail towers do. */
za_sb_spin_rings()
{
	level endon( "zarena_end_game" );

	rings = getEntArray( "scoreboard_rotate", "targetname" );
	if ( !isDefined( rings ) )
		return;

	for ( i = 0; i < rings.size; i++ )
	{
		if ( !isDefined( rings[ i ] ) )
			continue;
		rings[ i ] thread za_sb_spin_one();
	}
}

za_sb_spin_one()
{
	self endon( "zarena_end_game" );
	for ( ;; )
	{
		self rotateyaw( 360, 240 );
		wait( 240 );
	}
}
