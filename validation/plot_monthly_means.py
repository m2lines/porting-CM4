#!/usr/bin/env python
"""Monthly means of CM4 model year 154: GFDL's 2018 run vs the Derecho runs with 2022 and 2026 code (2026 also without FMA).

Uses only the files in this folder (2018_gfdl, 2022_derecho, 2026_derecho, 2026_derecho_nofma):
  01540101.atmos_global_cmip.nc   (monthly global means: tas, rsdt, rsut, rlut)
  01540101.ocean_scalar_month.nc  (monthly volume-mean ocean temperature: thetaoga)
  seaice.stats                    (6-hourly sea-ice extent per hemisphere; averaged here by calendar month)

usage: python plot_monthly_means.py [OUT.png]      (default: monthly_means.png next to this script)
"""
import os, sys, re
import numpy as np
import netCDF4 as nc
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'monthly_means.png')
RUNS = [  # folder, legend label, colour, line width, z-order (GFDL thin black on top)
    ('2022_derecho', '2022 code, Derecho', '#1baf7a', 2.0, 2),
    ('2026_derecho', '2026 code, Derecho', '#7a5af5', 2.0, 3),
    ('2026_derecho_nofma', '2026 code, Derecho, no-FMA', '#e8590c', 2.0, 4),
    ('2018_gfdl',    'GFDL (2018, Gaea)',  '#000000', 1.2, 10),
]
MONTH_START = np.array([0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365])   # noleap calendar
DAY0 = 55845.0                                                                          # 0154-01-01 in days since 0001-01-01


def nc_monthly(folder, fname, var):
    with nc.Dataset(os.path.join(HERE, folder, fname)) as d:
        return np.asarray(d[var][:], dtype=float).ravel()


def ice_extent_monthly(folder):
    """Monthly mean NH and SH sea-ice extent (10^6 km^2) from the 6-hourly seaice.stats records."""
    day, nh, sh = [], [], []
    for line in open(os.path.join(HERE, folder, 'seaice.stats')):
        m = re.search(r'^\s*\d+,\s*([\d.]+),.*?Ext\s+(\S+)\s+(\S+),', line)
        if m:
            day.append(float(m.group(1)) - DAY0); nh.append(float(m.group(2))); sh.append(float(m.group(3)))
    day, nh, sh = map(np.asarray, (day, nh, sh))
    mon = np.searchsorted(MONTH_START, day, side='right') - 1          # month index of each record
    keep = (mon >= 0) & (mon < 12)
    mean = lambda x: np.array([x[keep & (mon == k)].mean() for k in range(12)]) / 1e12
    return mean(nh), mean(sh)


data = {}
for folder, *_ in RUNS:
    f = '01540101.atmos_global_cmip.nc'
    data[folder] = dict(
        tas=nc_monthly(folder, f, 'tas') - 273.15,
        toa=nc_monthly(folder, f, 'rsdt') - nc_monthly(folder, f, 'rsut') - nc_monthly(folder, f, 'rlut'),
        thetao=nc_monthly(folder, '01540101.ocean_scalar_month.nc', 'thetaoga'))
    data[folder]['ice_nh'], data[folder]['ice_sh'] = ice_extent_monthly(folder)

INK, INK2, MUTED, GRID, AXIS = '#191919', '#4d4d4d', '#808080', '#e6e6e6', '#bfbfbf'
plt.rcParams.update({'font.size': 10, 'axes.titlesize': 11, 'axes.titleweight': 'bold', 'axes.titlelocation': 'left',
                     'axes.edgecolor': AXIS, 'axes.labelcolor': INK2, 'xtick.color': MUTED, 'ytick.color': MUTED,
                     'axes.grid': True, 'grid.color': GRID, 'grid.linewidth': 0.7, 'axes.spines.top': False,
                     'axes.spines.right': False, 'legend.frameon': False, 'text.color': INK,
                     'figure.facecolor': 'white', 'axes.facecolor': 'white', 'savefig.facecolor': 'white'})
months = np.arange(1, 13)
fig, axs = plt.subplots(2, 2, figsize=(11, 7.6), constrained_layout=True)
panels = [(axs[0, 0], 'tas', 'Global-mean 2 m air temperature', '°C'),
          (axs[0, 1], 'toa', 'Net top-of-atmosphere radiation (down − up)', 'W m⁻²'),
          (axs[1, 0], 'thetao', 'Volume-mean ocean temperature', '°C'),
          (axs[1, 1], None,  'Sea-ice extent', '10⁶ km²')]
for ax, key, title, unit in panels:
    for folder, label, colour, lw, z in RUNS:
        if key:
            ax.plot(months, data[folder][key], color=colour, lw=lw, zorder=z, label=label)
        else:
            for hem in ('ice_nh', 'ice_sh'):
                ax.plot(months, data[folder][hem], color=colour, lw=lw, zorder=z, label=label if hem == 'ice_nh' else None)
    ax.set_title(title); ax.set_ylabel(unit)
    ax.set_xticks(months); ax.set_xticklabels(list('JFMAMJJASOND')); ax.set_xlim(0.7, 12.3)
axs[0, 1].axhline(0, color=AXIS, lw=0.9, zorder=1)
axs[1, 0].ticklabel_format(axis='y', useOffset=False)
ice = axs[1, 1]                                         # name the hemispheres on the curves
g = data['2018_gfdl']
ice.annotate('Arctic', (3, g['ice_nh'][2]), xytext=(0, 9), textcoords='offset points', ha='center', color=INK2)
ice.set_ylim(0, 26)
ice.annotate('Antarctic', (9, g['ice_sh'][8]), xytext=(0, 9), textcoords='offset points', ha='center', color=INK2)

handles, labels = axs[0, 0].get_legend_handles_labels()
order = [3, 0, 1, 2]                                       # GFDL first in the legend
fig.legend([handles[i] for i in order], [labels[i] for i in order], loc='outside upper center', ncol=4, fontsize=10,
           handlelength=2.6)
fig.supxlabel('CM4, model year 154 from GFDL\'s piControl restart; data: validation/{2018_gfdl, 2022_derecho, 2026_derecho, 2026_derecho_nofma}',
              x=0.995, ha='right', fontsize=8, color=MUTED)
fig.savefig(OUT, dpi=150)
print('wrote', OUT)
for folder, label, *_ in RUNS:
    d = data[folder]; w = np.diff(MONTH_START)
    print(f'{label:20s} annual means: tas {np.average(d["tas"], weights=w):.3f} C, net TOA {np.average(d["toa"], weights=w):+.3f} W/m2, '
          f'ocean T {np.average(d["thetao"], weights=w):.4f} C, ice extent NH {np.average(d["ice_nh"], weights=w):.2f} SH {np.average(d["ice_sh"], weights=w):.2f} 1e6 km2')
