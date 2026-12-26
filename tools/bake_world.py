#!/usr/bin/env python3
"""Bake OpenStreetMap + GSI elevation data into assets/world.bin (see src/world_data.odin for the reader).

usage: bake_world.py <geo-dir> <out.bin>
geo-dir holds rail.json, city.json (Overpass) and dem/ (GSI dem5a_png z15, dem_png z14 tiles).
"""
import json, math, sys, struct, zlib, heapq, collections
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage, sparse
from scipy.sparse.linalg import spsolve
from scipy.spatial import cKDTree

GEO, OUT = sys.argv[1], sys.argv[2]
LAT0, LON0 = 35.3165, 139.5165
MX = 111319.49 * math.cos(math.radians(LAT0)); MY = 110946.0
X0, X1, Z0, Z1 = -3800.0, 3700.0, -2750.0, 2500.0     # metres, x east, z south

def P(lat, lon): return ((lon - LON0) * MX, -(lat - LAT0) * MY)
def G(e): return [P(p['lat'], p['lon']) for p in e['geometry'] if p]

rail = json.load(open(f'{GEO}/rail.json'))['elements']
city = json.load(open(f'{GEO}/city.json'))['elements']

# ---------------------------------------------------------------- track graph
def key(p): return (round(p[0], 2), round(p[1], 2))
adj = collections.defaultdict(dict)
for e in rail:
    t = e.get('tags', {})
    if e['type'] == 'way' and t.get('name', '江ノ島電鉄') == '江ノ島電鉄' and t.get('railway') == 'light_rail':
        g = [key(p) for p in G(e)]
        kind = 2 if 'tunnel' in t else 3 if t.get('bridge') == 'viaduct' else 1 if 'bridge' in t else 0
        for a, b in zip(g, g[1:]):
            if a != b: adj[a][b] = adj[b][a] = (math.dist(a, b), kind)
STN = [('藤沢','Fujisawa'),('石上','Ishigami'),('柳小路','Yanagikoji'),('鵠沼','Kugenuma'),('湘南海岸公園','Shonankaigankoen'),
       ('江ノ島','Enoshima'),('腰越','Koshigoe'),('鎌倉高校前','Kamakurakokomae'),('七里ヶ浜','Shichirigahama'),('稲村ヶ崎','Inamuragasaki'),
       ('極楽寺','Gokurakuji'),('長谷','Hase'),('由比ヶ浜','Yuigahama'),('和田塚','Wadazuka'),('鎌倉','Kamakura')]
nodes = list(adj); NT = cKDTree(nodes)
def dijkstra(src, dst, ban=frozenset()):
    D = {src: 0}; prev = {}; q = [(0, src)]
    while q:
        d, u = heapq.heappop(q)
        if u == dst: break
        if d > D[u]: continue
        for v, (w, _) in adj[u].items():
            if frozenset((u, v)) in ban: continue
            # forbid reversing at switches
            if u in prev:
                a = (u[0]-prev[u][0], u[1]-prev[u][1]); b = (v[0]-u[0], v[1]-u[1])
                if a[0]*b[0]+a[1]*b[1] < 0: continue
            if d + w < D.get(v, 1e18): D[v] = d + w; prev[v] = u; heapq.heappush(q, (d + w, v))
    if dst not in D: return None
    r = [dst]
    while r[-1] != src: r.append(prev[r[-1]])
    return r[::-1]
