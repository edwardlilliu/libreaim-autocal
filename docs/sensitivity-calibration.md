# Controller sensitivity

Open **Auto Calibrate → Controller Sensitivity → Calibrate** for the live range. Aim with the left stick and fire with RT/R2. Targets are optional. Use the D-pad up/down to select a setting and left/right to change it, or use the mouse. **Save** applies the settings to Play and shows the two saved speeds and curve. With unsaved edits, **Back** opens a prompt with **Keep tuning** selected. If nothing changed, **Back** leaves immediately. The same controls are in **Settings → Controls**, where edits save immediately.

After changing a setting, keep aiming and hold **X (Xbox) or Square (PlayStation)** to feel your saved speeds and curve on the same target. Release to return to your edits. The bar at the bottom tells you which settings you are feeling.

Horizontal and vertical speed set degrees per second at full tilt along each axis. The existing deadzone calibration first converts physical travel to usable stick travel. Linear preserves that magnitude. Precision squares it while preserving direction. At 180°/s and half usable travel, horizontal speed is 90°/s on Linear and 45°/s on Precision. At full horizontal travel both turn at 180°/s. The graph displays the same response function that rotates the camera. A save from an older version starts with its previous speed on both axes and the Linear curve.

Epic documents independent horizontal and vertical look speeds and an input curve that can soften small movements. LibreAim uses its own quadratic Precision curve and degree-per-second units. [Epic Games controller sensitivity settings](https://www.fortnite.com/news/aim-high-test-your-skills-in-the-combine)

Sony's controller profile editor lets a player move the stick and inspect a response graph. LibreAim shows the current point on the curve while the player turns the actual camera. [PlayStation stick settings](https://www.playstation.com/en-us/support/hardware/set-up-edge-controller/)

## Quick comparison

The number in °/s tells you how far the camera turns in one second with the left stick held fully to one side. At 180°/s, you face behind you in one second. At 360°/s, the same turn takes half a second. The setup screen and horizontal slider show the turnaround time for your setting.

Choose **Auto Calibrate → Compare Turn Speeds** for the optional benchmark. Each candidate scales your horizontal and vertical rates together, within their allowed ranges, while retaining your curve. Start once. Aim with the left stick and fire with RT/R2. Each speed presents one wide, one intermediate and one near-center target. The next speed starts as soon as you hit all three or ten seconds of active aiming have elapsed. The HUD shows the current speed, targets hit and time remaining. Three speeds take at most nine targets and 30 seconds of aiming. Esc or Back pauses. Disconnecting cancels the comparison.

As each round starts, a cue below the crosshair shows the turn speed in °/s and whether it is faster, slower, or the same as your saved speed. You can aim and fire as soon as the target appears.

The game tests your saved speed and speeds 20% below and above it, in shuffled order. A saved speed below 90°/s is compared with 144°/s and 216°/s. Speeds are clamped to 1–720°/s and duplicates are skipped. Identical stage parameters and a shared seed keep trials comparable. Target positions also depend on the camera direction and spawner visibility rules.

For each finished round, divide seconds elapsed by hit accuracy. Three hits in four shots at six seconds scores eight adjusted seconds. Three clean hits at the same pace scores six. A candidate must beat the baseline by at least 5% with at most one extra miss. Only completed rounds can qualify. An unfinished baseline or inconclusive scores keep the saved speed. This single comparison is a quick estimate of which tested speed suited the player.

**Apply recommendation** saves the winning speed and its trial results. Version 4 profiles identify the method as `quick_comparison` and record `validated = false` because there is no second comparison. Older saved speeds still load. **Settings → Controls** lets you adjust the speed directly, including from the pause menu. Trials use the selected controller's saved stick deadzone when available.

The results screen compares your finish time and misses with your saved-speed round. For example, if you hit all three targets in 5.50 seconds with one miss at your saved speed, a clean 6.00-second round wins. The miss raises the saved round's score to 7.33 seconds. You decide whether to apply the change.

## Verification

On Windows, from the repository directory:

```powershell
.\tests\run-sensitivity-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
.\tests\run-controller-aim-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
```

The runners import the project and use disposable save directories under `.godot`, never the player's normal save data. The sensitivity suite covers candidate selection, incomplete/invalid measurements, full stage progression, temporary overrides, automatic transitions, saving/reloading, manual entry, pause, cancellation, disconnect, timeout, controller-only input, menu routing, and existing gameplay sensitivity updates. The aiming suite additionally checks shared speed defaults, crosshair alignment at different window sizes and real physics ray hits and misses against visible targets. These checks do not replace a physical-controller usability test.

Manual acceptance check:

1. In Controller Sensitivity, edit both rates and the curve, test the camera, and verify Save and Discard. In Compare Turn Speeds, Start requires a connected controller.
2. With a controller, complete the quick comparison. Verify aiming speed differs between candidates, mouse input does not move the camera, and the countdown is readable.
3. Pause and resume; disconnect and restart; confirm no unwanted settings changes.
4. Reach the results screen. If offered a recommendation, select **Apply recommendation**, restart the game, and check the speed in **Settings → Controls**. For a direct comparison in Play, try 90°/s and 360°/s. Holding the left stick fully sideways for half a second should turn the camera by 45° and 180°, respectively.
5. Run the original Controller Aim Test and normal training modes to check for regressions.

During baseline review, the existing humanoid glTF import produced a texture-index error, and the dummy renderer reported resource allocations at exit. These pre-existing diagnostics are separate from calibration assertions. Real-renderer preview of the new flow was also checked.
