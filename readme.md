![LibreAim logo](https://img.itch.zone/aW1nLzIzMjE0NzcwLnBuZw==/original/12jgj0.png)

A free and open source FPS aim trainer, made with Godot 4.

## Controller sensitivity calibration

Open `project.godot` in Godot 4.7 and run the project. Choose **Auto Calibrate → Controller Sensitivity** to adjust horizontal speed, vertical speed and stick response in a live range. Aim with the right stick, move with the left stick and fire with RT/R2. Use the D-pad or mouse to adjust, then save when the camera feels right. **Compare Turn Speeds** is a separate optional 30-second comparison. Both modes use the same controller settings as Play.

See [the calibration guide](docs/sensitivity-calibration.md) for the selection rules, limitations, and test instructions.

Targets are two spheres, a small **critical** sphere inside a larger **general** sphere; both count as hits, and the end screen and sensitivity results show them as separate scores. See [hit areas](docs/hit-zones.md).

## Export to PadForge

1. In **Auto Calibrate → Controller Sensitivity**, choose **Export saved to PadForge**. To try unsaved edits, choose **Export preview** in the live range. The comparison screen's **Export results** also includes the profile.
2. Open **Profiles → Get Profiles → Import a File** in PadForge and choose **LibreAim-Right-Stick.pfprofile** from the folder LibreAim opened. Activate the imported profile and assign your gamepad to its Xbox slot.
3. Check both right-stick curves. At half usable travel, Linear gives 50% output and Precision gives about 25%. PadForge keeps curves you already set on the device. Apply the response curve only once.

The profile name lists horizontal and vertical full-stick speeds in degrees per second. Set those speeds in the destination game. If it uses a slider, time a full-stick 180° turn and compare it with `half_turn_seconds` in the accompanying **sensitivity.json**.

Every export creates a new folder under **User Folder → exports**. **LibreAim-Right-Stick.xml** remains available for the DS4Windows import route. Import just one format. Deadzone values remain in the separate CSV.

## Controller deadzone calibration

Choose **Auto Calibrate → Controller Deadzones → Calibrate** to measure drift and range on both sticks and calibrate both triggers, with a live view of each. Run it before the sensitivity calibration: the saved profile is used for aiming and movement in Play and in the sensitivity trials. See [the deadzone guide](docs/deadzone-calibration.md).

- **✏️ Customizable**: Libre Aim is open source, and offers a lot of customization settings.
- **🕊️ Lightweight**: This is a training tool, it doesn't need fancy graphics, but it needs to run on low-end machines, give a high ammount of fps, and have minimal input lag.

<img width="600px" src="https://img.itch.zone/aW1nLzIzMjE0Nzc5LnBuZw==/original/dkbj1N.png" alt="Create and train on custom scenarios">

<img width="600px" src="https://img.itch.zone/aW1nLzIzMjE0ODE5LnBuZw==/original/HlNVHz.png" alt="Create custom crosshairs">

<img width="600px" src="https://img.itch.zone/aW1nLzIzMjE0OTE0LnBuZw==/original/4SlX%2Bb.png" alt="Change the world appearance">

<img width="600px" src="https://img.itch.zone/aW1nLzIzMjE0ODE0LnBuZw==/original/u1RGKM.png" alt="Track your progress">

Download link:

<a href="https://antimundo.itch.io/libreaim">
    <img width="300px" src="https://static.itch.io/images/badge-color.svg" alt="Download from itchio">
</a>

## Libre software
Libre Aim is libre software licensed under the GPLv3 license.

You can contribute to the project, we have a [Discord community](https://discord.com/invite/u2Hm8sMagF)!

![Screenshot](https://img.itch.zone/aW1nLzIzMjE0ODY2LnBuZw==/original/e6jA3U.png)
