# FlexDrive

FlexDrive is an experimental native Godot 4.3 driving game using the repository's C++ node-and-beam solver. The playable sedan uses an attributed CC-BY 3D model. Its body vertices follow a simulated eight-node frame and independent front/rear crush structures; its four wheels follow separate simulated suspension nodes. Damage persists until reset. The impact model is an early approximation, not a BeamNG-level simulation.

## Run from source

Requires Godot **4.3 stable**, Python 3, SCons, a C++17 toolchain, and the `godot-4.3-stable` tag of [godot-cpp](https://github.com/godotengine/godot-cpp). With the checkout beside this repository:

```sh
cd native
scons -j4 godot_cpp=../../godot-cpp platform=linux target=template_debug build_profile=build_profile.json disable_exceptions=no
cd ..
godot --path game --editor --import --quit
godot --path game
```

Use `platform=windows` on Windows (MSVC or MinGW), or `platform=android arch=arm64` with the Android SDK/NDK and `ANDROID_HOME` configured. Build both `target=template_debug` and `target=template_release` as needed. Matching Godot export templates, and for Android Java 17 and the Android SDK, are required. `.github/workflows/native-builds.yml` builds and exports Windows and Android packages and runs Godot tests.

Controls: **W/S** accelerate/reverse, **A/D** steer, **Space** brake, **R** reset/repair, **C** cockpit/chase camera, **H** headlights, **I** damage inspection (arrow keys orbit), **Esc** pause. Gamepad and Android touch controls are available. The quality menu changes physics rate and shadows.

## LAN

Host with **HOST LAN**. Other players on the same network use **DISCOVER LAN** then **JOIN LAN**, or enter the host's IPv4 address and join manually. The host runs simulation and replicates vehicle nodes to clients. Allow inbound UDP **24844** (game) and **24845** (discovery) on the host's firewall. Some networks isolate clients or block broadcast; use a private LAN and manual IP where broadcast is unavailable. The Android export requests network permissions.

## Tests and limitations

`make test` checks the C++ solver, rigidity, ride height, driving, front/rear/side impacts, breakage and repair. After building the debug extension and importing the project, `godot --headless --path game --script res://tests/smoke.gd` checks scene startup and gameplay. CI runs a three-process local LAN test and a graphical driving/crash/repair test using software OpenGL, saving screenshots as an artifact. Windows and Android packages are exported in CI but have not been tested on physical devices.

The deformation is a coarse node-driven approximation: it is not a detailed sheet-metal or glass simulation. Individual doors, bumpers and glass do not detach or fracture; suspension and tire damage, roof impacts, and side crumpling are limited. The lamp model disables the front lights under sufficient measured front crush, but does not simulate glass fracture. The collision environment, traction, drivetrain and vehicle-to-vehicle contacts are simplified. Multiplayer has not been tested across physical devices or against hostile peers. Do not treat the project as a finished simulator.

## Sedan attribution

The sedan's source credit and license are in `game/assets/SEDAN_ATTRIBUTION.txt` and `game/assets/SEDAN_LICENSE.txt` and included in exports. The source mesh and textures are based on the CC-BY 4.0 work by Armored Wave linked in the attribution file. No affiliation with the vehicle manufacturer is implied.
