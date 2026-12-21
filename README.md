# FlexDrive

FlexDrive is a native Godot 4.3 driving game under development. The scene uses a C++ GDExtension wrapping the repository's node-and-beam solver. Four separate wheel masses are spring-connected to the deformable frame; damped force-based suspension guides maintain their local attachments, and tire forces, gravity and collision contacts move the nodes used to draw the chassis. A raised landing supports the end of the test ramp. The current arena has a wall, obstacles and a ramp; three selectable physics presets differ in dimensions, mass, spring tuning and power, but all currently use the same sedan appearance. This is early gameplay, not the complete simulator originally requested.

## Run from source

Requires Godot **4.3 stable**, Python 3, SCons, a C++17 toolchain, and the `godot-4.3-stable` tag of [godot-cpp](https://github.com/godotengine/godot-cpp). With the checkout beside this repository:

```sh
cd native
scons -j4 godot_cpp=../../godot-cpp platform=linux target=template_debug build_profile=build_profile.json disable_exceptions=no
cd ..
godot --path game --editor --import --quit
godot --path game
```

Use `platform=windows` on Windows (MSVC or MinGW), or `platform=android arch=arm64` with the Android SDK/NDK and `ANDROID_HOME` configured. Build both `target=template_debug` and `target=template_release` as needed by the editor and export. Android and Windows export presets are included. Godot needs its matching export templates, and Android export additionally requires a configured Java 17 and Android SDK. The GitHub Actions workflow `.github/workflows/native-builds.yml` describes the build and export steps; it produces Windows and Android builds in CI.

Controls: **W/S** accelerate/reverse, **A/D** steer, **Space** brake, **R** reset/repair, **I** damage inspection (arrow keys orbit), **Esc** pause. The game also reads a connected gamepad, and offers touch controls and reset on Android. The quality menu changes both physics rate and shadows.

## LAN

Host with **HOST LAN**. Other players on the same network use **DISCOVER LAN** then **JOIN LAN**, or enter the host's IPv4 address and join manually. The host runs simulation and replicates vehicle nodes to clients; steering and throttle are sent to the host. Allow inbound UDP **24844** (game) and **24845** (discovery) on the host's firewall. Some networks isolate clients or block broadcast; use a normal private LAN and manual IP where broadcast is unavailable. Android's export preset requests network permissions. Automated LAN checks run in CI; cross-platform gameplay on physical devices has not been verified.

## Tests and limitations

`make test` exercises the native solver, steering in both directions, damage, repair and stability. The CI workflow imports the actual Godot project, runs headless scene, multitouch, orbit and LAN tests, then exercises the imported sedan under a graphical renderer and produces Windows and Android builds. Physical Android testing remains outstanding.

The original CC-BY sedan and attribution are in `art/sedan/`. Its detailed body and interior are the sole rendered body for each car. On structural damage eight frame nodes and eight separately simulated front/rear crush nodes drive the original mesh vertices using a piecewise trilinear deformation field. Source materials and UVs are retained; normals and tangents use the deformation Jacobian. Four source wheels are separated and follow the simulated suspension masses. Repair restores the original mesh. Front and rear impacts deform their respective crush zones; side impacts are still limited by the coarse passenger-frame nodes. This is not a detailed panel, fracture or detachable-parts simulation; performance on mobile devices has not been measured.

The new main menu and garage provide navigation and a rotatable 3D sedan preview; the garage currently has only one model and its selectable options are physics tunes, not distinct cars. The requested three distinct vehicles and detailed FlexDrive Valley map are **not yet implemented**. The existing maps remain prototypes. LAN uses host-authoritative simulation and is automatically tested locally; cross-platform and physical-device multiplayer require verification. See the Actions artifacts for the builds and software-rendered screenshots.
