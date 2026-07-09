# Orchard Noir

Orchard Noir is an original native macOS open-city action game built with AppKit and SpriteKit. Explore an after-dark coastal city on foot or behind the wheel, take street jobs, and stay ahead of an escalating police response.

## Features

- A large, procedurally drawn neon-noir city with roads, blocks, parks, traffic, and pedestrians
- Seamless on-foot movement and driveable vehicles with distinct handling
- Mouse-directed combat, ammunition, reloading, health, and pickups
- A mission loop with objectives, rewards, and contextual interactions
- A wanted system that escalates from patrol attention to an active police pursuit
- A responsive camera, minimap, HUD, pause state, and original vector-style visuals
- A lightweight native macOS build with no game engine or external assets required

## Controls

| Input | Action |
| --- | --- |
| `W` `A` `S` `D` | Move on foot / steer and accelerate while driving |
| Mouse | Aim |
| Left mouse button | Fire |
| `E` | Enter or exit a nearby vehicle |
| `F` | Start a mission or interact with the current objective |
| `Shift` | Sprint on foot / handbrake while driving |
| `R` | Reload |
| `Esc` | Pause or resume |

## Build and run

Orchard Noir requires macOS 14 or newer and the Xcode Command Line Tools.

Build the executable:

```sh
make build
```

Build and run it directly:

```sh
make run
```

Create a standard app bundle at `.build/Orchard Noir.app`:

```sh
make package
```

Create the bundle and open it as a normal Mac app:

```sh
make app
```

Remove generated build products:

```sh
make clean
```

## Originality

Orchard Noir is an independent, original game prototype. It is not affiliated with or endorsed by Rockstar Games or Take-Two Interactive, and it does not reproduce Grand Theft Auto V's characters, story, map, dialogue, artwork, audio, branding, or other protected content. The game's code, setting, missions, visual language, and procedurally drawn assets are original to this project.