ends = [n for n in nodes if len(adj[n]) == 1]
fj, km = P(35.33750, 139.48722), P(35.3192, 139.5502)
src = min(ends, key=lambda n: math.dist(n, fj)); 
kends = [n for n in ends if math.dist(n, km) < 200]
print('ends', [(tuple(map(int, n))) for n in ends], 'src', src, 'kamakura', kends)
base = min((p for p in (dijkstra(src, k) for k in kends) if p), key=lambda p: sum(math.dist(a, b) for a, b in zip(p, p[1:])))
print('main length', sum(math.dist(a, b) for a, b in zip(base, base[1:])))
# loops: at each loop pick left / right alternatives
bi = {n: i for i, n in enumerate(base)}
alts = []
seen = set()
for i, n in enumerate(base):
    for v in adj[n]:
        if v in bi or (n, v) in seen: continue
        path = [n, v]; ok = True
        while path[-1] not in bi:
            nx = [w for w in adj[path[-1]] if w != path[-2]]
            if not nx: ok = False; break
            a = (path[-1][0]-path[-2][0], path[-1][1]-path[-2][1])
            path.append(max(nx, key=lambda w: (a[0]*(w[0]-path[-1][0])+a[1]*(w[1]-path[-1][1]))/math.dist(w, path[-1])))
            if len(path) > 200: ok = False; break
        seen.add((path[-1], path[-2])); seen.add((n, v))
        alts.append((i, bi[path[-1]] if ok else -1, path))
sidings, loops = [], []
for i, j, p in alts:
    L = sum(math.dist(a, b) for a, b in zip(p, p[1:]))
    if j > i: loops.append((i, j, p)); print('loop', i, j, round(L))
    elif j < 0: sidings.append(p); print('siding', i, round(L))
def side_of(i, j, p):   # +1: alternative lies left of base (down direction)
    m = p[len(p)//2] if len(p) > 2 else ((p[0][0]+p[-1][0])/2, (p[0][1]+p[-1][1])/2)
    seg = min(range(i, j), key=lambda k: math.dist(m, ((base[k][0]+base[k+1][0])/2, (base[k][1]+base[k+1][1])/2)))
    a, b = base[seg], base[seg+1]
    c = (b[0]-a[0])*(m[1]-a[1]) - (b[1]-a[1])*(m[0]-a[0])     # z is south: cross < 0 is left
    return 1 if c < 0 else -1
down, up = list(base), list(base)
for i, j, p in sorted(loops, reverse=True):
    if side_of(i, j, p) > 0: down[i:j+1] = p
    else: up[i:j+1] = p

def resample(poly, step=1.0):
    pts = np.array(poly, float)
    keep = [0]
    for k in range(1, len(pts)):
        if np.hypot(*(pts[k]-pts[keep[-1]])) > 0.5: keep.append(k)
    pts = pts[keep]
    q = np.vstack([2*pts[0]-pts[1], pts, 2*pts[-1]-pts[-2]])
    out = []
    for k in range(1, len(q)-2):       # centripetal Catmull-Rom
        p0, p1, p2, p3 = q[k-1:k+3]
        t0 = 0; t1 = t0+max(np.hypot(*(p1-p0)), 1e-6)**.5; t2 = t1+np.hypot(*(p2-p1))**.5; t3 = t2+max(np.hypot(*(p3-p2)), 1e-6)**.5
        n = max(2, int(np.hypot(*(p2-p1))/0.5)); t = np.linspace(t1, t2, n, endpoint=False)[:, None]
        A1 = (t1-t)/(t1-t0)*p0+(t-t0)/(t1-t0)*p1; A2 = (t2-t)/(t2-t1)*p1+(t-t1)/(t2-t1)*p2; A3 = (t3-t)/(t3-t2)*p2+(t-t2)/(t3-t2)*p3
        B1 = (t2-t)/(t2-t0)*A1+(t-t0)/(t2-t0)*A2; B2 = (t3-t)/(t3-t1)*A2+(t-t1)/(t3-t1)*A3
        out.append((t2-t)/(t2-t1)*B1+(t-t1)/(t2-t1)*B2)
    c = np.vstack(out+[pts[-1:]])
    def even(c):
        d = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(c, axis=0).T))])
        n = max(2, int(round(d[-1]/step))+1); s = np.linspace(0, d[-1], n)
        return np.stack([np.interp(s, d, c[:, 0]), np.interp(s, d, c[:, 1])], 1)
    c = even(c)
    if len(c) > 40:
        # odd extension keeps the ends in place
        s = np.stack([ndimage.gaussian_filter1d(np.concatenate([2*c[0, a]-c[30:0:-1, a], c[:, a], 2*c[-1, a]-c[-2:-32:-1, a]]), 6)[30:-30] for a in (0, 1)], 1)
        c = even(s)
    return c
