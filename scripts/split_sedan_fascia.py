#!/usr/bin/env python3
"""Create a review candidate by partitioning original sedan triangles.

This is deliberately NOT a final bumper selection. The front fascia is welded
into the body; a conservative spatial proposal gives an artist a starting point
for a reviewed semantic selection. Nothing is removed from the combined model
and no new geometry or replacement material is invented. The output contains
both the retained body and separate candidate nodes in their original hierarchy.
"""
import argparse
import copy
import hashlib
import json
import struct
from pathlib import Path

SOURCE = Path('art/sedan/sedan_source.glb')
OUTPUT = Path('art/sedan/sedan_fascia_candidate.glb')
MANIFEST = Path('art/sedan/sedan_fascia_candidate.json')
BODY_PREFIX = 'corolla_e180_body_'
IDENTITY = [float(row == col) for col in range(4) for row in range(4)]


def load_glb(path):
    data = path.read_bytes()
    magic, version, length = struct.unpack_from('<4sII', data)
    if magic != b'glTF' or version != 2 or length != len(data):
        raise ValueError('Expected a complete glTF 2 binary file')
    n, kind = struct.unpack_from('<I4s', data, 12)
    if kind != b'JSON':
        raise ValueError('Missing glTF JSON chunk')
    document = json.loads(data[20:20+n])
    offset = 20+n
    count, kind = struct.unpack_from('<I4s', data, offset)
    if kind != b'BIN\0' or offset+8+count != len(data):
        raise ValueError('Expected exactly one embedded binary chunk')
    return document, bytearray(data[offset+8:])


def values(document, blob, index):
    accessor = document['accessors'][index]
    if accessor.get('sparse') or 'bufferView' not in accessor:
        raise ValueError('Sparse/missing accessors are not supported')
    view = document['bufferViews'][accessor['bufferView']]
    if view['buffer'] != 0:
        raise ValueError('External buffers are not supported')
    code = {5121:'B', 5123:'H', 5125:'I', 5126:'f'}[accessor['componentType']]
    width = {'SCALAR':1, 'VEC3':3}[accessor['type']]
    fmt = '<'+code*width
    size = struct.calcsize(fmt)
    base = view.get('byteOffset', 0)+accessor.get('byteOffset', 0)
    stride = view.get('byteStride', size)
    return [struct.unpack_from(fmt, blob, base+i*stride) for i in range(accessor['count'])]


def multiply(a, b):
    return [sum(a[r+k*4]*b[k+c*4] for k in range(4)) for c in range(4) for r in range(4)]


def node_world_matrix(doc, index, parents):
    chain = []
    while True:
        node = doc['nodes'][index]
        if any(key in node for key in ('translation', 'rotation', 'scale')):
            raise ValueError('Expected matrix-only transforms in the sedan body hierarchy')
        chain.append(node.get('matrix', IDENTITY))
        if index not in parents:
            break
        index = parents[index]
    matrix = IDENTITY
    for element in reversed(chain):
        matrix = multiply(matrix, element)
    return matrix


def xform(matrix, point):
    v = (*point, 1.0)
    return tuple(sum(matrix[r+c*4]*v[c] for c in range(4)) for r in range(3))


def append_indices(doc, blob, indices):
    while len(blob) % 4:
        blob.append(0)
    offset = len(blob)
    blob.extend(struct.pack('<'+'I'*len(indices), *indices))
    view_id = len(doc['bufferViews'])
    doc['bufferViews'].append({'buffer':0, 'byteOffset':offset, 'byteLength':len(indices)*4, 'target':34963})
    accessor_id = len(doc['accessors'])
    doc['accessors'].append({'bufferView':view_id, 'componentType':5125, 'count':len(indices), 'type':'SCALAR'})
    return accessor_id


