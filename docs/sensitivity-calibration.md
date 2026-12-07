

## Flow
After changing a setting, keep aiming and hold **X (Xbox) or Square (PlayStation)** to feel your saved speeds and curve on the same target. Release to return to your edits. The bar at the bottom tells you which settings you are feeling.

1. Snapshot the current controller speed. Use 180°/s when there is no valid saved controller setting. Explicit saved speeds are preserved until the user saves a change.
2. Test the current speed, 80% of it, and 120% of it, in shuffled order. For a baseline below 90°/s, compare it with 144°/s and 216°/s instead, so an old slow setting does not trap the search. Clamp values to 1–720°/s and remove duplicates.
3. Before each measurement, run 3 unscored practice targets. Each measured round then requires 9 hits: 3 outer, 3 intermediate, 3 central targets. Reuse the existing aim-test scene, with a minimum target radius of 3.5% of its distance for this sensitivity flow. The same target sizes apply to every candidate and validation round; the original precision test is unchanged. The crosshair uses the same centered renderer as normal Play and deadzone verification.
4. Select a faster candidate only if it completes the equal-target benchmark at least 5% faster and its accuracy is no more than 2 percentage points lower than the baseline. Invalid/incomplete measurements cannot win. If no candidate qualifies, keep the baseline without further rounds.
5. Compare the selected candidate and baseline again, in shuffled order, using a fresh seed and another practice block before each measurement. Apply the same acceptance rule to these independent validation results.
6. Present the measured comparison. Only **Apply recommendation** saves a winning sensitivity and its evidence. **Keep current**, cancellation, timeout, or disconnect does not save trial settings.
Horizontal and vertical speed set degrees per second at full tilt along each axis. The existing deadzone calibration first converts physical travel to usable stick travel. Linear preserves that magnitude. Precision squares it while preserving direction. At 180°/s and half usable travel, horizontal speed is 90°/s on Linear and 45°/s on Precision. At full horizontal travel both turn at 180°/s. The graph displays the same response function that rotates the camera. A save from an older version starts with its previous speed on both axes and the Linear curve.