PD, PU = resample(down), resample(up)
SD = [resample(s) for s in sidings if sum(math.dist(a, b) for a, b in zip(s, s[1:])) > 25]
print('down', len(PD), 'up', len(PU), 'sidings', [len(s) for s in SD])
TD = cKDTree(PD); TU = cKDTree(PU); TALL = cKDTree(np.vstack([PD, PU]+SD))

# ---------------------------------------------------------------- elevation
def tile_xy(x, z, zoom):
    lat = LAT0 - z/MY; lon = LON0 + x/MX; n = 2**zoom*256
    return (lon+180)/360*n, (1-np.arcsinh(np.tan(np.radians(lat)))/math.pi)/2*n
def load(name, zoom):
    import glob, re
    T = {}
    for f in glob.glob(f'{GEO}/dem/{name}_*.png'):
        a, b = re.findall(r'_(\d+)_(\d+)\.png', f)[0]
        try: im = np.array(Image.open(f).convert('RGB')).astype(np.int32)
        except Exception: continue
        v = (im[..., 0] << 16)+(im[..., 1] << 8)+im[..., 2]
        T[int(a), int(b)] = np.where(v == 1 << 23, np.nan, np.where(v > 1 << 23, v-(1 << 24), v)*0.01)
    x0 = min(a for a, _ in T); y0 = min(b for _, b in T); x1 = max(a for a, _ in T); y1 = max(b for _, b in T)
    M = np.full(((y1-y0+1)*256, (x1-x0+1)*256), np.nan)
    for (a, b), t in T.items(): M[(b-y0)*256:(b-y0+1)*256, (a-x0)*256:(a-x0+1)*256] = t
    return M, x0*256, y0*256
HS = 4.0
W, H = int((X1-X0)/HS)+1, int((Z1-Z0)/HS)+1
gx, gz = np.meshgrid(X0+np.arange(W)*HS, Z0+np.arange(H)*HS)
def sample(name, zoom):
    M, ox, oy = load(name, zoom); px, py = tile_xy(gx, gz, zoom)
    nan = np.isnan(M)
    v = ndimage.map_coordinates(np.where(nan, 0, M), [py-oy-.5, px-ox-.5], order=1, mode='nearest')
    w = ndimage.map_coordinates((~nan).astype(float), [py-oy-.5, px-ox-.5], order=1, mode='constant')
    return np.where(w > 0.5, v/np.maximum(w, .5), np.nan)
h5, h10 = sample('dem5a_png', 15), sample('dem_png', 14)
hgt = np.where(np.isnan(h5), h10, h5)
nod = np.isnan(h5) & (np.isnan(h10) | (h10 < 1.0))
lab, n = ndimage.label(nod); sz = ndimage.sum(nod, lab, np.arange(n+1))
sea = nod & (sz[lab] > 400)
idx = ndimage.distance_transform_edt(np.isnan(hgt), return_distances=False, return_indices=True)
hgt = hgt[tuple(idx)]
d_in = ndimage.distance_transform_edt(sea)*HS; d_out = ndimage.distance_transform_edt(~sea)*HS
# beaches ramp smoothly through the waterline
hgt = np.where(sea, -np.minimum(0.25+d_in*0.035, 14), np.where(d_out < 20, np.maximum(hgt*np.clip(d_out/20, .15, 1), 0.15), hgt))
print('sea fraction', sea.mean(), 'max h', hgt.max())
def ground(p):
    p = np.asarray(p); return ndimage.map_coordinates(hgt, [(p[:, 1]-Z0)/HS, (p[:, 0]-X0)/HS], order=1, mode='nearest')

segk = [(np.array(a), np.array(b), k) for a in adj for b, (_, k) in adj[a].items() if k and a < b]
def kinds(path):
    K = np.zeros(len(path), int)
    for a, b, k in segk:
        ab = b-a; t = np.clip(((path-a)@ab)/(ab@ab), 0, 1); d = np.hypot(*(path-(a+t[:, None]*ab)).T)
        K[d < 1.6] = k
    return K
