# Front bumper implementation inspection

Inspected the source GLBs and the native/Godot paths at commit `7fac7a9`.

- The sedan's source has 59 mesh nodes. The exterior body is split by
  material (`corolla_e180_body_main_paint.001_0`, `...main_paint_0`,
  `...plastic1_0`, etc.), not by body part. There is no bumper-named node.
  Mesh node-local origins are zero; ancestor transforms are significant.
  Thus selecting an entire material surface would also remove unrelated
  body panels. UVs, normals and material assignments must survive any split.
- The CC0 coupe and pickup have separate `Hood_mesh`, door and light nodes,
  but neither has a bumper node. Each `Body` is a single mesh with 8 and 6
  material primitives, respectively. Their `Body` nodes have identity local
  transforms and vehicle-local origins. On the coupe, topology analysis
  welded body vertices by position and found the front body and the rest of
  the lower body are one connected component (1,278 triangles across Body
  and Housing materials). Picking a disconnected island is not sufficient.
- Native nodes 16–19 form the front crush cross-section. Each is attached to
  frame nodes by three beams. These are nose/crush attachments, **not** a
  separately modelled bumper attachment group. Breaking a subset does not
  establish that a physical bumper constraint has failed.
- The host advances all vehicle simulations and sends node snapshots to LAN
  clients. `take_fractures()` exposes one-shot native beam failures but there
  is no bumper state, debris event, rigid body, or repair synchronization.

A correct implementation needs an explicitly reviewed triangle-level split of
original bumper geometry (including associated materials), bumper-specific
native attachment constraints, and host-authoritative debris state. A loose
bounding-box crop is not assumed to be the bumper: it can include fenders,
lamps or hood triangles and create false seams. The source assets have not been
modified by this inspection.

The current collision follow-up adds a separate rigid-body collision layer to
existing arena shapes and a static triangle collision shape matching the
rendered off-road heightfield. Native vehicles still use the C++ collision
solver. These colliders are a prerequisite for debris, not a detachable-part
implementation, and current maps do not contain buildings.

## Triangle-level candidate

`scripts/split_sedan_fascia.py` now produces a reproducible, original-geometry
front-fascia proposal at `art/sedan/sedan_fascia_candidate.glb` with per-surface
triangle ordinals in the adjacent JSON manifest. It does not modify or replace
`game/assets/sedan.glb`. At-rest geometry is partitioned by index, so the
source vertex streams, material/texture references and parent transforms are
unchanged; the original index stream is split between retained and candidate
nodes. `tests/test_sedan_partition.py` checks triangle counts and identity,
including byte-for-byte source buffers and reproducible output.

The selection is a spatial proposal, not an authored component boundary.
Inspected software-rendered close-ups in `evidence/2109f34-candidate-*.jpg`
show unwanted jagged upper-edge geometry and a corresponding rough boundary on
the remainder. It requires triangle-level editing/review before use as a
bumper. This candidate has no bumper-specific attachments, collision shape,
rigid-body detachment, repair or LAN replication.