Up to 60 targets are required: 3 search blocks and 2 validation blocks, each with 3 practice and 9 measured targets. The speed default, target sizes, 5% improvement threshold, 2-point accuracy tolerance, search interval and target count are prototype defaults in `sensitivity_benchmark.gd`, not scientifically established calibration parameters.
Epic documents independent horizontal and vertical look speeds and an input curve that can soften small movements. LibreAim uses its own quadratic Precision curve and degree-per-second units. [Epic Games controller sensitivity settings](https://www.fortnite.com/news/aim-high-test-your-skills-in-the-combine)

## Input, measurement, and interruption rules
Sony's controller profile editor lets a player move the stick and inspect a response graph. LibreAim shows the current point on the curve while the player turns the actual camera. [PlayStation stick settings](https://www.playstation.com/en-us/support/hardware/set-up-edge-controller/)

<<<<<<< HEAD
- Only the selected controller supplies aim and shots during calibration. Mouse/keyboard aiming is ignored. These trials use the saved [deadzone calibration](deadzone-calibration.md) for that controller, as normal Play does, so stick drift doesn't skew the measurement; a controller without one keeps the default look deadzone.
- The shoot action uses the project's mapping (right shoulder by default). Esc or controller Back/Select pauses. Losing window focus also pauses.
- Each measured timer starts when Begin is pressed, including acquisition of the first target. Paused time is excluded. Hits, shots, accuracy, total elapsed time, and acquisition intervals are recorded, along with how many hits landed on the targets' critical and general areas (see [hit areas](hit-zones.md)). The critical/general counts are shown and saved but don't change which speed is recommended.
- Every block has a 75-second limit. A timeout or selected-controller disconnect invalidates the current run. Restart through setup rather than resuming partial measurements after reconnection.
- Candidate settings exist only on the temporary player instance. Ordinary Play reads the saved independent `controls/controller_sensitivity` value.
- Applying stores `controls/sensitivity_profile` with the baseline, chosen speed, controller metadata, seed, version, timestamp, search measurements, and validation measurements. This is one active controller setting, not a device-specific profile library.
=======
## Quick comparison
>>>>>>> e6740488625af7005bd57fb6c9544d305bce306f

## Reuse and scope
The number in °/s tells you how far the camera turns in one second with the left stick held fully to one side. At 180°/s, you face behind you in one second. At 360°/s, the same turn takes half a second. The setup screen and horizontal slider show the turnaround time for your setting.

`sensitivity_calibration.gd` coordinates the screens and rounds. `sensitivity_benchmark.gd` contains pure selection/validation rules. The existing `CalibrationTargetSpawner` accepts an optional seed; its default behavior remains random for the original aim test.
Choose **Auto Calibrate → Compare Turn Speeds** for the optional benchmark. Each candidate scales your horizontal and vertical rates together, within their allowed ranges, while retaining your curve. Start once. Aim with the left stick and fire with RT/R2. Each speed presents one wide, one intermediate and one near-center target. The next speed starts as soon as you hit all three or ten seconds of active aiming have elapsed. The HUD shows the current speed, targets hit and time remaining. Three speeds take at most nine targets and 30 seconds of aiming. Esc or Back pauses. Disconnecting cancels the comparison.

Seeds and identical stage parameters make trials comparable. Target placement still depends on current view and the spawner's visibility/recentering rules, so this does not guarantee identical world-space target sequences. Shuffled trial order and a separate validation seed reduce, but do not eliminate, practice/order effects. A short benchmark does not prove a universal best sensitivity. Physical-controller playtesting is required to tune the thresholds, target count, and search interval.
As each round starts, a cue below the crosshair shows the turn speed in °/s and whether it is faster, slower, or the same as your saved speed. You can aim and fire as soon as the target appears.

Related fixes: live mouse sensitivity changes now update immediately; the controller connection callback accepts both Godot signal arguments; shooting a non-target collider is counted as a miss, and the raycast is refreshed before shooting.
The game tests your saved speed and speeds 20% below and above it, in shuffled order. A saved speed below 90°/s is compared with 144°/s and 216°/s. Speeds are clamped to 1–720°/s and duplicates are skipped. Identical stage parameters and a shared seed keep trials comparable. Target positions also depend on the camera direction and spawner visibility rules.

For each finished round, divide seconds elapsed by hit accuracy. Three hits in four shots at six seconds scores eight adjusted seconds. Three clean hits at the same pace scores six. A candidate must beat the baseline by at least 5% with at most one extra miss. Only completed rounds can qualify. An unfinished baseline or inconclusive scores keep the saved speed. This single comparison is a quick estimate of which tested speed suited the player.

**Apply recommendation** saves the winning speed and its trial results. Version 4 profiles identify the method as `quick_comparison` and record `validated = false` because there is no second comparison. Older saved speeds still load. **Settings → Controls** lets you adjust the speed directly, including from the pause menu. Trials use the selected controller's saved stick deadzone when available.

The results screen compares your finish time and misses with your saved-speed round. For example, if you hit all three targets in 5.50 seconds with one miss at your saved speed, a clean 6.00-second round wins. The miss raises the saved round's score to 7.33 seconds. You decide whether to apply the change.

## Saving and exporting the two tests

In **Controller Sensitivity**, **Save** applies both axes and the curve to Play. **Export preview** writes the displayed edits while you are tuning. **Export saved** is available when the sliders match the saved settings and on the save receipt. The controller shortcut is Y / Triangle.

In **Compare Turn Speeds**, choose **Export results** on the results screen to keep the whole run, including timeouts and per-frame input samples. This works when the result is to keep your baseline. Choose **Apply recommendation** to use the selected settings in Play. After applying, **Export saved comparison** on the setup screen can recreate the round summaries from the saved profile, including after restart. The immediate export after Apply also includes frame samples. Once you leave the scene or start another comparison, the saved profile retains the round summaries. A subsequent manual settings change clears the old recommendation from the game settings.

Each export opens a new dated directory under `user://exports/`. It contains **sensitivity.json** (full LibreAim record, schema version 1) and **LibreAim-Left-Stick.xml** (left-stick mapping for PadForge's DS4Windows importer). Each export gets its own directory so a retry or later session preserves earlier results.

| JSON field | Unit or range | How to read it |
| --- | --- | --- |
| `settings.yaw_deg_per_s`, `settings.pitch_deg_per_s` | 1–720 degrees/second per axis | Camera turn rate at full travel along that axis. Both default to 180. The sliders use 0.1-degree/second steps. A D-pad adjustment moves 15 degrees/second. |
| `radial_exponent` | 1 or 2 | The magnitude of the usable stick input after the deadzone is raised to this power. Linear uses 1 and Precision uses 2. Both preserve direction. |
| `half_turn_seconds` | Seconds | 180 divided by horizontal speed. Useful for matching the rate in another game. |
| `comparison.baseline`, `comparison.selected` | Same units as settings | Original and selected settings. When no alternative qualifies, both contain the baseline. `settings_source` distinguishes saved, preview, comparison recommendation and comparison baseline. |
| `rounds[].yaw_deg_per_s`, `pitch_deg_per_s` | Degrees/second | Each candidate's actual rates. Vertical scales with horizontal from the baseline and clamps independently. |
| `elapsed_seconds`, `target_seconds[]` | Seconds | Active round duration and intervals from the start or previous hit to the next hit. Pauses do not consume the 10-second round limit. |
| `shots`, `hits`, `misses` | Counts | Each completed round has three hits. Misses equal shots minus hits. |
| `accuracy`, `adjusted_seconds` | Fraction 0–1, seconds | Accuracy is hits divided by shots, or zero before firing. A completed round scores elapsed time divided by accuracy. An incomplete round has a null score. |
| `seed`, `validated` | Integer 1–100,000,000 and Boolean | The target spawner shares one seed across rounds. A quick comparison has no independent validation run. |
| `frame_samples_by_speed[].samples[]` | Seconds, normalized axes, radians, degrees/second | The frame trace contains time since that round began (wall time, including pauses), raw and processed X/Y, yaw and pitch before/after the update in radians, both speed settings and the curve name. |

Round fields are under `comparison.rounds[]`. Input traces and the seed live under `comparison`. An unscored tuning export has no comparison section.

**Using PadForge.** In **Profiles → Get Profiles → Import a File**, open the XML, review the preview, import the profile and assign your controller. The export uses the DS4Windows v5 vocabulary and an Xbox 360 virtual output. The left-stick curve is `linear` or `quadratic`. The JSON and a comment in the XML give the full-stick camera rates. Set those rates in the destination game's look controls. If the game uses an arbitrary horizontal slider, time a 180° turn at full horizontal tilt and adjust toward `half_turn_seconds`. Apply the curve in one place to avoid doubling it. Other games may aim with the right virtual stick, and a game's own response, acceleration and diagonal handling can affect the result. The deadzone test retains its separate CSV export. [PadForge import guide](https://padforge.org/docs/guides/profile-import/) · [PadForge field mapping](https://github.com/hifihedgehog/PadForge/issues/561)

## Verification

On Windows, from the repository directory:

```powershell
.\tests\run-sensitivity-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
.\tests\run-controller-aim-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
.\tests\run-hit-zone-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
```

The runners import the project and use disposable save directories under `.godot`, never the player's normal save data. The sensitivity suite covers candidate selection, incomplete/invalid measurements, full stage progression, temporary overrides, validation, saving/reloading, manual entry, pause, cancellation, disconnect, timeout, controller-only input, menu routing, and existing gameplay sensitivity updates. The aiming suite additionally checks shared speed defaults, crosshair alignment at different window sizes and real physics ray hits and misses against visible targets. These checks do not replace a physical-controller usability test.
The runners import the project and use disposable save directories under `.godot`, never the player's normal save data. The sensitivity suite covers candidate selection, incomplete/invalid measurements, full stage progression, temporary overrides, automatic transitions, saving/reloading, manual entry, pause, cancellation, disconnect, timeout, controller-only input, menu routing, and existing gameplay sensitivity updates. The aiming suite additionally checks shared speed defaults, crosshair alignment at different window sizes and real physics ray hits and misses against visible targets. These checks do not replace a physical-controller usability test.

Manual acceptance check:

1. Without a controller, Start is disabled and connection instructions are visible.
2. With a controller, complete practice and measurement blocks. Verify aiming speed differs between candidates, mouse input does not move the camera, and stage progress is readable.
1. In Controller Sensitivity, edit both rates and the curve, test the camera, and verify Save and Discard. In Compare Turn Speeds, Start requires a connected controller.
2. With a controller, complete the quick comparison. Verify aiming speed differs between candidates, mouse input does not move the camera, and the countdown is readable.
3. Pause and resume; disconnect and restart; confirm no unwanted settings changes.
4. Reach either recommendation or no-improvement results. Apply if offered, restart the game, and confirm the selected speed persists in ordinary Play.
4. Reach the results screen. If offered a recommendation, select **Apply recommendation**, restart the game, and check the speed in **Settings → Controls**. For a direct comparison in Play, try 90°/s and 360°/s. Holding the left stick fully sideways for half a second should turn the camera by 45° and 180°, respectively.
5. Run the original Controller Aim Test and normal training modes to check for regressions.

During baseline review, the existing humanoid glTF import produced a texture-index error, and the dummy renderer reported resource allocations at exit. These pre-existing diagnostics are separate from calibration assertions. Real-renderer preview of the new flow was also checked.
To verify a first launch, import a freshly extracted project into Godot, wait for the initial import to finish, then press **F5**. From **Auto Calibrate**, open **Controller Sensitivity** and **Compare Turn Speeds** in turn.
