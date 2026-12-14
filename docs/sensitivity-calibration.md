# Controller sensitivity

Open **Auto Calibrate → Controller Sensitivity → Calibrate** for the live range. Aim with the right stick and fire with RT/R2. Targets are optional. Use the D-pad up/down to select a setting and left/right to change it, or use the mouse. **Save** applies the settings to Play and shows the two saved speeds and curve. With unsaved edits, **Back** opens a prompt with **Keep tuning** selected. If nothing changed, **Back** leaves immediately. The same controls are in **Settings → Controls**, where edits save immediately.

After changing a setting, keep aiming and hold **X (Xbox) or Square (PlayStation)** to feel your saved speeds and curve on the same target. Release to return to your edits. The bar at the bottom tells you which settings you are feeling.

Horizontal and vertical speed set degrees per second at full tilt along each axis. The existing deadzone calibration first converts physical travel to usable stick travel. The curve shapes each axis on its own, the way PadForge and DS4Windows apply a stick curve, so the response you tune here is the one an exported profile gives. Linear passes each axis through. Precision squares each axis's travel, so off-axis aim bends slightly toward the stronger axis. At 180°/s and half usable travel, horizontal speed is 90°/s on Linear and 45°/s on Precision. At full horizontal travel both turn at 180°/s. The graph displays the same response function that rotates the camera. A save from an older version starts with its previous speed on both axes and the Linear curve.