KD, KU = kinds(PD), kinds(PU)
def profile(path, K, ref=None):
    g = ground(path); n = len(path); w = np.ones(n); t = g+0.35
    s = np.arange(n)
    w[(K == 1) | (K == 2)] = 0
    # Fujisawa terminal sits on the second floor, 6 m above the street
    v = K == 3
    if v.any(): last = np.max(np.where(v & (s < 1500)))
    else: last = 250
    t[:last+1] = np.maximum(t[:last+1], g[:last+1]+6.0*np.clip((last-s[:last+1])/160, 0, 1)); w[max(0, last-60):last+40] = 0.05
    if ref is not None:
        d, i = TD.query(path); near = d < 6; t[near] = ref[i[near]]; w[near] = 30
    D = sparse.diags([1, -2, 1], [0, 1, 2], shape=(n-2, n), dtype=float); z = t.copy(); lam = 3e5
    A = lambda w: (sparse.diags(w+1e-6)+lam*(D.T@D)).tocsc()
    for _ in range(6):
        z = spsolve(A(w), (w+1e-6)*t); w = np.where(np.abs(z-t) > 1.2, w*0.35, w)
    return z
ZD = profile(PD, KD); ZU = profile(PU, KU, ZD)
gr = np.gradient(ndimage.gaussian_filter1d(ZD, 10))*1000
print('elev', ZD.min(), ZD.max(), 'max grade permille', gr.max(), gr.min(), 'tunnel m', (KD == 2).sum(), 'viaduct', (KD == 3).sum(), 'bridge', (KD == 1).sum())
ZS = [ZD[TD.query(s)[1]] for s in SD]
tun = np.where(KD == 2)[0]

# ---------------------------------------------------------------- stations
# every way tagged platform is reduced to chainage range + side of the down path
plats = []
for e in city:
    t = e.get('tags', {})
    if e['type'] == 'way' and (t.get('railway') == 'platform' or t.get('public_transport') == 'platform') and 'highway' not in t:
        g = np.array(G(e)); d, i = TD.query(g)
        if d.min() > 7: continue
        c = resample([tuple(p) for p in g]) if len(g) > 1 else g
        d, i = TD.query(c); tan = PD[np.minimum(i+1, len(PD)-1)]-PD[np.maximum(i-1, 0)]
        cr = tan[:, 0]*(c[:, 1]-PD[i, 1])-tan[:, 1]*(c[:, 0]-PD[i, 0])
        plats.append((int(i.min()), int(i.max()), float(np.median(cr/np.hypot(*tan.T))), e['id']))
stops = collections.defaultdict(list)
for e in rail:
    if e['type'] == 'node' and e['tags'].get('railway') in ('stop', 'station', 'halt'): stops[e['tags'].get('name')].append(P(e['lat'], e['lon']))
stations = []
for ja, en in STN:
    s = [(TD.query(p), p) for p in stops[ja]]; s = [x for x in s if x[0][0] < 14]
    c = int(np.median([x[0][1] for x in s])) if s else -1
    near = [p for p in plats if p[0]-30 < c < p[1]+30]
    print(f'{ja:8} s={c:6} plats', [(a, b, round(o, 1), i) for a, b, o, i in near])
    stations.append((ja, en, c, near))
# ---------------------------------------------------------------- roads
RW = dict(trunk=9.5, primary=8.5, secondary=7.5, tertiary=6.5, unclassified=5, residential=4.6, service=3.4, pedestrian=4, footway=1.8, path=1.3, steps=1.6, cycleway=2.5, track=2.5, living_street=4)
roads = []
for e in city:
    t = e.get('tags', {}); h = t.get('highway')
    if e['type'] != 'way' or h is None or h.replace('_link', '') not in RW or t.get('area') == 'yes': continue
    w = RW[h.replace('_link', '')]
    try: w = float(t['width'].split()[0])
    except Exception:
        if t.get('lanes', '').isdigit() and int(t['lanes']) > 2: w = 3.2*int(t['lanes'])
    roads.append((G(e), w, h.replace('_link', ''), 'tunnel' in t and t['tunnel'] != 'no', 'bridge' in t, t.get('name', ''), t.get('oneway') == 'yes'))
