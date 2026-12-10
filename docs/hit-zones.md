# Critical and general hit areas

Round targets are made of two spheres with the same center, one inside the other. The large, darker sphere is the **general** hit area. The smaller, brighter sphere inside it is the **critical** hit area. The general sphere is set to render behind the critical one, so the critical sphere shows through it like a bullseye. A shot is reported as critical if the crosshair was on the small sphere, or general if it was on the larger sphere around it. Both kinds of hit still count as one ordinary hit, destroy the target, and score the same, so existing scores and high scores are unchanged.

The shot ray always reaches the outer general sphere first. The general hitbox names the critical hitbox as its `inner_hitbox`. When the player shoots it, `_shoot` looks past it along the same line, and if the shot also passes through the critical sphere, that one gets the hit instead. Each shot is still exactly one hit.

## Where it applies

- **Play**: Random, Moving and Horizontal targets, which are sphere-sized, use the two-sphere target. The Tracking pillar is a tall capsule and stays a single capsule with no areas.
- **Controller Aim Test**: every stage. The end screen shows **CRITICAL HITS** and **GENERAL HITS** under Score and Accuracy, as counts with their share of all hits.
- **Compare Turn Speeds** (`sensitivity_calibration.gd`): the HUD shows both counts during a round. The results table has separate **Critical** and **General** columns per speed, with a total line underneath. Each round's result stores `critical_hits` and `general_hits`. Both are saved with the round results in `controls/sensitivity_profile` when a recommendation is applied, and both appear in each `comparison.rounds[]` entry of the exported `sensitivity.json`. The recommendation rule itself still uses time and misses only.
- The humanoid shape (not used by any scenario yet) reports its head as critical and its body as general.

Targets without areas (the capsule) don't report any area, and the end screen hides the two rows for those rounds.

## Tuning

Open `modules/gameplay_manager/target/shape/sphere/target_shape_sphere.tscn` and select the root node. In the Inspector:

- `critical_ratio` (default 0.4) sets the critical sphere's radius as a fraction of the target's radius. At 0.4 the critical area covers 16% of the target's outline.
- `general_darken` (default 0.45) sets how much darker the general sphere is than the target colour chosen in the settings.

Both spheres are drawn unshaded: each is one flat colour with no lighting across it, so the edge of the critical area stays crisp from any angle.

Draw order: both spheres use the transparent render pass at full opacity, so their order can be set. The general sphere doesn't write depth, and the `CriticalMesh` node's **Sorting → Offset** (0.1) draws the critical sphere after it. Walls and other solid objects still hide both spheres, and a nearer target still covers a farther one.

The overall target size still comes from each spawner's `size` (or each aim-test stage's `target_radius`), as before.

## How it's wired

`TargetHitbox.zone` names the area of each hitbox, and `TargetHitbox.inner_hitbox` links the general hitbox to the critical one inside it (used by `PlayerManager._get_hitbox_shot`). The zone travels with each hit as `zone_hitted(zone)`, passing through `TargetShape`, `TargetShapeManager`, `Target`, the spawner (`target_zone_hitted`) and `Scenario.target_zone_hitted`. Each step emits it just before the usual `hitted` signal. `GameplayManager` and `sensitivity_calibration.gd` count it from the scenario. `TargetShapeManager.is_sphere(size)` decides which default shape a spawner gets: a target whose height is no more than twice its radius is round.

## Verification

```powershell
.\tests\run-hit-zone-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
```

The suite aims the real player camera at chosen spots on each target and fires through the player's own input handler. The spots are the critical centre, inside the critical edge, the general ring, near the general edge, and just outside the target, spread around each target. It covers Random, Horizontal and Moving targets, with the player in three different positions. It checks that both spheres share one center. It also runs all three Controller Aim Test stages, and a full Compare Turn Speeds run fired with right-trigger pulls. It checks the reported area for every shot, that hits still destroy targets, the end-screen scores, the stored round results, the results table and the exported rounds, and that the Tracking pillar has no areas. A physical playtest is still needed to judge how big the critical area should be for each stage.