Epic documents independent horizontal and vertical look speeds and an input curve that can soften small movements. LibreAim uses its own quadratic Precision curve and degree-per-second units. [Epic Games controller sensitivity settings](https://www.fortnite.com/news/aim-high-test-your-skills-in-the-combine)

Sony's controller profile editor lets a player move the stick and inspect a response graph. LibreAim shows the current point on the curve while the player turns the actual camera. [PlayStation stick settings](https://www.playstation.com/en-us/support/hardware/set-up-edge-controller/)

## Quick comparison

The number in °/s tells you how far the camera turns in one second with the right stick held fully to one side. At 180°/s, you face behind you in one second. At 360°/s, the same turn takes half a second. The setup screen and horizontal slider show the turnaround time for your setting.

Choose **Auto Calibrate → Compare Turn Speeds** for the optional benchmark. Each candidate scales your horizontal and vertical rates together, within their allowed ranges, while retaining your curve. Start once. Aim with the right stick and fire with RT/R2. Each speed presents one wide, one intermediate and one near-center target. The next speed starts as soon as you hit all three or ten seconds of active aiming have elapsed. The HUD shows the current speed, targets hit and time remaining. Three speeds take at most nine targets and 30 seconds of aiming. Esc or Back pauses. Disconnecting cancels the comparison.

As each round starts, a cue below the crosshair shows the turn speed in °/s and whether it is faster, slower, or the same as your saved speed. You can aim and fire as soon as the target appears.

The game tests your saved speed and speeds 20% below and above it, in shuffled order. A saved speed below 90°/s is compared with 144°/s and 216°/s. Speeds are clamped to 1–720°/s and duplicates are skipped. Identical stage parameters and a shared seed keep trials comparable. Target positions also depend on the camera direction and spawner visibility rules.

For each finished round, divide seconds elapsed by hit accuracy. Three hits in four shots at six seconds scores eight adjusted seconds. Three clean hits at the same pace scores six. A candidate must beat the baseline by at least 5% with at most one extra miss. Only completed rounds can qualify. An unfinished baseline or inconclusive scores keep the saved speed. This single comparison is a quick estimate of which tested speed suited the player.

**Apply recommendation** saves the winning speed and its trial results. Version 4 profiles identify the method as `quick_comparison` and record `validated = false` because there is no second comparison. Older saved speeds still load. **Settings → Controls** lets you adjust the speed directly, including from the pause menu. Trials use the selected controller's saved stick deadzone when available.

The results screen compares your finish time and misses with your saved-speed round. For example, if you hit all three targets in 5.50 seconds with one miss at your saved speed, a clean 6.00-second round wins. The miss raises the saved round's score to 7.33 seconds. You decide whether to apply the change.

Every target has a small **critical** sphere inside a larger **general** sphere (see [hit areas](hit-zones.md)). Both count as ordinary hits. The HUD shows how many hits landed on each during a round, and the results table has separate **Critical** and **General** columns, with a total line underneath. The counts are saved with each round and exported, but they do not change which speed is recommended.

## Saving and exporting the two tests

In **Controller Sensitivity**, **Save** applies both axes and the curve to Play. **Export preview** writes the displayed edits while you are tuning. **Export saved** is available when the sliders match the saved settings and on the save receipt. The controller shortcut is Y / Triangle.

In **Compare Turn Speeds**, choose **Export results** on the results screen to keep the whole run, including timeouts and per-frame input samples. This works when the result is to keep your baseline. Choose **Apply recommendation** to use the selected settings in Play. After applying, **Export saved comparison** on the setup screen can recreate the round summaries from the saved profile, including after restart. The immediate export after Apply also includes frame samples. Once you leave the scene or start another comparison, the saved profile retains the round summaries. A subsequent manual settings change clears the old recommendation from the game settings.

Each export opens a new dated directory under `user://exports/`. It contains **sensitivity.json** (full LibreAim record, schema version 2) and **LibreAim-Right-Stick.xml** (right-stick mapping for PadForge's DS4Windows importer). Each export gets its own directory so a retry or later session preserves earlier results.

| JSON field | Unit or range | How to read it |
| --- | --- | --- |
| `settings.yaw_deg_per_s`, `settings.pitch_deg_per_s` | 1–720 degrees/second per axis | Camera turn rate at full travel along that axis. Both default to 180. The sliders use 0.1-degree/second steps. A D-pad adjustment moves 15 degrees/second. |
| `axis_exponent` | 1 or 2 | Each axis of the usable stick input after the deadzone is raised to this power, keeping its sign, as PadForge applies a curve. Linear uses 1 and Precision uses 2. (Schema version 1 called this `radial_exponent` and applied it to the stick's overall travel.) |
| `half_turn_seconds` | Seconds | 180 divided by horizontal speed. Useful for matching the rate in another game. |
| `comparison.baseline`, `comparison.selected` | Same units as settings | Original and selected settings. When no alternative qualifies, both contain the baseline. `settings_source` distinguishes saved, preview, comparison recommendation and comparison baseline. |
| `rounds[].yaw_deg_per_s`, `pitch_deg_per_s` | Degrees/second | Each candidate's actual rates. Vertical scales with horizontal from the baseline and clamps independently. |
| `elapsed_seconds`, `target_seconds[]` | Seconds | Active round duration and intervals from the start or previous hit to the next hit. Pauses do not consume the 10-second round limit. |
| `shots`, `hits`, `misses` | Counts | Each completed round has three hits. Misses equal shots minus hits. |
| `critical_hits`, `general_hits` | Counts | How many of the round's hits landed on the targets' critical and general areas. They add up to `hits`. Null in exports of profiles saved before hit areas existed. |
| `accuracy`, `adjusted_seconds` | Fraction 0–1, seconds | Accuracy is hits divided by shots, or zero before firing. A completed round scores elapsed time divided by accuracy. An incomplete round has a null score. |
| `seed`, `validated` | Integer 1–100,000,000 and Boolean | The target spawner shares one seed across rounds. A quick comparison has no independent validation run. |
| `frame_samples_by_speed[].samples[]` | Seconds, normalized axes, radians, degrees/second | The frame trace contains time since that round began (wall time, including pauses), raw and processed X/Y, yaw and pitch before/after the update in radians, both speed settings and the curve name. |

Round fields are under `comparison.rounds[]`. Input traces and the seed live under `comparison`. An unscored tuning export has no comparison section.

**Using PadForge.** In **Profiles → Get Profiles → Import a File**, open the XML, review the preview, import the profile and assign your controller. The export uses the DS4Windows v5 vocabulary and an Xbox 360 virtual output. The right-stick curve is `linear` or `quadratic`. The JSON and a comment in the XML give the full-stick camera rates. Set those rates in the destination game's look controls. If the game uses an arbitrary horizontal slider, time a 180° turn at full horizontal tilt and adjust toward `half_turn_seconds`. Apply the curve in one place to avoid doubling it. Other games may aim with the right virtual stick, and a game's own response, acceleration and diagonal handling can affect the result. The deadzone test retains its separate CSV export. [PadForge import guide](https://padforge.org/docs/guides/profile-import/) · [PadForge field mapping](https://github.com/hifihedgehog/PadForge/issues/561)

## Verification

For a [native PadForge export](../readme.md#export-to-padforge), choose **Export saved to PadForge** under **Auto Calibrate → Controller Sensitivity**. Check that the new folder contains **LibreAim-Right-Stick.pfprofile** alongside the JSON and XML. Import the `.pfprofile` into PadForge, assign a controller and check both aim axes at half travel. Linear should output about 50% and Precision about 25%. Check that the left stick and triggers still respond normally.

On Windows, from the repository directory:

```powershell
.\tests\run-sensitivity-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
.\tests\run-controller-aim-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
.\tests\run-hit-zone-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
```

The runners import the project and use disposable save directories under `.godot`, never the player's normal save data. The sensitivity suite covers candidate selection, incomplete/invalid measurements, full stage progression, temporary overrides, automatic transitions, saving/reloading, manual entry, pause, cancellation, disconnect, timeout, controller-only input, menu routing, and existing gameplay sensitivity updates. The aiming suite additionally checks shared speed defaults, crosshair alignment at different window sizes and real physics ray hits and misses against visible targets. These checks do not replace a physical-controller usability test.

Manual acceptance check:

1. In Controller Sensitivity, edit both rates and the curve, test the camera, and verify Save and Discard. In Compare Turn Speeds, Start requires a connected controller.
2. With a controller, complete the quick comparison. Verify aiming speed differs between candidates, mouse input does not move the camera, and the countdown is readable.
3. Pause and resume; disconnect and restart; confirm no unwanted settings changes.
4. Reach the results screen. If offered a recommendation, select **Apply recommendation**, restart the game, and check the speed in **Settings → Controls**. For a direct comparison in Play, try 90°/s and 360°/s. Holding the right stick fully sideways for half a second should turn the camera by 45° and 180°, respectively.
5. Run the original Controller Aim Test and normal training modes to check for regressions.

To verify a first launch, import a freshly extracted project into Godot, wait for the initial import to finish, then press **F5**. From **Auto Calibrate**, open **Controller Sensitivity** and **Compare Turn Speeds** in turn.
