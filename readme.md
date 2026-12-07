![LibreAim logo](https://img.itch.zone/aW1nLzIzMjE0NzcwLnBuZw==/original/12jgj0.png)

A free and open source FPS aim trainer, made with Godot 4.

## Controller sensitivity calibration

Open `project.godot` in Godot 4.7 and run the project. Choose **Auto Calibrate → Controller Sensitivity → Calibrate** to adjust controller speed manually or run the initial benchmark. Calibration compares three speeds, validates a candidate on fresh targets, and saves it only when you select **Apply recommendation**. A controller is required for the benchmark.

See [the calibration guide](docs/sensitivity-calibration.md) for the selection rules, limitations, and test instructions.

Targets are two spheres, a small **critical** sphere inside a larger **general** sphere; both count as hits, and the end screen and sensitivity results show them as separate scores. See [hit areas](docs/hit-zones.md).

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
