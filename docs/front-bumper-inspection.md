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
