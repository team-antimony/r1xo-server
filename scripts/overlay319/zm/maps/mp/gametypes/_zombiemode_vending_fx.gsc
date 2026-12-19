// Original powered models, shared blue electricity and each machine's sign.
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
    level.zm_vending_visuals = [];
    level._effect[ "zm_vending_blue" ] = loadFx( "misc/fx_zombie_cola_on_blue_glow" );
    register_visual( "specialty_armorvest", "zombie_vending_jugg", "misc/fx_zombie_cola_jugg_on_glow" );
    register_visual( "specialty_quickrevive", "zombie_vending_revive", "misc/fx_zombie_cola_revive_on_glow" );
    register_visual( "specialty_fastreload", "zombie_vending_speedcola", "misc/fx_zombie_cola_on_glow" );
    register_visual( "specialty_rof", "zombie_vending_doubletap", "misc/fx_zombie_cola_doubletap_on_glow" );
    level thread cleanup_on_end();
}

register_visual( perk, model, effect )
{
    visual = spawnStruct();
    visual.off_model = model;
    visual.on_model = model + "_on";
    visual.sign_fx = loadFx( effect );
    precacheModel( visual.on_model );
    level.zm_vending_visuals[ perk ] = visual;
}

prepare()
{
    self.zm_vending_fx_active = false;
    self.zm_vending_fx_model = undefined;
    if ( !isDefined( self.target ) || !isDefined( level.zm_vending_visuals[ self.script_noteworthy ] ) )
        return;
    visual = level.zm_vending_visuals[ self.script_noteworthy ];
    // Revive's target name also belongs to its clip brush on Asylum. Resolve
    // the authored machine model, rather than the first entity with that name.
    models = getEntArray( self.target, "targetname" );
    foreach ( model in models )
    {
        if ( model.classname == "script_model" &&
             ( model.model == visual.off_model || model.model == visual.on_model ) )
        {
            self.zm_vending_fx_model = model;
            return;
        }
    }
}

power_on()
{
    if ( is_true( self.zm_vending_fx_active ) || !is_true( self.zm_perk_powered ) ||
         !isDefined( self.zm_vending_fx_model ) )
        return;
    model = self.zm_vending_fx_model;
    visual = level.zm_vending_visuals[ self.script_noteworthy ];
    model setModel( visual.on_model );
    forward = anglesToForward( model.angles );
    up = anglesToUp( model.angles );
    // These one-bone models have no FX tags. Both original graphs loop
    // indefinitely; one pair follows the authored model's origin and axes.
    self.zm_vending_blue_fx = spawnFx( level._effect[ "zm_vending_blue" ], model.origin, forward, up );
    self.zm_vending_sign_fx = spawnFx( visual.sign_fx, model.origin, forward, up );
    triggerFx( self.zm_vending_blue_fx );
    triggerFx( self.zm_vending_sign_fx );
    self.zm_vending_fx_active = true;
}

stop_effects()
{
    if ( isDefined( self.zm_vending_blue_fx ) )
        self.zm_vending_blue_fx delete();
    if ( isDefined( self.zm_vending_sign_fx ) )
        self.zm_vending_sign_fx delete();
    self.zm_vending_blue_fx = undefined;
    self.zm_vending_sign_fx = undefined;
    self.zm_vending_fx_active = false;
}

cleanup_on_end()
{
    level waittill( "end_game" );
    cleanup();
}

cleanup()
{
    machines = getEntArray( "zombie_vending", "targetname" );
    foreach ( machine in machines )
        machine stop_effects();
}