RS = 1.5
RWp, RHp = int((X1-X0)/RS), int((Z1-Z0)/RS)
def road_band(band):
    """Exact distance to road edge and to marked centre lines for rows [r0, r1)."""
    r0, r1 = band; n = r1-r0; zb = Z0+r0*RS
    Dr = np.full((n, RWp), 8., np.float32); Dc = Dr.copy()
    for g, w, h, tn, br, nm, ow in roads:
        if tn: continue
        major = h in ('trunk', 'primary', 'secondary', 'tertiary') and w >= 5.5; r = w/2+7
        for a, b in zip(g, g[1:]):
            j0, j1 = max(int((min(a[1], b[1])-r-zb)/RS), 0), min(int((max(a[1], b[1])+r-zb)/RS)+1, n)
            if j0 >= j1: continue
            i0, i1 = max(int((min(a[0], b[0])-r-X0)/RS), 0), min(int((max(a[0], b[0])+r-X0)/RS)+1, RWp)
            if i0 >= i1: continue
            xx = (X0-a[0]+(np.arange(i0, i1, dtype=np.float32)+.5)*RS)[None]; zz = (zb-a[1]+(np.arange(j0, j1, dtype=np.float32)+.5)*RS)[:, None]
            dx, dz = b[0]-a[0], b[1]-a[1]; L = dx*dx+dz*dz+1e-9
            t = np.minimum(np.maximum((xx*dx+zz*dz)/L, 0), 1); ex = xx-t*dx; ez = zz-t*dz; d = np.sqrt(ex*ex+ez*ez)
            o = Dr[j0:j1, i0:i1]; np.minimum(o, d-w/2, out=o)
            if major: o = Dc[j0:j1, i0:i1]; np.minimum(o, d, out=o)
    return Dr, Dc
import multiprocessing as mp, time
T0 = time.time()
cuts = np.linspace(0, RHp, 25).astype(int)
with mp.get_context('fork').Pool(8) as pool: parts = pool.map(road_band, list(zip(cuts, cuts[1:])), 1)
Dr, Dc = np.vstack([p[0] for p in parts]), np.vstack([p[1] for p in parts])
print('roads', round(time.time()-T0, 1), 's')
roadtex = np.stack([np.clip(Dr*16+128, 0, 255), np.clip(Dc*32, 0, 255)], -1).astype(np.uint8)

# street running: track inside a parallel road
allr = [(np.array(a), np.array(b), w) for g, w, h, tn, br, nm, ow in roads if h in ('trunk', 'primary', 'secondary', 'tertiary', 'unclassified', 'residential') and not tn for a, b in zip(g, g[1:]) if TD.query([a, b])[0].min() < 60]
street = np.zeros(len(PD), bool); tdir = np.gradient(PD, axis=0)
for a, b, w in allr:
    ab = b-a; L = np.hypot(*ab)
    if L < .5: continue
    t = np.clip(((PD-a)@ab)/L**2, 0, 1); d = np.hypot(*(PD-(a+t[:, None]*ab)).T)
    street |= (d < 2.4) & (np.abs(tdir@ab)/L > 0.93)
street = ndimage.binary_opening(ndimage.binary_closing(street, iterations=25), iterations=30)
e = np.flatnonzero(np.diff(np.concatenate([[0], street.astype(int), [0]]))); print('street running', e.reshape(-1, 2).tolist())

