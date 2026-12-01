# Sensitivity calibration: initial benchmark

Open **Auto Calibrate → Controller Sensitivity → Calibrate**. Connect a controller, then start calibration. Manual controller sensitivity can also be saved on this screen. **Use default (180°/s)** restores a starting speed that turns halfway around in one second at full left-stick deflection. Controller speed is independent of mouse sensitivity.

## Flow

1. Snapshot the current controller speed. Use 180°/s when there is no valid saved controller setting. Explicit saved speeds are preserved until the user saves a change.
2. Test the current speed, 80% of it, and 120% of it, in shuffled order. For a baseline below 90°/s, compare it with 144°/s and 216°/s instead, so an old slow setting does not trap the search. Clamp values to 1–720°/s and remove duplicates.
3. Before each measurement, run 3 unscored practice targets. Each measured round then requires 9 hits: 3 outer, 3 intermediate, 3 central targets. Reuse the existing aim-test scene, with a minimum target radius of 3.5% of its distance for this sensitivity flow. The same target sizes apply to every candidate and validation round; the original precision test is unchanged. The crosshair uses the same centered renderer as normal Play and deadzone verification.
4. Rank completed rounds by adjusted time, calculated as elapsed seconds divided by hit accuracy. For example, nine hits in twelve shots at 20 seconds scores 26.67 adjusted seconds. Nine hits in nine shots at the same pace scores 20.00. To qualify, a candidate must reduce adjusted time by at least 5% and use at most one more shot than the baseline. Either a lower or a higher turn speed may win. Keep the baseline if none qualifies.
5. Compare the selected candidate and baseline again, in shuffled order, using a fresh seed and another practice block before each measurement. Apply the same acceptance rule to these independent validation results.
6. Present the measured comparison. Only **Apply recommendation** saves a winning sensitivity and its evidence. **Keep current**, cancellation, timeout, or disconnect does not save trial settings.

Up to 60 targets are required across three search blocks and two validation blocks. Each has three practice and nine measured targets. The 5% threshold and one-extra-shot limit are prototype choices in `sensitivity_benchmark.gd`.

## Input, measurement, and interruption rules

- Only the selected controller supplies aim and shots during calibration. Mouse/keyboard aiming is ignored. These trials use the saved [deadzone calibration](deadzone-calibration.md) for that controller, as normal Play does, so stick drift doesn't skew the measurement; a controller without one keeps the default look deadzone.
- Aim with the left stick and fire with the right trigger (RT/R2). A squeeze counts once in single-shot rounds. The Tracking scenario supports sustained fire while the trigger is held. Esc or controller Back/Select pauses. Losing window focus also pauses.
- Each measured timer starts when Begin is pressed, including acquisition of the first target. Paused time is excluded. Hits, shots, accuracy, total elapsed time, and acquisition intervals are recorded.
- Every block has a 75-second limit. A timeout or selected-controller disconnect invalidates the current run. Restart through setup rather than resuming partial measurements after reconnection.
- Candidate settings exist only on the temporary player instance. Ordinary Play reads the saved independent `controls/controller_sensitivity` value.
- Applying saves the speed and its benchmark evidence (`controls/sensitivity_profile`) together. **Settings → Controls → Controller turn speed at full stick** displays that speed in degrees per second in the main menu and pause menu. Editing it takes effect in Play immediately and clears evidence for the superseded speed. If saving fails, the previous speed stays active and the screen reports the error.

## Reuse and scope

`sensitivity_calibration.gd` coordinates the screens and rounds. `sensitivity_benchmark.gd` contains pure selection/validation rules. The existing `CalibrationTargetSpawner` accepts an optional seed; its default behavior remains random for the original aim test.

Seeds and identical stage parameters make trials comparable. Target placement still depends on current view and the spawner's visibility/recentering rules, so this does not guarantee identical world-space target sequences. Shuffled trial order and a separate validation seed reduce, but do not eliminate, practice/order effects. A short benchmark does not prove a universal best sensitivity. Physical-controller playtesting is required to tune the thresholds, target count, and search interval.

Related fixes: live mouse sensitivity changes now update immediately; the controller connection callback accepts both Godot signal arguments; shooting a non-target collider is counted as a miss, and the raycast is refreshed before shooting.

## Verification

On Windows, from the repository directory:

```powershell
.\tests\run-sensitivity-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
.\tests\run-controller-aim-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
```

The runners import the project and use disposable save directories under `.godot`, never the player's normal save data. The sensitivity suite covers candidate selection, incomplete/invalid measurements, full stage progression, temporary overrides, validation, saving/reloading, manual entry, pause, cancellation, disconnect, timeout, controller-only input, menu routing, and existing gameplay sensitivity updates. The aiming suite additionally checks shared speed defaults, crosshair alignment at different window sizes and real physics ray hits and misses against visible targets. These checks do not replace a physical-controller usability test.

Manual acceptance check:

1. Without a controller, Start is disabled and connection instructions are visible.
2. With a controller, complete practice and measurement blocks. Verify aiming speed differs between candidates, mouse input does not move the camera, and stage progress is readable.
3. Pause and resume; disconnect and restart; confirm no unwanted settings changes.
4. Reach the results screen. If offered a recommendation, select **Apply recommendation**, restart the game, and check the speed in **Settings → Controls**. For a direct comparison in Play, try 90°/s and 360°/s. Holding the left stick fully sideways for half a second should turn the camera by 45° and 180°, respectively.
5. Run the original Controller Aim Test and normal training modes to check for regressions.

During baseline review, the existing humanoid glTF import produced a texture-index error, and the dummy renderer reported resource allocations at exit. These pre-existing diagnostics are separate from calibration assertions. Real-renderer preview of the new flow was also checked.
