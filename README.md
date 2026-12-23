# FlexDrive

FlexDrive is a native Godot 4.3 driving game under development. The scene uses a C++ GDExtension wrapping the repository's node-and-beam solver. Four separate wheel masses are spring-connected to the deformable frame; damped force-based suspension guides maintain their local attachments, and tire forces, gravity and collision contacts move the nodes used to draw the chassis. A raised landing supports the end of the test ramp. The current arena has a wall, obstacles and a ramp; three vehicles have different visual models and physics variants with different dimensions, mass, structural stiffness and motor force. This is early gameplay, not the complete simulator originally requested.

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

Controls: **W/S** accelerate/reverse, **A/D** steer, **Space** service brake, **Shift** rear handbrake, **R** reset/repair, **I** damage inspection (arrow keys orbit), **Esc** pause. The game also reads a connected gamepad, and offers touch controls and reset on Android. The quality menu changes both physics rate and shadows.

## LAN

Host with **HOST LAN**. Other players on the same network use **DISCOVER LAN** then **JOIN LAN**, or enter the host's IPv4 address and join manually. The host runs simulation and replicates vehicle nodes to clients; steering and throttle are sent to the host. Allow inbound UDP **24844** (game) and **24845** (discovery) on the host's firewall. Some networks isolate clients or block broadcast; use a normal private LAN and manual IP where broadcast is unavailable. Android's export preset requests network permissions. Automated LAN checks run in CI; cross-platform gameplay on physical devices has not been verified.

## Tests and limitations

`make test` exercises the native solver, steering in both directions, damage, repair and stability. The CI workflow imports the actual Godot project, runs headless scene, multitouch, orbit and LAN tests, then exercises the imported sedan under a graphical renderer and produces Windows and Android builds. Physical Android testing remains outstanding.

The original CC-BY sedan and attribution are in `art/sedan/`. The sport coupe and pickup are separate CC0 low-poly models from Kayque Rotondo (see `art/rally/ATTRIBUTION.md`). On structural damage eight frame nodes and eight separately simulated front/rear crush nodes drive the original mesh vertices using a piecewise trilinear deformation field. Source materials and UVs are retained; normals and tangents use the deformation Jacobian. Four source wheels are separated and follow the simulated suspension masses. Repair restores the original mesh. Front and rear impacts deform their respective crush zones; side impacts are still limited by the coarse passenger-frame nodes. This is not a detailed panel, fracture or detachable-parts simulation; performance on mobile devices has not been measured.

The menu and garage offer a rotatable preview and three selectable models. The coupe and pickup are stylized low-poly assets, not yet comparable in detail to the sedan; tire dimensions and suspension tuning still need model-specific work. The requested detailed FlexDrive Valley map and the complete selector/HUD overhaul are **not yet implemented**. The existing maps remain prototypes. LAN uses host-authoritative simulation and is automatically tested locally; cross-platform and physical-device multiplayer require verification. See the Actions artifacts for the builds and software-rendered screenshots.

## Tire and attachment work in progress

The native tire path uses a wheel angular-speed approximation, slip ratio and slip angle, a load estimate and a shared friction-circle cap. The prototype arena selects asphalt on its visible crossed roads, concrete on the ramp, and grass elsewhere; the off-road terrain is grass. Coefficients for wet asphalt, dirt, gravel, sand and ice exist in the tire model but no current map exposes those surfaces. They are not validated as real-world tire data. ABS is an optional simplified service-brake intervention; in LAN it is controlled by the host. Shift (or gamepad B) applies the rear handbrake; a dedicated mobile handbrake control is not yet available.

Front and rear crush-zone attachment-beam failure counts and one-shot native fracture events are exposed for diagnostics. Each event reports the beam and its endpoint positions and velocities at the actual failure substep; repair clears pending events. The events are not yet mapped to component meshes or synchronized as debris, and **physical detachable parts and debris are not implemented**. The city maps, expanded audio system, surface-specific audio, and physical Android testing remain outstanding. Native tests cover the force cap, surface coefficients, dry-road/grass acceleration, braking, handbrake slip, localized beam failures and existing stability regressions; they are not a substitute for full vehicle-dynamics validation.

Arena camera colliders also expose a dedicated layer for independent rigid bodies; the off-road heightfield has a static triangle collider matching its rendered tessellation. These are debris-collision prerequisites, not vehicle collision or a claim of detachable parts. See `docs/front-bumper-inspection.md` for the asset and structural limitations.

An offline **unreviewed** sedan front-fascia partition is available as
`art/sedan/sedan_fascia_candidate.glb`; run
`python3 scripts/split_sedan_fascia.py` to reproduce it and its triangle manifest.
Integrity tests verify the partition does not add or lose triangles, alter
vertex data or change material references. The selection is only a spatial
proposal, not a reviewed bumper boundary; it is not used in gameplay and does
not implement physical detachment. See `art/sedan/ATTRIBUTION.md` for licensing.
