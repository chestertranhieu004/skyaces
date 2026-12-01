"""Chuyển gói chunks bản đồ chiến trường sang dạng nhẹ cho Godot.
Đầu vào: thư mục có manifest.json, chunks/, assets/.
Đầu ra (thư mục out):
  terrain/chunk_X_Z.glb, terrain/chunk_X_Z_lod1.glb  - chỉ địa hình + nước
  props/<Asset>.glb                                   - mô hình vật thể (chép nguyên)
  instances.bin   float32 x,y,z,yaw,scale cho mọi vật thể (toạ độ địa phương của ô)
  heights.bin     float32 lưới độ cao 4 m, (N x N), hàng theo z
  battlefield.json
"""
import json, struct, sys, os, shutil, math
import numpy as np

src, out = sys.argv[1], sys.argv[2]
os.makedirs(out + '/terrain', exist_ok=True); os.makedirs(out + '/props', exist_ok=True)

def read_glb(p):
    b = open(p, 'rb').read()
    jl = struct.unpack('<I', b[12:16])[0]
    J = json.loads(b[20:20 + jl])
    off = 20 + jl
    bl = struct.unpack('<I', b[off:off + 4])[0]
    return J, b[off + 8:off + 8 + bl]

def write_glb(p, J, bin_):
    js = json.dumps(J, separators=(',', ':')).encode()
    js += b' ' * ((4 - len(js) % 4) % 4)
    bin_ += b'\0' * ((4 - len(bin_) % 4) % 4)
    total = 12 + 8 + len(js) + 8 + len(bin_)
    with open(p, 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, total))
        f.write(struct.pack('<II', len(js), 0x4E4F534A)); f.write(js)
        f.write(struct.pack('<II', len(bin_), 0x004E4942)); f.write(bin_)

def subset(J, bin_, keep_nodes):
    """Giữ các nút có tên trong keep_nodes (mesh + accessor + bufferView liên quan)."""
    nodes = [n for n in J['nodes'] if n.get('name') in keep_nodes]
    mesh_map, acc_map, bv_map = {}, {}, {}
    meshes, accessors, bviews = [], [], []
    data = bytearray()
    def bv(i):
        if i not in bv_map:
            v = dict(J['bufferViews'][i]); s = v.get('byteOffset', 0)
            chunk = bin_[s:s + v['byteLength']]
            while len(data) % 4: data.append(0)
            v['byteOffset'] = len(data); v['buffer'] = 0; data.extend(chunk)
            bv_map[i] = len(bviews); bviews.append(v)
        return bv_map[i]
    def acc(i):
        if i not in acc_map:
            a = dict(J['accessors'][i]); a['bufferView'] = bv(a['bufferView'])
            acc_map[i] = len(accessors); accessors.append(a)
        return acc_map[i]
    out_nodes = []
    for n in nodes:
        n = dict(n)
        if 'mesh' in n:
            mi = n['mesh']
            if mi not in mesh_map:
                m = json.loads(json.dumps(J['meshes'][mi]))
                for pr in m['primitives']:
                    pr['attributes'] = {k: acc(v) for k, v in pr['attributes'].items()}
                    if 'indices' in pr: pr['indices'] = acc(pr['indices'])
                mesh_map[mi] = len(meshes); meshes.append(m)
            n['mesh'] = mesh_map[mi]
        out_nodes.append(n)
    K = {'asset': J['asset'], 'scene': 0, 'scenes': [{'nodes': list(range(len(out_nodes)))}],
         'nodes': out_nodes, 'meshes': meshes, 'accessors': accessors, 'bufferViews': bviews,
         'buffers': [{'byteLength': len(data)}], 'materials': J.get('materials', [])}
    if 'samplers' in J: K['samplers'] = J['samplers']
    return K, bytes(data)

