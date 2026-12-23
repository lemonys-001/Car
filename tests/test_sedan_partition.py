"""Exact source/candidate mesh partition checks; requires only Python stdlib."""
import collections
import hashlib
import json
from pathlib import Path
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts'))
from split_sedan_fascia import SOURCE, OUTPUT, MANIFEST, build, load_glb, values


def indices(doc, blob, accessor):
    flat = [x[0] for x in values(doc, blob, accessor)]
    return [tuple(flat[i:i+3]) for i in range(0, len(flat), 3)]


def main():
    source, source_bin = load_glb(SOURCE)
    candidate, candidate_bin = load_glb(OUTPUT)
    report = json.loads(MANIFEST.read_text(encoding='utf-8'))
    assert report['source_sha256'] == hashlib.sha256(SOURCE.read_bytes()).hexdigest()
    assert report['status'].startswith('unreviewed_')
    # Existing vertex buffers, textures, materials and other binary data remain
    # byte-for-byte untouched; only new index buffers are appended.
    assert candidate_bin[:len(source_bin)] == source_bin
    assert candidate['materials'] == source['materials']
    assert candidate.get('images') == source.get('images')
    nodes = {n.get('name'): n for n in source['nodes']}
    new_nodes = {n.get('name'): n for n in candidate['nodes']}
    parents = {child:i for i,n in enumerate(candidate['nodes']) for child in n.get('children', [])}
    for entry in report['surfaces']:
        original_node = nodes[entry['node']]
        remaining_node = new_nodes[entry['node']]
        selected_node = new_nodes[entry['candidate_node']]
        original = source['meshes'][original_node['mesh']]['primitives'][0]
        remaining = candidate['meshes'][remaining_node['mesh']]['primitives'][0]
        selected = candidate['meshes'][selected_node['mesh']]['primitives'][0]
        assert original['attributes'] == remaining['attributes'] == selected['attributes']
        assert original.get('material') == remaining.get('material') == selected.get('material')
        assert {k:v for k,v in original_node.items() if k not in ('mesh', 'name')} == {k:v for k,v in selected_node.items() if k not in ('mesh', 'name', 'extras')}
        assert parents[candidate['nodes'].index(remaining_node)] == parents[candidate['nodes'].index(selected_node)]
        before = indices(source, source_bin, original['indices'])
        kept = indices(candidate, candidate_bin, remaining['indices'])
        extracted = indices(candidate, candidate_bin, selected['indices'])
        expected = [before[i] for i in entry['candidate_triangle_ordinals']]
        assert len(before) == entry['total_triangles']
        assert len(extracted) == entry['candidate_triangles'] > 0
        assert extracted == expected
        assert collections.Counter(before) == collections.Counter(kept) + collections.Counter(extracted)
        assert len(before) == len(kept) + len(extracted)
    assert len(report['surfaces']) == 5
    with tempfile.TemporaryDirectory() as tmp:
        out, manifest = Path(tmp)/'candidate.glb', Path(tmp)/'candidate.json'
        build(SOURCE, out, manifest)
        assert out.read_bytes() == OUTPUT.read_bytes(), 'partition output must be reproducible'
        # Paths differ in this verification run, but triangle membership does not.
        generated = json.loads(manifest.read_text(encoding='utf-8'))
        assert generated['surfaces'] == report['surfaces']
    print('Sedan candidate integrity: materials, transforms, vertices, triangle partition and reproducibility passed')

if __name__ == '__main__':
    main()
