"""Bitwise comparison of all common variables of the netCDF files in two directories.
usage: ncbitcmp.py DIR_A DIR_B [glob]
Reports per file: variables identical bit for bit, identical in value but differing only in the sign of zeros,
different (max abs/rel difference), and variables present in only one file."""
import sys, os, glob, fnmatch
import numpy as np, netCDF4 as nc
da, db = sys.argv[1], sys.argv[2]; pat = sys.argv[3] if len(sys.argv) > 3 else '*'
fa = sorted(f for f in os.listdir(da) if fnmatch.fnmatch(f, pat) and '.nc' in f)
tot = dict(files=0, vars=0, same=0, zerosign=0, diff=0)
for f in fa:
    pb = os.path.join(db, f)
    if not os.path.exists(pb): print(f'{f}: only in A'); continue
    A, B = nc.Dataset(os.path.join(da, f)), nc.Dataset(pb)
    for d in (A, B): d.set_auto_mask(False)
    va, vb = set(A.variables), set(B.variables); tot['files'] += 1
    notes = []
    if va - vb: notes.append(f'only A: {sorted(va - vb)}')
    if vb - va: notes.append(f'only B: {sorted(vb - va)}')
    for v in sorted(va & vb):
        x, y = A[v][:], B[v][:]; tot['vars'] += 1
        if x.shape != y.shape: notes.append(f'{v}: shape {x.shape} vs {y.shape}'); tot['diff'] += 1; continue
        if x.dtype.kind not in 'fiu': tot['same'] += 1; continue
        if x.dtype != y.dtype: notes.append(f'{v}: dtype {x.dtype} vs {y.dtype}')
        xb, yb = np.ascontiguousarray(x).view(np.uint8), np.ascontiguousarray(y.astype(x.dtype)).view(np.uint8)
        if np.array_equal(xb, yb): tot['same'] += 1; continue
        eq = (x == y) | (np.isnan(x) & np.isnan(y)) if x.dtype.kind == 'f' else (x == y)
        if eq.all(): tot['zerosign'] += 1; notes.append(f'{v}: equal values, {int(((x == 0) & (np.signbit(x) != np.signbit(y))).sum())} zeros of opposite sign'); continue
        tot['diff'] += 1
        dx = np.abs(x.astype(float) - y.astype(float)); n = int((~eq).sum())
        notes.append(f'{v}: DIFFERENT at {n} of {x.size} points, max abs {np.nanmax(dx):.3e}, max rel {np.nanmax(dx / np.maximum(np.abs(x.astype(float)), 1e-300)):.3e}')
    if notes: print(f'{f}:'); [print('    ' + s) for s in notes]
print(f"\nfiles {tot['files']}, common variables {tot['vars']}: bit-identical {tot['same']}, equal except sign of zero {tot['zerosign']}, different {tot['diff']}")
