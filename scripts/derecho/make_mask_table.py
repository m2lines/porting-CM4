#!/usr/bin/env python
"""Write a MOM6 mask table (land-only blocks) for an ocean layout.

usage: make_mask_table.py topog.nc NX NY [outdir] [--halo H]
A block is masked only if the block plus a margin of H points (default 1, reproduces GFDL tables)
contains no ocean point, so small differences from FMS's exact domain
extents cannot mask a block that holds ocean.
"""
import sys, os
import numpy as np

def extents(n, ndivs):
    """FMS mpp_compute_extent: near-equal, mirror-symmetric block sizes."""
    sizes = [0]*ndivs
    rem, left = n, ndivs
    # fill from both ends towards the middle (mirror symmetry)
    lo, hi = 0, ndivs-1
    while lo <= hi:
        s = -(-rem // left)  # ceil
        sizes[lo] = s; rem -= s; left -= 1
        if lo != hi:
            s = -(-rem // left)
            sizes[hi] = s; rem -= s; left -= 1
        lo += 1; hi -= 1
    starts = np.concatenate([[0], np.cumsum(sizes)[:-1]])
    return starts, np.array(sizes)

def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    halo = 1
    if '--halo' in sys.argv:
        halo = int(sys.argv[sys.argv.index('--halo')+1]); args.remove(str(halo))
    topo, nx, ny = args[0], int(args[1]), int(args[2])
    outdir = args[3] if len(args) > 3 else '.'
    try:                                # netCDF-3
        from scipy.io import netcdf_file
        with netcdf_file(topo, 'r', mmap=False) as f:
            d = f.variables['depth'][...].copy()
    except Exception:                   # netCDF-4 / HDF5
        import h5py
        with h5py.File(topo, 'r') as f:
            d = f['depth'][...]
    ocean = d > 0                       # shape (nj, ni)
    nj, ni = ocean.shape
    xs, xl = extents(ni, nx); ys, yl = extents(nj, ny)
    masked = []
    for j in range(ny):
        for i in range(nx):
            j0, j1 = max(ys[j]-halo, 0), min(ys[j]+yl[j]+halo, nj)
            ii = np.arange(xs[i]-halo, xs[i]+xl[i]+halo) % ni   # periodic in x
            if not ocean[j0:j1][:, ii].any():
                masked.append((i+1, j+1))
    fn = os.path.join(outdir, f"mask_table.{len(masked)}.{nx}x{ny}")
    tmp = fn + '.tmp'                  # write a new file; never write through a symlink
    with open(tmp, 'w') as f:
        f.write(f"{len(masked)}\n{nx},{ny}\n")
        for i, j in masked:
            f.write(f"{i},{j}\n")
    os.replace(tmp, fn)
    print(fn, "ocean PEs =", nx*ny-len(masked))

if __name__ == '__main__':
    main()
