"""Verify a combined FMS file against its pieces, bit for bit, before the pieces are deleted.
usage: verify_combine.py COMBINED PIECE [PIECE ...]      exit 0 = identical, 1 = mismatch (details on stdout)
Every variable of every piece must appear in the combined file, and every value of every piece must equal the
combined file at the piece's position: for domain-decomposed axes the position comes from the axis attribute
domain_decomposition = (global_start, global_end, local_start, local_end); for compressed (land) axes from the
axis values (global indices); other axes must be identical.
Speed: each variable of the combined file is read once, in contiguous blocks along its first (record) axis, and all
pieces are compared against that block in memory (reading a piece's sub-window straight from the combined file costs
one small strided read per row and was ~10x slower on 30 GB files)."""
import sys, numpy as np, netCDF4 as nc
BLOCK_BYTES = 512 * 2**20          # combined-file block size per read

def raw(a):   # bytes view for an exact comparison (NaN- and sign-of-zero-safe)
    a = np.ascontiguousarray(a)
    return a.view(np.uint8) if a.dtype.kind in 'fiu' else a

def main(comb, pieces):
    C = nc.Dataset(comb); C.set_auto_mask(False); C.set_auto_scale(False)
    errs, nchk = [], 0
    P, IDX = [], []
    for pf in pieces:                  # index maps of every piece into the combined file
        p = nc.Dataset(pf); p.set_auto_mask(False); p.set_auto_scale(False); index = {}
        for d in p.dimensions:
            if d not in C.dimensions: errs.append(f'{pf}: dimension {d} missing in combined'); continue
            v = p.variables.get(d)
            if v is not None and 'domain_decomposition' in v.ncattrs():
                gs, ge, ls, le = [int(x) for x in v.getncattr('domain_decomposition')]
                index[d] = slice(ls - gs, le - gs + 1)
            elif v is not None and 'compress' in v.ncattrs():
                # negative indices are placeholders of pieces without points (no data): skipped
                cpos = {int(g): i for i, g in enumerate(np.asarray(C[d][:])) if g >= 0}
                pg = np.asarray(v[:]); keep = pg >= 0
                try: index[d] = (np.array([cpos[int(g)] for g in pg[keep]], dtype=int), keep)
                except KeyError: errs.append(f'{pf}: compressed points of {d} missing in combined'); index[d] = None
            elif len(p.dimensions[d]) == len(C.dimensions[d]): index[d] = slice(None)
            else: errs.append(f'{pf}: dimension {d} length {len(p.dimensions[d])} vs combined {len(C.dimensions[d])}, no decomposition info'); index[d] = None
        P.append(p); IDX.append(index)
    names = []
    for p, pf in zip(P, pieces):
        for n in p.variables:
            if n not in C.variables: errs.append(f'{pf}: variable {n} missing in combined')
            elif n not in names: names.append(n)
    for name in names:
        cv = C[name]
        users = []
        for p, pf, index in zip(P, pieces, IDX):
            if name not in p.variables: continue
            v = p[name]
            if cv.dimensions != v.dimensions: errs.append(f'{pf}: {name} dims {v.dimensions} vs combined {cv.dimensions}'); continue
            idx = [index.get(d) for d in v.dimensions]
            if any(i is None for i in idx): continue
            users.append((pf, v, idx))
        if not users: continue
        if cv.ndim == 0:
            for pf, v, idx in users:
                nchk += 1
                if not np.array_equal(raw(np.asarray(v.getValue())), raw(np.asarray(cv.getValue()).astype(v.dtype))): errs.append(f'{pf}: {name} values differ from combined')
            continue
        # block along axis 0 when it is the same for every piece (record axis or any undecomposed axis)
        n0 = cv.shape[0]
        blockable = all(isinstance(idx[0], slice) and idx[0] == slice(None) for _, _, idx in users)
        if any(isinstance(idx[0], tuple) for _, _, idx in users): blockable = False
        step = max(1, int(BLOCK_BYTES // max(1, cv.dtype.itemsize * int(np.prod(cv.shape[1:]))))) if blockable else n0
        for t0 in range(0, n0, step):
            t1 = min(n0, t0 + step)
            cblk = np.asarray(cv[t0:t1]) if blockable else np.asarray(cv[...])
            for pf, v, idx in users:
                x = np.asarray(v[t0:t1]) if blockable else np.asarray(v[...])
                sel = [slice(None)] + idx[1:] if blockable else idx
                y = cblk[tuple(i if isinstance(i, slice) else slice(None) for i in sel)]
                for ax, i in enumerate(sel):
                    if not isinstance(i, slice):            # compressed axis: (combined positions, valid mask)
                        y = np.take(y, i[0], axis=ax); x = np.compress(i[1], x, axis=ax)
                if t0 == 0: nchk += 1
                if x.shape != y.shape: errs.append(f'{pf}: {name} shape {x.shape} vs combined slice {y.shape}'); continue
                if x.dtype != y.dtype: y = y.astype(x.dtype)
                if not np.array_equal(raw(x), raw(y)): errs.append(f'{pf}: {name} values differ from combined (records {t0}-{t1 - 1})')
    for p in P: p.close()
    if errs:
        print(f'VERIFY FAILED {comb}: {len(errs)} problems, e.g.'); [print('   ', e) for e in errs[:10]]; return 1
    print(f'verified {comb}: {len(pieces)} pieces, {nchk} variable blocks identical'); return 0

if __name__ == '__main__':
    sys.exit(main(sys.argv[1], sys.argv[2:]))