def positions(J, bin_, mesh_i):
    pr = J['meshes'][mesh_i]['primitives'][0]
    a = J['accessors'][pr['attributes']['POSITION']]; v = J['bufferViews'][a['bufferView']]
    s = v.get('byteOffset', 0) + a.get('byteOffset', 0)
    stride = v.get('byteStride', 12)
    raw = np.frombuffer(bin_, dtype=np.uint8, count=stride * a['count'], offset=s).reshape(a['count'], stride)
    return raw[:, :12].copy().view('<f4').reshape(-1, 3)

M = json.load(open(src + '/manifest.json'))
CH = M['chunk_size']; NCX, NCZ = M['grid']; WX, WZ = M['world_min']
STEP = 4.0
NX = int(NCX * CH / STEP) + 1; NZ = int(NCZ * CH / STEP) + 1
H = np.full((NZ, NX), -1e9, np.float32)
floats = []
chunks = []
assets = set()
for c in M['chunks']:
    name = c['name']; ox, oy, oz = c['origin']
    for suffix in ('', '_lod1'):
        J, b = read_glb(f'{src}/chunks/{name}{suffix}.glb')
        keep = {'Terrain', 'Water'}
        K, kb = subset(J, b, keep)
        write_glb(f'{out}/terrain/{name}{suffix}.glb', K, kb)
        if suffix == '':
            ti = next(n['mesh'] for n in J['nodes'] if n.get('name') == 'Terrain')
            P = positions(J, b, ti)
            gx = np.rint((P[:, 0] + ox - WX) / STEP).astype(int); gz = np.rint((P[:, 2] + oz - WZ) / STEP).astype(int)
            ok = (gx >= 0) & (gx < NX) & (gz >= 0) & (gz < NZ)
            np.maximum.at(H, (gz[ok], gx[ok]), P[ok, 1] + oy)
            items = {}
            for n in J['nodes']:
                nm = n.get('name', '')
                if '.' not in nm: continue
                a = nm.split('.')[0]; assets.add(a)
                m = n.get('matrix')
                if m is None:
                    t = n.get('translation', [0, 0, 0]); x, y, z = t; yaw = 0.0; s = 1.0
                else:
                    x, y, z = m[12], m[13], m[14]
                    s = math.hypot(m[0], m[2]); yaw = math.atan2(-m[2], m[0])
                items.setdefault(a, []).append((x, y, z, yaw, s))
            entry = {'name': name, 'origin': [ox, oy, oz], 'items': {}}
            for a, lst in sorted(items.items()):
                entry['items'][a] = [len(floats) // 5, len(lst)]
                for it in lst: floats.extend(it)
            chunks.append(entry)
assert (H > -1e8).all(), 'lưới độ cao thiếu điểm'
np.asarray(floats, '<f4').tofile(out + '/instances.bin')
H.astype('<f4').tofile(out + '/heights.bin')
for a in sorted(os.listdir(src + '/assets')):
    shutil.copy(f'{src}/assets/{a}', f'{out}/props/{a}')
lodmap = {}
for a in assets:
    if a.startswith(('Spruce', 'Pine')): lodmap[a] = 'LOD_Conifer'
    elif a.startswith('Birch'): lodmap[a] = 'LOD_Birch'
    elif a.startswith('Oak'): lodmap[a] = 'LOD_Broad'
small = ['Grass', 'Reed', 'Bush_A', 'Bush_B', 'Stump', 'FallenLog', 'Sandbags', 'BarbedWire', 'Hedgehog', 'DeadTree']
meta = {'chunk_size': CH, 'grid': [NCX, NCZ], 'world_min': [WX, WZ], 'height_step': STEP,
        'height_size': [NX, NZ], 'chunks': chunks, 'lod': lodmap, 'small': small,
        'smoke': M.get('smoke', []), 'instances': len(floats) // 5}
json.dump(meta, open(out + '/battlefield.json', 'w'), indent=1, ensure_ascii=False)
print('instances', len(floats) // 5, 'assets', sorted(assets))
print('height range', float(H.min()), float(H.max()), H.shape)