print('t street', round(time.time()-T0, 1))
# ---------------------------------------------------------------- crossings
cross = []
rseg = [(np.array(a), np.array(b), w, h) for g, w, h, tn, br, nm, ow in roads if not tn and not br for a, b in zip(g, g[1:]) if min(TD.query([a, b])[0]) < 40]
for e in rail:
    if e['type'] == 'node' and e['tags'].get('railway') in ('level_crossing', 'crossing', 'railway_crossing'):
        p = np.array(P(e['lat'], e['lon'])); d, i = TD.query(p)
        if d > 5 or street[i]: continue
        best = None
        for a, b, w, h in rseg:
            ab = b-a; L = np.hypot(*ab)
            if L < .3: continue
            t = np.clip(((p-a)@ab)/L**2, 0, 1); q = np.hypot(*(p-(a+t*ab)))
            if q < 0.6 and (best is None or w > best[0]): best = (w, ab/L, h)
        if best is None: best = (2.0, np.array([-tdir[i][1], tdir[i][0]]), 'path')
        ped = e['tags']['railway'] == 'crossing' or best[2] in ('footway', 'path', 'steps')
        cross.append((i, float(best[0]), float(best[1][0]), float(best[1][1]), 0 if ped else 1))
cross.sort(); c2 = []
for c in cross:
    if c2 and c[0]-c2[-1][0] < 5:
        if c[1] > c2[-1][1]: c2[-1] = c
    else: c2.append(c)
cross = c2; print('crossings', len(cross), 'road', sum(c[4] for c in cross))

print('t cross', round(time.time()-T0, 1))
# ---------------------------------------------------------------- land cover (RGBA8 at terrain resolution)
def raster(pred, rel=True):
    im = Image.new('L', (W, H), 0); dr = ImageDraw.Draw(im)
    for e in city:
        t = e.get('tags', {})
        if e['type'] == 'way' and pred(t) and len(e['geometry']) > 3: dr.polygon([((x-X0)/HS, (z-Z0)/HS) for x, z in G(e)], fill=255)
        elif e['type'] == 'relation' and pred(t):
            for inner in (False, True):
                rings = [[P(p['lat'], p['lon']) for p in m['geometry'] if p] for m in e['members'] if m.get('geometry') and (m['role'] == 'inner') == inner]
                while rings:                      # stitch way pieces into rings
                    r = rings.pop()
                    ch = True
                    while ch and r[0] != r[-1]:
                        ch = False
                        for k, o in enumerate(rings):
                            if o[0] == r[-1]: r = r+o[1:]; rings.pop(k); ch = True; break
                            if o[-1] == r[-1]: r = r+o[::-1][1:]; rings.pop(k); ch = True; break
                    if len(r) > 3: dr.polygon([((x-X0)/HS, (z-Z0)/HS) for x, z in r], fill=0 if inner else 255)
    return np.array(im) > 0
