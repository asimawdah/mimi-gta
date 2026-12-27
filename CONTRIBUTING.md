# Contributing

Thanks for looking at Liberty Blocks. Bug reports and small patches are welcome.

## Setup

1. Install Godot 4.8.
2. Open this folder as a project.
3. Run the main scene and confirm the city loads.

## Before you open a pull request

- Keep gameplay changes in the existing scripts unless a new file is clearly needed.
- Leave `.uid` files in place when you add or rename scripts and shaders.
- Do not commit `.godot/`, export builds, or local editor settings.
- Run the headless check:

```bash
godot --headless --path . -s res://tests/self_check.gd
```

Describe what changed and how you tested it.

## License

By contributing, you agree that your changes are released under the MIT License.
