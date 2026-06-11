## Accumulated upgrade-card stacks for the hero. `effective(cfg)` folds the
## stacks onto the M1 base knobs to produce the hero's current stats; the Hero
## entity is (re)seeded from this after every card pick. Pure RefCounted — no
## scene tree, so it is headlessly testable.
class_name HeroStatBlock
extends RefCounted

var damage_mult: float = 1.0
var fire_rate_mult: float = 1.0
var max_hp_add: int = 0
var nova_damage_mult: float = 1.0
var nova_cooldown_mult: float = 1.0
var lifesteal_per_kill: int = 0
var projectile_count: int = 1
var pierce_count: int = 0


## Fold the stacks onto the M1 base knobs. Returns a Dictionary with the EXACT
## keys/types the Arena and Hero read.
func effective(cfg: BalanceConfig) -> Dictionary:
	return {
		"max_hp": cfg.m1_hero_max_hp + max_hp_add,
		"damage": int(round(cfg.m1_hero_damage * damage_mult)),
		"fire_interval": maxf(0.05, roundf(cfg.m1_hero_fire_interval / fire_rate_mult * 10000.0) / 10000.0),
		"nova_damage": int(round(cfg.m1_nova_damage * nova_damage_mult)),
		"nova_cooldown": maxf(0.5, cfg.m1_nova_cooldown * nova_cooldown_mult),
		"lifesteal_per_kill": lifesteal_per_kill,
		"projectile_count": projectile_count,
		"pierce_count": pierce_count,
	}