wood = raster(lambda t: t.get('natural') in ('wood', 'scrub') or t.get('landuse') == 'forest')
sand = raster(lambda t: t.get('natural') in ('beach', 'sand', 'shingle'))
grass = raster(lambda t: t.get('landuse') in ('grass', 'farmland', 'recreation_ground', 'cemetery', 'meadow') or t.get('leisure') in ('park', 'garden', 'pitch', 'golf_course'))
bim = Image.new('L', (W, H), 0); bd = ImageDraw.Draw(bim)
blds = []
LV = dict(apartments=5, detached=2, house=2, residential=2, retail=2, school=3, commercial=4, office=5, hotel=6, shrine=1, temple=1, roof=1, garage=1, shed=1, greenhouse=1, public=3, hospital=5)
def area(g): return 0.5*sum(a[0]*b[1]-b[0]*a[1] for a, b in zip(g, g[1:]+g[:1]))
cand = [e for e in city if e['type'] == 'way' and e.get('tags', {}).get('building') and len(e['geometry']) > 3]
geos = [G(e)[:-1] for e in cand]
cen = np.array([np.mean(g, 0) for g in geos]); cq = TALL.query(cen, workers=-1)[0]; cds, cdi = TD.query(cen, workers=-1)
allv = np.vstack([np.array(g) for g in geos]); allh = ground(allv); off = np.concatenate([[0], np.cumsum([len(g) for g in geos])])
rngh = lambda i, k: ((i*2654435761+k*40503) >> 7) % 1000/1000
for bi_, e in enumerate(cand):
    t = e['tags']; b = t['building']; g = geos[bi_]
    bd.polygon([((x-X0)/HS, (z-Z0)/HS) for x, z in g], fill=255)
    a = area(g)
    if a < 0: g = g[::-1]
    a = abs(a)
    if a < 9: continue
    G2 = np.array(g); c = cen[bi_]; q = cq[bi_]
    far = q > 750 and not (c[0] < -2700+1800 and c[1] > 1400)   # keep Enoshima island
    if q > 1300 and not (c[1] > 1300): continue
    if far and a < 90: continue
    if b in ('train_station',) and q < 40: continue
    if q < 60:
     dens = np.vstack([np.linspace(p, r, max(2, int(np.hypot(*(p-r)))+1)) for p, r in zip(G2, np.roll(G2, -1, 0))])
     dt, it = TALL.query(dens)
     if dt.min() < 2.3: continue
    # drop station canopies/buildings that would collide with modelled platforms
     if dt.min() < 6 and any(s[2]-45 < cdi[bi_] < s[2]+45 for s in stations) and cds[bi_] < 9: continue
    lv = None
    try: lv = float(t.get('building:levels', ''))
    except ValueError: pass
    r = rngh(e['id'], 1)
    if lv is None: lv = LV.get(b, 2 if a < 170 else 3 if a < 500 else 4 if r > .4 else 3)
    try: hh = float(t['height'].split()[0])
    except Exception: hh = lv*3.0+(0.4 if lv < 4 else 1.0)
    kind = 3 if (b in ('shrine', 'temple') or t.get('amenity') == 'place_of_worship') else 1 if lv >= 4 or b in ('apartments', 'office', 'hotel', 'school', 'hospital', 'public') else 2 if (b in ('retail', 'commercial') or 'shop' in t) else 0
    ys = allh[off[bi_]:off[bi_+1]]
    # simplify nearly collinear vertices
    keep = [k for k in range(len(g)) if abs((G2[k]-G2[k-1])[0]*(G2[(k+1) % len(g)]-G2[k])[1]-(G2[k]-G2[k-1])[1]*(G2[(k+1) % len(g)]-G2[k])[0]) > 0.15]
    if len(keep) < 3 or len(keep) > 60: continue
    blds.append((kind, hh, ys.min(), ys.max(), int(e['id']) & 0xffffffff, G2[keep]))
print('buildings', len(blds), 'verts', sum(len(b[5]) for b in blds))
bmask = np.array(bim) > 0
urban = ndimage.gaussian_filter(bmask.astype(np.float32), 5)
soft = lambda m, s=1.0: ndimage.gaussian_filter(m.astype(np.float32), s)
sand |= (~sea) & (d_out < 16) & (hgt < 2.2)
# steep unbuilt ground in Kamakura is wooded even where OSM has no polygon
sl = np.hypot(*np.gradient(ndimage.gaussian_filter(hgt, 2), HS))
wood |= (urban < 0.03) & (sl > 0.28) & (hgt > 8)
wood &= ~bmask & ~sand & ~sea
land = np.stack([soft(wood), soft(sand, 1.5), np.clip(urban*3, 0, 1), np.maximum(soft(grass), np.clip(1-urban*4, 0, 1)*.6)], -1)
land = (np.clip(land, 0, 1)*255).astype(np.uint8)
print('t land', round(time.time()-T0, 1))
# ---------------------------------------------------------------- trees
rng = np.random.default_rng(7)
yy, xx = np.nonzero(wood); c = np.stack([X0+xx*HS, Z0+yy*HS], 1)
u = rng.random(len(c)); c = c[u < .42]; u = u[u < .42]; d, _ = TALL.query(c, workers=8); prob = np.where(d < 160, .42, np.where(d < 420, .24, np.where(d < 900, .09, .03)))
c = c[u < prob]; c += rng.uniform(-2, 2, c.shape)
gm = grass & ~wood & ~bmask & ~sea; yy, xx = np.nonzero(gm); g2 = np.stack([X0+xx*HS, Z0+yy*HS], 1); g2 = g2[rng.random(len(g2)) < .05]
gard = (urban > .05) & ~bmask & ~sea & ~sand; yy, xx = np.nonzero(gard); g3 = np.stack([X0+xx*HS, Z0+yy*HS], 1); g3 = g3[rng.random(len(g3)) < .055]; g3 = g3[TALL.query(g3, workers=8, distance_upper_bound=300)[0] < 300]
tr = np.vstack([c, g2, g3]); size = np.concatenate([rng.uniform(5, 10.5, len(c)), rng.uniform(4, 8, len(g2)), rng.uniform(1.8, 4.6, len(g3))])
d = TALL.query(tr, workers=8)[0]
ri = lambda p: Dr[np.clip(((p[:, 1]-Z0)/RS).astype(int), 0, RHp-1), np.clip(((p[:, 0]-X0)/RS).astype(int), 0, RWp-1)]
ok = (d > 3.2+size*.33) & (ri(tr) > size*.12); tr, size = tr[ok], size[ok]
print('trees', len(tr), round(time.time()-T0, 1))

