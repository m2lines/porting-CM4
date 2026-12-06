Here, we explain how to setup CM4 climate model ([Held et al 2019](https://agupubs.onlinelibrary.wiley.com/doi/full/10.1029/2019MS001829)) on any cluster. These instructions are written for humans. 

Using AI agents is encouraged with minimal supervision for the following tasks: follow these instructions, generate template files, generate compilation command line, run compilation on compute nodes, automation of creating the run directory, create MPI layout (i.e., `mask_table`, corresponding changes in `input.nml`), creating and submitting slurm jobs.

# Source code
We use the source code prepared by Niki Zadeh ([CM4 codebase](https://github.com/nikizadehgfdl/CM4/tree/codebase_2022.03)):
```
git clone -b codebase_2022.03 --recursive https://github.com/nikizadehgfdl/CM4.git
```
This repository contains all required source code, version of 2022 year.

# Compiling source code
We need to provide two cluster-specific files (`.env`, `.mk`). They explain how to load the required libraries (`compiler`, `MPI wrapper`, `NETCDF-C`, `NETCDF-FORTRAN`, `HDF5`) and configure the compiler options. Such files for clusters `torch` (NYU), `skipjack` (JHU) or `derecho` (NCAR) can be copied as follows:
```
cp -r templates/* CM4/exec/templates/
```

For compilation, enter the directory
```
cd CM4/exec
```
and use one of these commands depending on the cluster (~50 mins):
```
./linux-build.bash -m torch -p intel2023_openmpi4.1.8 -t prod-openmp -f cm4        # on torch
gcc=on ./linux-build.bash -m skipjack -p gnu9.3_openmpi4.1.6 -t prod-openmp -f cm4 # on skipjack
./linux-build.bash -m derecho -p intel2023_craympich_nofma -t prod-openmp -f cm4   # on derecho
```
The resulting executable will be here (in case of `derecho`):
```
CM4/exec.derecho-intel2023_craympich_nofma.prod-openmp/cm4.x
```

# Creating run directory
Download required data (about 5 minutes):
```
wget ftp://data1.gfdl.noaa.gov/users/GFDL-CM4.0/inputData/CM4_runDir.tar.gz
```
Unpack data into folder `runDir`:
```
tar -xzf CM4_runDir.tar.gz --exclude=mom6.tar
```

Note: here is the best place to ask the AI agent. Below, I will modify `runDir` directly to explain how to reproduce the GFDL simulation performed in 2018 with a newer version of the code (2022). Modifying `runDir` directly is not disk-space friendly. AI agent should not touch runDir. Instead, it should write a script `make_rundir.sh`, which creates a new folder, sets symbolic links to unmodified files, and copies and modifies other files according to my instructions below; unused files can be skipped.

## Reproducing GFDL simulation performed in 2018 using code version of 2022
```
cd runDir
```
The latest update of `runDir` was on Jan 7 2020. Since that time, the ocean component (`MOM6`) has been under active development, with many answer-changing edits to the source code. In order to reproduce 2018 behaviour, it is essential to identify `MOM6-examples` repository with `OM4` configuration (ocean-ice component of CM4), which points to the 2022 source code. We found that the following [commit](https://github.com/NOAA-GFDL/MOM6-examples/tree/d91e000d467dfa8d475836dd9a88382f0ddd159b/src) of `MOM6-examples` points to the `MOM6` and `SIS2` commits used in [CM4](https://github.com/nikizadehgfdl/CM4/tree/codebase_2022.03/src) repository prepared by Niki Zadeh. We use this `MOM6-examples` to update the ocean and ice parameter lists:
1. Update `INPUT/MOM_input` and `INPUT/SIS_input` from [MOM6-examples](https://github.com/NOAA-GFDL/MOM6-examples/tree/d91e000d467dfa8d475836dd9a88382f0ddd159b/ice_ocean_SIS2/OM4_025).
2. Append to `MOM_override` to restore `CM4` parameters which were overwritten by `OM4` parameters:
```
#override CHL_FILE = "seawifs_1998-2006_smoothed_2X.v20140616.nc"
#override CHL_VARNAME = "CHL_A"                                  
#override DIAG_COORD_DEF_RHO2 = "RFNC1:35,999.5,1028,1028.5,8.,1038.,0.0078125"
#override TEMP_SALT_Z_INIT_FILE = "WOA05_pottemp_salt.nc"
#override TEMP_Z_INIT_FILE = "WOA05_pottemp_salt.nc"
#override SALT_Z_INIT_FILE = "WOA05_pottemp_salt.nc"
#override Z_INIT_FILE_PTEMP_VAR = "PTEMP"
#override Z_INIT_FILE_SALT_VAR = "SALT"
```

To account for updated version of the atmosphere:
1. Rename `wetdep_nml` to `atmos_tracer_utilities_nml` in `input.nml`

## Switching to 2026 source code (optional)
This requires some work. Ask AI agent:

1. Find `MOM_input`/`SIS_input` for `runDir` in this [MOM6-examples](https://github.com/NOAA-GFDL/MOM6-examples/tree/9a184555c56817e24e474c8cfcb107b5a009c4f6/src)
2.  Update `CM4/src` with corresponding versions of [MOM6](https://github.com/NOAA-GFDL/MOM6/tree/e5a1d72ad987a292295463d139a1779f8603cf27) and [SIS2](https://github.com/NOAA-GFDL/SIS2/tree/2702e0f70c74af5d9bc896b4058d5ecc89e61b24).
3.  Further, because some source code from `MOM6` was moved to `ocean_BGC`, update `CM4/src` with [ocean_BGC](https://github.com/NOAA-GFDL/ocean_BGC/tree/2025.04).
4.  Once the source code of `MOM6`, `SIS2`, `ocean_BGC` was updated, the makefiles must be regenerated (keep the compilation flags). Ask AI agent to regenerate them directly, or ask to use `mkmf` (can be found in `MOM6-examples`).

## Parallel configuration
Ask your AI agent to create `mask_table` if needed and update the parallel configuration in the following files:
```
INPUT/SIS_layout: IO_LAYOUT, LAYOUT
INPUT/MOM_layout: IO_LAYOUT, LAYOUT, MASKTABLE
input.nml: nxblocks, nyblocks, ocean_npes, atmos_npes, atmos_nthreads, use_hyper_thread, nblocks, layout, io_layout; remove ncores_per_node
```
I use 576 CPU cores for atmosphere (atmos_nthreads=1) and 1472 CPU cores for ocean, in total 2048 CPU cores of 16 nodes on Derecho. Layouts (I/O layouts in brackets): atmosphere and land `8,12` (`1,4`), sea ice `32,18` (`4,1`), ocean `50,38` with `mask_table.428.50x38` (`5,1`). I/O layout larger than `1,1` gives ~5% in SYPD with intensive I/O. Typical performance: 5-7 SYPD, 7000-10000 CPU-core-hours per model year.
## Running simulation
Ask your AI agent to generate a Slurm script matching the parallel configuration in the run folder using the executable `cm4.x`. At this time, you should be able to run CM4 from an initial non-spun-up state.

## Restart from a spun-up state
1. Rename both `input_filename` from 'n' to 'r' in `input.nml`
2. Add `#override PARALLEL_RESTARTFILES = True` to `SIS_override` if use distributed I/O.
3. Ask Mitch or any GFDL person for a restart files (~28 GB) at `01540101` time stamp (154 year).
4. Ask the AI agent to combine the restart files into a non-parallel layout (because the parallel layout differs) and rename the variables `Kv_turb/Kd_turb` to `Kv_shear/Kd_shear`. In `ocean_bling_airsea_flux.res.nc`, replace the fill values (9.97e36) with zeros and drop the checksum for `co2/o2_flux_sc_no_ocn`. In `ice_bling.res.nc`, add `co2_flux_flux0_ice` and `o2_flux_flux0_ice` filled with zeros.
5. In `ice_model.res.nc`, drop the checksums of the three symmetric (edge) fields([MOM6-examples#296](https://github.com/NOAA-GFDL/MOM6-examples/issues/296)): `sym_u_ice_C`, `sym_v_ice_C`, `sym_str_s`.
6. Put restart files in `INPUT`

### Reproducible restarts
Restarting a simulation midway gives bitwise different answers from an uninterrupted simulation unless:
1. Fused multiply-add (FMA) instructions are disabled (`-no-fma`, as in `templates/derecho/intel2023_craympich_nofma.env`);
2. For sea-ice `IO_LAYOUT` other than `1,1`, the iceberg code is fixed: apply `patches/icebergs_split_restart.patch` in `CM4/src/icebergs`.

# Automatization with AI
As explained above, AI agent can help with (see [scripts](scripts)):
1. Script `make_rundir.sh`, which builds a run directory from runDir: links, overrides, layout files, mask table (`make_mask_table.py`), restart, batch script
2. Submit Slurm jobs
3. Perform a sweep of various CPU configurations and identify the fastest and the most efficient one
4. Set simulation length, restart file saving frequency, and create a schedule of long simulations that are performed in multiple successive batch jobs

# Validation
In order to test whether your setup is similar to GFDL (2018 year) or to those compiled by me on Derecho (2022 and 2026 years), please see logs in [validation](https://github.com/m2lines/porting-CM4/tree/main/validation). These are the logs of a simulation starting at `01540101` for 1 year. It is best to ask AI agents to compare logs of different simulations (as there is way too much information). 

Humans can look at monthly means, which can be reproduced only statistically (bitwise answers are different on a different machine and for a different version of source code):
![validation/monthly_means.png](validation/monthly_means.png)
The figure was created from logs using [validation/plot_monthly_means.py](validation/plot_monthly_means.py).

# Diagnostics
In folder [diag_tables](diag_tables), we provide various options for saving diagnostics:
| file | content | output size per model year |
|---|---|---|
| `diag_table.CM4.full` | diag table used by CM4 by default (GFDL's piControl) | ~227 GB |
| `diag_table.CM4.essentials` | minimal necessary output (analysis + parameterization diagnostics) | ~17 GB |
| `diag_table.Samudra` | training data for the Samudra ocean emulator | ~269 GB |
| `diag_table.SamudraACE` | training data for the SamudrACE coupled ocean-atmosphere emulator | ~341 GB |
| `diag_table.CM4.essentials.SamudraACE` | training data for SamudrACE plus essential model output | ~390 GB |

Sizes are estimates for CM4 at C96/0.25 degree, assuming all listed fields are available (e.g., a run with ZB2020 and GM parameterizations).
