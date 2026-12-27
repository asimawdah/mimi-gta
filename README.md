# Liberty Blocks

Liberty Blocks is a compact GTA-style sandbox built with Godot 4.8. You walk a small city, steal cars, run packages between markers, and try to lose the police.

The city, cars, and pedestrians are generated in code. There are no external art or audio assets.

## Requirements

- Godot 4.8 (standard build, not .NET)
- A desktop GPU that can run the Compatibility renderer

## Run

1. Install [Godot 4.8](https://godotengine.org/download).
2. Open this folder in the editor, or start the game from a terminal:

```bash
godot --path .
```

The main scene is `res://main.tscn`.

## Controls

| Action | Keyboard | Gamepad |
| --- | --- | --- |
| Move / drive | WASD or arrow keys | Left stick, right trigger, left trigger |
| Sprint | Shift | Left stick click |
| Jump on foot, handbrake in a car | Space | A |
| Steal or leave a car | F or E | X |
| Look | Mouse | |
| Free or recapture the mouse | Esc | |

## How to play

You start on the center road with $40. Walk into the gold marker to pick up a package, then take it to the green marker for cash.

Stand next to a parked or traffic car and press F or E to steal it. Stealing a car, hitting a pedestrian, or taking a police car raises your wanted level. Police spawn and chase you. Stay away from them until the stars drop.

If police catch you while you are slow, you are busted and lose $80. If your health hits zero, you are wasted and lose $50. Either way you respawn at the start.

## Project layout

```
main.tscn                 Main scene
project.godot             Godot project settings
icon.svg                  Window icon
scripts/game.gd           Game loop, camera, missions, wanted level
scripts/player.gd         On-foot player
scripts/vehicle.gd        Arcade cars, traffic, and police
scripts/pedestrian.gd     Sidewalk pedestrians
scripts/hud.gd            Cash, health, stars, and prompts
scripts/world_builder.gd  City generation
shaders/building.gdshader Building facades and windows
tests/self_check.gd       Headless boot and walk check
```

Keep the `.uid` files next to scripts and shaders. Godot uses them to keep resource references stable.

## Tests

From the project folder:

```bash
godot --headless --path . -s res://tests/self_check.gd
```

A passing run prints `SELF_CHECK_OK` and exits with code 0.

## License

This project is released under the MIT License. See [LICENSE](LICENSE).
