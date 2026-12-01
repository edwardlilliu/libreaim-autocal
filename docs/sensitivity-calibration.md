# Sensitivity calibration: quick comparison

Open **Auto Calibrate → Controller Sensitivity → Calibrate**. Connect a controller, then start calibration. Manual controller sensitivity can also be saved on this screen. **Use default (180°/s)** restores a starting speed that turns halfway around in one second at full left-stick deflection. Controller speed is independent of mouse sensitivity.

## Quick comparison

Start once. Aim with the left stick and fire with RT/R2. Each speed presents one wide, one intermediate and one near-center target. The next speed starts as soon as you hit all three or ten seconds of active aiming have elapsed. The HUD shows the current speed, targets hit and time remaining. Three speeds take at most nine targets and 30 seconds of aiming. Esc or Back pauses. Disconnecting cancels the comparison.

The game tests your saved speed and speeds 20% below and above it, in shuffled order. A saved speed below 90°/s is compared with 144°/s and 216°/s. Speeds are clamped to 1–720°/s and duplicates are skipped. Identical stage parameters and a shared seed keep trials comparable. Target positions also depend on the camera direction and spawner visibility rules.

For each finished round, divide seconds elapsed by hit accuracy. Three hits in four shots at six seconds scores eight adjusted seconds. Three clean hits at the same pace scores six. A candidate must beat the baseline by at least 5% with at most one extra miss. Only completed rounds can qualify. An unfinished baseline or inconclusive scores keep the saved speed. This single comparison is a quick estimate of which tested speed suited the player.

**Apply recommendation** saves the winning speed and its trial results. Version 4 profiles identify the method as `quick_comparison` and record `validated = false` because there is no second comparison. Older saved speeds still load. **Settings → Controls** lets you adjust the speed directly, including from the pause menu. Trials use the selected controller's saved stick deadzone when available.

## Verification

On Windows, from the repository directory:

```powershell
.\tests\run-sensitivity-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
.\tests\run-controller-aim-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
```

The runners import the project and use disposable save directories under `.godot`, never the player's normal save data. The sensitivity suite covers candidate selection, incomplete/invalid measurements, full stage progression, temporary overrides, automatic transitions, saving/reloading, manual entry, pause, cancellation, disconnect, timeout, controller-only input, menu routing, and existing gameplay sensitivity updates. The aiming suite additionally checks shared speed defaults, crosshair alignment at different window sizes and real physics ray hits and misses against visible targets. These checks do not replace a physical-controller usability test.

Manual acceptance check:

1. Without a controller, Start is disabled and connection instructions are visible.
2. With a controller, complete the quick comparison. Verify aiming speed differs between candidates, mouse input does not move the camera, and the countdown is readable.
3. Pause and resume; disconnect and restart; confirm no unwanted settings changes.
4. Reach the results screen. If offered a recommendation, select **Apply recommendation**, restart the game, and check the speed in **Settings → Controls**. For a direct comparison in Play, try 90°/s and 360°/s. Holding the left stick fully sideways for half a second should turn the camera by 45° and 180°, respectively.
5. Run the original Controller Aim Test and normal training modes to check for regressions.

During baseline review, the existing humanoid glTF import produced a texture-index error, and the dummy renderer reported resource allocations at exit. These pre-existing diagnostics are separate from calibration assertions. Real-renderer preview of the new flow was also checked.
