# Sedan source model

This work is based on [2014 Toyota Corolla E180 EU (with interior)](https://sketchfab.com/3d-models/2014-toyota-corolla-e180-eu-with-interior-36f95efb0585464cae43a25a3b3392e8) by [Armored Wave](https://sketchfab.com/armoredwave), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

Source copy: [bazilinskyy/coupled-sim](https://github.com/bazilinskyy/coupled-sim/tree/master/Assets/ThirdParty/Vehicles/ToyotaCorolla). The file is unmodified. Attribution applies to the model and textures; the license does not grant rights to any trademarks. No affiliation with the vehicle manufacturer is implied.

The unmodified model is included in the Godot project as `game/assets/sedan.glb`. Its meshes are transformed and the combined wheel meshes split for independent simulation-driven wheels. The body surfaces use a trilinear vertex mapping driven by eight structural frame nodes and eight independently simulated front/rear crush nodes once damage occurs. Original UVs and materials are retained, with normals and tangents transformed by the deformation Jacobian. Side deformation remains a coarse frame-driven approximation; this is not a detailed panel or fracture simulation.

`sedan_fascia_candidate.glb` is a **modified, unreviewed candidate**, generated
from the source by `python3 scripts/split_sedan_fascia.py`. Its selected triangle
ordinals are listed in `sedan_fascia_candidate.json`. It partitions existing
triangles into separate nodes while retaining their original vertex attributes,
materials, hierarchy transforms and embedded textures. The candidate is based
on a spatial rule and may contain fender or grille faces; it is not yet a
verified bumper and is not used by gameplay. Original author attribution and
CC BY 4.0 terms above apply to this derivative.