def build(source=SOURCE, output=OUTPUT, manifest_path=MANIFEST):
    doc, blob = load_glb(source)
    nodes = doc['nodes']
    parents = {child: i for i, node in enumerate(nodes) for child in node.get('children', [])}
    records = []
    for node_id, node in list(enumerate(nodes)):
        name = node.get('name', '')
        if not name.startswith(BODY_PREFIX) or 'mesh' not in node:
            continue
        mesh = doc['meshes'][node['mesh']]
        if len(mesh['primitives']) != 1 or node_id not in parents:
            raise ValueError('Unexpected sedan body mesh structure: '+name)
        primitive = mesh['primitives'][0]
        if primitive.get('mode', 4) != 4 or 'indices' not in primitive:
            raise ValueError('Expected indexed triangle mesh: '+name)
        vertices = values(doc, blob, primitive['attributes']['POSITION'])
        indices = [x[0] for x in values(doc, blob, primitive['indices'])]
        matrix = node_world_matrix(doc, node_id, parents)
        positions = [xform(matrix, vertex) for vertex in vertices]
        chosen, retained, ordinals = [], [], []
        for i in range(0, len(indices), 3):
            triangle = indices[i:i+3]
            center = tuple(sum(positions[j][axis] for j in triangle)/3 for axis in range(3))
            # Proposal only: front lower fascia. It is not a reviewed bumper
            # boundary and may include fender or grille faces.
            target = chosen if center[2] >= 1.68 and 0.18 <= center[1] <= 0.78 else retained
            target.extend(triangle)
            if target is chosen:
                ordinals.append(i//3)
        if not chosen or not retained:
            continue
        original_indices = primitive['indices']
        selected_primitive = copy.deepcopy(primitive)
        primitive['indices'] = append_indices(doc, blob, retained)
        selected_primitive['indices'] = append_indices(doc, blob, chosen)
        new_mesh = len(doc['meshes'])
        doc['meshes'].append({'name':'UNREVIEWED_FASCIA_'+name, 'primitives':[selected_primitive]})
        new_node = copy.deepcopy(node)
        new_node['name'] = 'UNREVIEWED_FASCIA_'+name
        new_node['mesh'] = new_mesh
        new_node['extras'] = {'selection_status':'candidate_not_reviewed'}
        new_id = len(nodes)
        nodes.append(new_node)
        nodes[parents[node_id]]['children'].append(new_id)
        records.append({'node':name, 'source_indices':original_indices, 'candidate_node':new_node['name'],
                        'total_triangles':len(indices)//3, 'candidate_triangles':len(chosen)//3,
                        'candidate_triangle_ordinals':ordinals})
    if not records:
        raise ValueError('No source triangles selected; refusing to write an empty candidate')
    doc['buffers'][0]['byteLength'] = len(blob)
    encoded = json.dumps(doc, separators=(',', ':'), ensure_ascii=False).encode('utf-8')
    encoded += b' '*((-len(encoded)) % 4)
    blob.extend(b'\0'*((-len(blob)) % 4))
    total = 12+8+len(encoded)+8+len(blob)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(struct.pack('<4sII', b'glTF', 2, total)+struct.pack('<I4s', len(encoded), b'JSON')+encoded+struct.pack('<I4s', len(blob), b'BIN\0')+blob)
    report = {'source':str(source), 'source_sha256':hashlib.sha256(source.read_bytes()).hexdigest(),
              'output':str(output), 'status':'unreviewed_front_fascia_candidate_not_a_final_bumper',
              'rule':'triangle centroid in vehicle-local z >= 1.68m and 0.18m <= y <= 0.78m on body materials',
              'surfaces':records}
    manifest_path.write_text(json.dumps(report, indent=2)+'\n', encoding='utf-8')
    print('Created', output, 'from', len(records), 'body material surfaces;',
          sum(x['candidate_triangles'] for x in records), 'candidate triangles')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=SOURCE)
    parser.add_argument('--output', type=Path, default=OUTPUT)
    parser.add_argument('--manifest', type=Path, default=MANIFEST)
    options = parser.parse_args()
    build(options.source, options.output, options.manifest)
