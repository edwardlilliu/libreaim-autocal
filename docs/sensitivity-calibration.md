# Controller Sensitivity and Fine-Tune Sensitivity

There are two calibrations, meant to be run in order:

1. **Controller Sensitivity** finds your baseline curve: how fast to aim left/right and up/down at full tilt and near the center of the stick, and how fast to turn at full tilt. That covers general movement and snapping to things.
2. **Fine-Tune Sensitivity** (formerly the Controller Aim Test; its id is still `aim_test`) fine-tunes the curve for hitting targets after the snap. It starts from whatever is saved and refines it a little more each run.

Aim with the right stick and fire with RT/R2 everywhere. Both use the same controller settings as Play, and the selected controller's saved stick deadzone when there is one.

## What gets set

Left/right and up/down are separate:

- Each has a **full-tilt speed** in degrees per second (°/s): how far the camera turns in one second with the stick held all the way along that axis.
- Each has a **stick curve**: how much of that speed you get at partial travel. The curve shapes each axis on its own, as PadForge and DS4Windows do, after the deadzone calibration has turned physical travel into usable travel.
  - **Linear** passes travel through.
  - **Precision** squares it (Jeremiah's `input × |input|`).
  - **Custom** is a point list in PadForge's format, evaluated exactly as PadForge does.

Linear and Precision are the two ends of one family: speed = travel ^ curve, with Linear at curve 1 and Precision at curve 2. Controller Sensitivity measures where you sit in that family (`Benchmark.shape_curve`). A result of exactly 1 or 2 is saved as Linear or Precision, and anything else as a custom point list.

## Controller Sensitivity

**Auto Calibrate → Controller Sensitivity → Start calibration.** It takes about 7 minutes. Setup also asks **How you turn**, which sets how fast the max turn speed is allowed to get (only Controller Sensitivity changes it):

| Style | Turns may carry past the target about | For |
| --- | --- | --- |
| Precise | 1 in 10 | Steady, deliberate aim |
| Balanced | 1 in 5 | Most players |
| Fast | 1 in 3 | Movement shooters and high-level play |

1. **Warm-up.** Six targets, including two behind you. Not scored.
2. **Speeds and curve.** Rounds of twelve targets: eight snaps (some straight left or right, some straight up or down) and four small moves near the crosshair. Each axis has two searches.
   - **Full tilt.** Every run starts at the same speeds (180°/s left/right, 135°/s up/down), whatever was saved. Henry's curve recording gives two things for every snap: how long the stick sat at full tilt (the speed held you back) and how far the aim carried past. Snaps that wait at full tilt push the speed up, and snaps that carry past push it down. Even a clean snap leans a little one way, so the speed always has a direction.
   - **The center of the stick.** This search starts at curve 1.5, halfway between Linear and Precision, and moves the curve's shape. It reads every small move (starting within 12° of the target, from any target).
     - **Carried past** (beyond the target's far edge) says the center is too fast.
     - **Fell short** (a second push toward the target with more than a quarter of the move left, no pause needed) says it is too slow.
     - **Needed a hard push** (past 60% stick for a small move) also says it is too slow.
     - Carrying past costs a turn back, about twice what one more push costs, so it counts double. The center settles where small moves carry past half as often as they fall short or need a hard push. With nothing to go on, the shape stays put while the full-tilt speed scales it.
   - Moves stay large while a search heads one way, and shrink each time it turns back, so it homes in. The HUD shows each speed, the quarter-stick speed, and how far it can still move. Each round's cue says what happened and which way each search went.
   - A search has settled once its last three moves were under 4% and it is going back and forth. That takes 6 to 14 rounds. The result is the average of the second half of its rounds.
   - Each round plays the curve the searches point to at that moment, so you feel it change.
3. **Turns.** Rounds of six targets out of view, 75–165° to your left or right and at different heights.
   - The targets are spread around the arena (never more than 150° either side of its front), so turns go back and forth instead of round and round.
   - The targets are big, since this is about turning and stopping, not precise aim.
   - **The turn arrow** shows the way, so there's nothing to read (see below).
   - The max turn speed homes in the same way: faster after rounds where fewer turns carried past than your style allows, slower when more did. That takes 4 to 10 rounds.

**The turn arrow.** In every round of both calibrations, a target that appears out of view gets a small arrow beside the crosshair. It's in the targets' colour (the target colour setting), filled like a bullseye and ringed like a target's outer part, so the eye goes to it the way it would to a target:

- It points the way to the target, up or down too. Behind you it points the way to turn, left or right first, since the view can't tip over the top.
- It shrinks and fades as the target gets closer to the edge of the screen, and is gone once the target is on screen. It doesn't come back for that target.
- Targets that appear in view never get one.
- Both warm-ups, which have the first targets out of view, show three screenshots of it (`assets/images/calibration/`): appearing, shrinking, and gone with the target on screen. If the pictures can't be loaded, they're left out rather than shown as empty frames.

**The menu.** **Export to PadForge** and **Extra Help** are entries of their own that run as soon as they're picked; the calibrations are picked, then started with **Calibrate**. Each entry has a thumbnail in the style of the Play section's (`icon.svg` in its folder, 400 × 200, slate on the dark panel), shown in the list and above its description.

**Instructions are kept short.** Each setup and briefing says what to do in a line or two, for example: "Targets will now appear outside your view. Snap towards them and hit the bullseye quickly." How each step works is here, not on screen.

**The baseline:**

- **Left/right** follows its measured curve up to the aim speed, then eases into a **turn boost** above 85% stick, up to the max turn speed at full tilt. Easing in keeps the curve smooth where the boost starts.
- **Up/down** follows its own measured curve up to its full-tilt speed.

**The results** are built to read at a glance:

- three cards: **Left / right** and **Up / down** (full-tilt speed, curve shape, speed at quarter stick), and **Max turn** (speed, half-turn time, turning style)
- your previous run on this controller, if there is one, in one line
- both curves against your saved ones, in °/s
- the buttons

**Show all details** (the last button) opens the rest below. It hides them again as **Hide details**, and the right stick scrolls:

- charts of how each search homed in, round by round: full tilt, quarter stick, and max turn
- a sentence per axis, and the turning style
- a table of every round (Jeremiah's results table): speeds, time, misses, critical and general hits, and what happened

**Buttons:**

- **Apply baseline** saves it and *replaces any fine-tuned curve*, since those fixes were measured at the old speeds. It then offers **Continue to Fine-Tune Sensitivity**.
- **Fine-tune** adjusts the baseline by hand.
- **Keep current** leaves everything as it was.
- **Run again** returns to setup.

If fewer than half the targets were hit, there is no baseline.

Measured with a simulated player (`--repeat` in the test suite): reaction time, a partly anticipated visual delay, thumb tremor, noise that grows with the push, and fixed habits. It is the same "person" every run with different noise, starting from different saved settings:

| Result | Range |
| --- | --- |
| Left/right aim speed | 288–302°/s (±2%) |
| Up/down | 260–304°/s (±8%) |
| Max turn speed | 620–685°/s (±5%) |

The simulated player's small moves nearly always land, so its curve stays at the starting 1.5. The curve search itself is tested against model players whose small moves carry past more often as the center gets faster and need hard pushes as it gets slower. From the same start, it settles within about 0.15 of each one's balance point, from Linear to past Precision.

## Fine-Tune Sensitivity

**Auto Calibrate → Fine-Tune Sensitivity → Start fine-tuning.**

- **Rounds.** Each round has 14 targets: the classic aim test's own wide flicks (two straight left or right, one straight up or down), mid flicks and fine adjustments, plus two turns to targets out of view. Targets are normal size.
- **First pushes.** Every approach to a target (everything pushed one way toward it until you turn back) starts with a planned first push. It ends where the push eases off and picks up again, where you let go, or where you turn back. No pause is needed for any of these. From Henry's recording each first push gives two things:
  - how far it got against how far there was to go (its reach), and
  - how much of that distance it covered at each stick travel, on the way up and back down.
  A push that came up 20% short using mostly 40–60% stick says the curve is slower than you expect around there. A push also ends where the stick flips straight to the other side. A first push is expected to reach the target. People stop short by different amounts for different moves: well short on small, careful ones, nearly on target on big flicks. So no single "expected short" value fits everyone. One that fits someone's flicks reads their careful moves as too slow, and one that fits their careful moves reads their flicks as too fast. Bobbing is caught directly instead (see bouncing below).
  - Only the part of a push that went past the target itself counts double, which leans the result a little slow.
  - A first push held at full tilt for a quarter second or more says too slow, whatever its reach. When you hold full tilt you let go once you see you've arrived, so the push lands near the target at any speed, and waiting on the stick is the real signal. Controller Sensitivity's snaps work the same way.
- **Your habit, and how much you adapt.** People partly adapt to whatever curve they're given, which hides part of any mismatch, and how much varies from person to person. Because fine-tuning changes the curve every round, it can tell the two apart. It compares how your first pushes changed as the curve changed, which measures how much you adapt. What's left is the speed you expect at each stick travel (your habit). The fit is a regularized least-squares fit over 11 points along the stick, kept smooth from one point to the next, with:
  - Overshoots counting double, so a part of the stick that scatters both ways ends a little slower than the habit. Overshooting costs a turn back.
  - Pushes held back by the stick's round edge (a big diagonal, where both axes share full tilt) left out. That isn't the curve's doing.
  - Every first push of the run so far counted (older rounds count less), which is also what shows how much you adapt.
  - Few critical hits on fine-aim targets slowing fine aim slightly.
- **How the curve changes.** The speed at each stick travel moves 80% of the way toward the estimated habit in the first round, less each round after. One round changes the speed at any travel by at most −30% / +40%. Each travel moves on its own, so the curve can take any rising shape, not just steeper or flatter. The round cue says what changed ("Adjusted: L/R mid +12%, U/D flicks −5%").
- **No jumps or dead shelves.** The fit lightly penalizes bumps (enough that one noisy round can't make one). The aiming part of the curve keeps every stretch's steepness (as an exponent on log scales, where Linear is 1 and Precision 2) between 0.2 and 3.5. Everything in between is left to your evidence, so the curve can take its own shape.
  - A curve that leaps off the center makes tiny thumb movements produce real speed, which bounces you over targets. Below 30% stick, the curve is also never flatter than 0.9, so the center is never quicker off the mark than the rest of the stick.
  - A flat shelf makes pushing further do almost nothing.
  - The guard works outward from half travel.
- **Bouncing back and forth over targets.** Moves that start near a target (within 4 target radii) are homing in. One that carries beyond the target's far edge bounced over it, at whatever stick travel it used.
  - When more than a quarter of the homing-in at some travel bounces, with recent rounds counting most, that part of the stick slows down by up to 22% a round. The habit fit can't speed it up again that run.
  - The speed it bounced at is remembered. Later runs keep that part of the stick at most 90% of it, so it can't creep back up run after run. The cap is blended smoothly into the neighbouring parts of the stick, so it doesn't leave a step.
  - The results say which part of the stick bounced. A new Controller Sensitivity baseline clears these limits.
- **The result** is the average of the second half of the rounds' curves, which evens out any one round's noise, as Controller Sensitivity's searches do.
- **When it stops.** Once two rounds in a row changed nothing by more than 2.5% (after at least 3 rounds), or after 8 rounds.
- **Later runs** continue from the saved curve and keep what was learned (if it was learned with the same measurement plan: a new plan starts the learning over from your saved curve). Stick travels that earlier runs already measured well move in smaller steps, so the curve settles instead of wobbling. Travels with little evidence so far keep their full steps. A curve you've changed by hand in Fine-tune starts fresh.
- **The max turn speed stays put.** It belongs to Controller Sensitivity, which sets it for moving around and snapping to areas against big targets. The turn boost (above 85% stick on left/right) has its own fit points and only reshapes so the curve still reaches the same full tilt. Its own mismatch doesn't bend the aiming part of the curve.
  - If earlier fine-tuning runs lowered it (before this rule), the next run puts it back to the speed on record from Controller Sensitivity for this controller and says so. A speed you set by hand in Fine-tune stays as it is.
  - To turn faster or slower, run Controller Sensitivity again. Pick **Fast** under **How you turn** if you want turns that carry past more often in exchange for speed.
- **Check.** If the curve changed by more than 3%, your starting curve and the fine-tuned one take turns (A B B A), scored like Jeremiah's comparison. The result only decides which button is highlighted.

The results put what matters first:

- three cards: the check (how much faster or slower the fine-tuned curve was, and misses against before, coloured by which won), **Left / right** (the max turn speed, kept) and **Up / down** (full tilt, and what it was)
- a highlighted note for anything that needs your attention: a part of the stick that bounced and is now capped, or a max turn speed put back
- **What changed**: a small grid with each axis's change per part of the stick (fine aim 0–30%, mid 30–60%, flicks 60–85%, turn boost; thirds on up/down). Faster shows green, slower amber, and a part that bounced is marked.
- before and after curves, then the buttons

**Show all details** opens the rest:

- one line per region with what was seen and what changed. For example: "Fine aim: of 19 approaches 5 carried past, 2 fell short, 12 landed, first pushes got 90% of the way, 6 bounces back and forth over the target (53 moves) → 35% slower".
- a table of rounds, with each round's biggest changes
- the check, in a sentence and a table

Then **Apply fine-tuned curve**, **Fine-tune**, **Keep current** or **Run again**. The applied profile keeps the baseline it grew from on record, plus what the fit learned: how much you adapt and how much evidence each stick travel has.

**Practice only (no changes)** plays the classic aim test through the regular gameplay manager, like the scenarios under Play.

### How close it gets

Tested with a simulated player that aims like a person:
- a planned, smooth first push from the speeds it expects (its habit, partly adapted to the curve in use)
- another planned push after a feedback delay if needed
- full tilt against the stick's edge
- noise in how far each push goes, and first pushes that stop about 8% short on purpose

Each test starts from a Controller Sensitivity-style curve. Habits are shaped differently on purpose, and players adapt to different degrees. The figures are % off the habit, left/right, at 15–80% stick:

| Player | After 1 run | After 2 runs |
| --- | --- | --- |
| Fast-center habit (sketch-like), adapts 0.6 | within 22% | within 22% |
| Power habit, adapts 0.6 | within 15% | within 14% |
| S-curve habit, adapts 0.6 | within 25% from 33% stick up; +53% at 15% | within 26% from 33% up |
| Fast-center habit, adapts 0.3 | within 18% | within 17% |
| Fast-center habit, adapts 0.85 | up to −46% at 15% | up to −39% |

A player who is careful in the way people are (small moves stop well short on purpose, big flicks nearly reach) ends with a center and lower middle faster than their habit. That's where bobbing comes from, and the bounce guard catches it when it happens. Starting from an up/down curve with a flat middle, one run brought that player's 66–80% stick to within 10–21% of their habit.

Players who adapt very heavily hide most of any mismatch, so their curves move less, though they also cope with almost any curve.

A player with an up/down curve that leaps off the center and then goes flat (like one seen in testing), who is used to a gentle center, bounced over targets. At 10% stick, one Fine-Tune Sensitivity run took the curve from 33°/s to 4°/s, and a second left it at 5°/s (that player's habit: 6°/s).

A player whose up/down top speed was far too slow (75°/s, used to 200°/s) held the stick at full tilt waiting on it. One run took it to 155°/s.

The test suite checks all three:
- One run takes a differently shaped habit from 70% off on average to under 40% of that. It reached 14%.
- A bouncing center is slowed and stays well below where it bounced.
- Full-tilt holds speed the top up.

## Fine-tuning by hand

**Fine-tune** (from either calibration's results or setup) opens the live range inside the calibration:

- left/right and up/down speed sliders, and a curve button for each axis (Linear → Precision → Custom when a calibration made one)
- a graph of both curves (green left/right, blue up/down) with your saved curves in grey
- the bar at the bottom: **Apply (A / ×)** saves and returns; **Cancel (B / ○)** goes back to the results or setup (with unsaved edits it asks first); hold **X / □** to feel your saved settings

Use the D-pad up/down to pick a setting and left/right to change it, or the mouse.

Opened from results, the range starts from the suggestion and labels it **Suggested** until you change something. Saving keeps the calibration's measurements, noting whether you adjusted them. The same controls are in **Settings → Controls**, where edits save immediately.

## Exporting saved settings

Apply your calibration or manual edits first. **Auto Calibrate → Export to PadForge** writes three files as soon as it's picked, to a new dated folder under `user://exports/`.

- **LibreAim-Right-Stick.pfprofile** is the native PadForge profile. It preserves separate horizontal and vertical right-stick curves.
- **sensitivity.json** (schema version 3) records both speeds and both curves, including PadForge point lists per axis (`curve_points`, `vertical_curve_points`).
- **LibreAim-Right-Stick.xml**, for PadForge's DS4Windows importer. Its built-in curve modes hold one Linear or quadratic curve, so custom or per-axis setups are approximated, with a comment pointing to the exact points.

## Verification

For a [native PadForge export](../readme.md#export-to-padforge), pick **Auto Calibrate → Export to PadForge**. Check that the new folder contains **LibreAim-Right-Stick.pfprofile** alongside the JSON and XML. Import the `.pfprofile` into PadForge, assign a controller and check both aim axes at half travel. Linear should output about 50% and Precision about 25%. Check that the left stick and triggers still respond normally.

On Windows, from the repository directory:

```powershell
.\tests\run-auto-calibration-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
.\tests\run-sensitivity-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
.\tests\run-controller-aim-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
.\tests\run-hit-zone-tests.ps1 -Godot 'C:\path\to\Godot_console.exe'
```

`auto_calibration_test.gd` covers:

- per-axis curves against PadForge reference values
- reading pushes from a recording: clean, carried past (including passing over and turning straight back), held at full tilt, falling short (a second push with or without letting go, vs. a one-frame flicker or easing smoothly onto the target), correction, wobble, small moves with and without a hard push
- Jeremiah's Linear and Precision as the ends of the measured curve shapes
- the searches homing in under noise, including the curve search against model players
- the baseline curve and its boost
- the first-push fit (recovering a known habit and adaptation) and reshaping by stick travel
- one Fine-Tune Sensitivity run moving a curve most of the way to a differently shaped habit
- bouncing: crossings detected (including flipping the stick straight over), a bouncing center slowed and kept slow over a second run, and jumpy curves evened out
- what a first push says: holding full tilt means too slow, only the part past the target counts double, bounce caps leave no steps, no quick-off-the-mark center
- both calibrations played end to end by the simulated player, including pause, a skipped target, Apply, Fine-tune (Apply and Cancel), and a second Fine-Tune Sensitivity run continuing from the first

Jeremiah's `sensitivity_calibration_test.gd` still covers the benchmark rules, temporary speeds per round, controller-only input, pause, disconnect, cancel, timeouts, saving and the live range.

To check repeatability yourself:

```
godot --headless --path . --script res://tests/auto_calibration_test.gd --fixed-fps 60 -- --repeat 8
godot --headless --path . --script res://tests/auto_calibration_test.gd --fixed-fps 60 -- --aim-runs 6 --detail
godot --headless --path . --script res://tests/auto_calibration_test.gd --fixed-fps 60 -- --aim-runs 3 --ballistic --habit-x "0,0;0.15,0.131;0.33,0.269;0.5,0.369;0.66,0.44;0.85,0.5;0.92,0.62;1,1" --adapt 0.6
```

Manual check with a real controller:

1. **Speeds and curve.** Run Controller Sensitivity twice. Each search should home in, both runs should give a curve (not a straight line) unless your small moves really do balance there, and the two results should be close.
2. **Turns.** Turn targets should land at varied spots without you spinning in circles.
3. **Fine-Tune Sensitivity.** Apply the baseline, then run Fine-Tune Sensitivity two or three times. The first run should change the curve the most. In **What changed**, and in the region lines under **Show all details**, parts where first pushes got well short of the target should speed up, and parts where they carried past should slow down. Later runs should change less and less.
4. **Fine-tune.** Open it from the results. Apply and Cancel should both bring you back.
5. **Play.** Restart and check both speeds and curves in **Settings → Controls**. In Play, the turn boost should only kick in at the very end of the stick.
