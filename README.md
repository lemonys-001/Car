# FlexDrive

FlexDrive is a native Godot 4.3 driving game under development. The scene uses a C++ GDExtension wrapping the repository's node-and-beam solver. Four separate wheel masses are spring-connected to the deformable frame; tire forces, gravity and collision contacts move the nodes used to draw the chassis. The current arena has a wall, obstacles and a ramp; three selectable vehicles differ in dimensions, mass, spring tuning and power. This is early gameplay, not the complete simulator originally requested.

## Run from source

Requires Godot **4.3 stable**, Python 3, SCons, a C++17 toolchain, and the `godot-4.3-stable` tag of [godot-cpp](https://github.com/godotengine/godot-cpp). With the checkout beside this repository:

```sh
cd native
scons -j4 godot_cpp=../../godot-cpp platform=linux target=template_debug build_profile=build_profile.json disable_exceptions=no
cd ..
godot --path game --editor --import --quit
godot --path game
```

Use `platform=windows` on Windows (MSVC or MinGW), or `platform=android arch=arm64` with the Android SDK/NDK and `ANDROID_HOME` configured. Build both `target=template_debug` and `target=template_release` as needed by the editor and export. Android and Windows export presets are included. Godot needs its matching export templates, and Android export additionally requires a configured Java 17 and Android SDK. The GitHub Actions workflow `.github/workflows/native-builds.yml` describes the build and export steps; it has not been run in this environment.

Controls: **W/S** accelerate/reverse, **A/D** steer, **Space** brake, **R** reset/repair, **I** damage inspection (arrow keys orbit), **Esc** pause. The game also reads a connected gamepad, and offers touch controls and reset on Android. The quality menu changes both physics rate and shadows.

## LAN

Host with **HOST LAN**. Other players on the same network use **DISCOVER LAN** then **JOIN LAN**, or enter the host's IPv4 address and join manually. The host runs simulation and replicates vehicle nodes to clients; steering and throttle are sent to the host. Allow inbound UDP **24844** (game) and **24845** (discovery) on the host's firewall. Some networks isolate clients or block broadcast; use a normal private LAN and manual IP where broadcast is unavailable. Android's export preset requests network permissions. LAN gameplay and discovery have not yet been tested on the target platforms.

## Tests and limitations

`make test` exercises the C++ spring solver and vehicle dynamics, including acceleration, braking, steering, reverse, crash damage, repair, selectable vehicles and ramp contact. After building the debug extension and importing the project, `godot --headless --path game --script res://tests/smoke.gd` checks the simulation and scene startup. The Linux native extension compiled in the development sandbox; the scene and smoke test require a Godot executable. No Windows or Android builds or physical-device tests have been completed here.

Not yet implemented: map selection, drivetrain/transmission, cockpit/free cameras, detailed models, sound, detachable panels, complete settings, installer, input prediction/rollback, reconnect, and production-quality collision/traction. Vehicle-to-vehicle contacts are simplified node spheres. Network data and controls have not been validated against hostile peers. Physics, visual quality, performance, multiplayer behavior and exported packages require further testing and tuning; do not treat this as a completed release.

## Sedan source art

The playable sedan uses a CC-BY model; its source credit and license are in `game/assets/SEDAN_ATTRIBUTION.txt` and `game/assets/SEDAN_LICENSE.txt`. Its mesh is driven by simulated frame and front/rear crush nodes; the vehicle simulation and deformation remain experimental.