# ---------------------------------------------------------------- write
f = bytearray(b'ENOD0002')
def u32(v): f.extend(struct.pack('<I', int(v)))
def f32(*v): f.extend(struct.pack(f'<{len(v)}f', *map(float, v)))
def st(s): b = s.encode(); u32(len(b)); f.extend(b)
def arr(a, ty): a = np.ascontiguousarray(a, dtype=ty); u32(a.size); f.extend(a.tobytes())
def blob(a): a = a.tobytes(); z = zlib.compress(a, 6); u32(len(a)); u32(len(z)); f.extend(z)
f32(X0, Z0, HS); u32(W); u32(H); blob(np.round((hgt+50)*100).clip(0, 65535).astype('<u2')); blob(land)
f32(RS); u32(RWp); u32(RHp); blob(roadtex)
def path(p, z, k): arr(np.column_stack([p[:, 0], z, p[:, 1], k]).ravel(), '<f4')
kd = KD.astype(float); kd[(kd == 0) & street] = 4
su = street[TD.query(PU)[1]]; ku = KU.astype(float); ku[(ku == 0) & su] = 4
path(PD, ZD, kd); path(PU, ZU, ku); u32(len(SD))
for s, z in zip(SD, ZS): path(s, z, np.zeros(len(s)))
u32(len(stations))
for ja, en, c, near in stations:
    st(ja); st(en); f32(c); u32(len(near))
    for a, b, o, _ in near: f32(a, b, o)
u32(len(cross))
for c in cross: f32(*c)
u32(len(blds))
for k, hh, y0, y1, sd, g in blds: u32(k); u32(sd); f32(hh, y0, y1); arr(g.ravel(), '<f4')
arr(np.column_stack([tr, size]).ravel(), '<f4')
mr = [(g, w, h, br, ow) for g, w, h, tn, br, nm, ow in roads if h in ('trunk', 'primary', 'secondary', 'tertiary') and not tn and TALL.query(np.array(g))[0].min() < 900]
u32(len(mr))
for g, w, h, br, ow in mr: f32(w); u32(['trunk', 'primary', 'secondary', 'tertiary'].index(h)); u32(br); u32(ow); arr(np.array(g).ravel(), '<f4')
tg = [e for e in city if e['type'] == 'node' and e.get('tags', {}).get('man_made') == 'ceremonial_gate']
arr(np.array([P(e['lat'], e['lon']) for e in tg]).ravel(), '<f4')
open(OUT, 'wb').write(f); print('wrote', len(f)/1e6, 'MB')
if len(sys.argv) > 3:
    im = np.zeros((H, W, 3), np.uint8); im[..., 1] = land[..., 0]; im[..., 0] = land[..., 1]; im[..., 2] = np.where(sea, 200, 0); im[bmask] = 160
    I = Image.fromarray(im); D = ImageDraw.Draw(I); D.line([((x-X0)/HS, (z-Z0)/HS) for x, z in PD], fill=(255, 255, 0), width=3); I.save(sys.argv[3])
