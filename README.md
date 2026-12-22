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
I use 576 CPU cores for atmosphere (atmos_nthreads=1) and 1472 CPU cores for ocean, in total 2048 CPU cores of 16 nodes on Derecho. Layouts (I/O layouts in brackets): atmosphere and land `8,12` (`1,4`), sea ice `32,18` (`4,1`), ocean `50,38` with `mask_table.428.50x38` (`5,1`). I/O layout larger than `1,1` gives ~5% in SYPD with intensive I/O. Typical performance: 4-7 SYPD, 7000-12500 CPU-core-hours per model year, depending on how many diagnostics.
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

### Turning off ocean biogeochemistry (BLING)
Set `do_generic_tracer=.false.` and `do_generic_BLING=.false.` in `input.nml`, and `#override USE_generic_tracer = False` in `MOM_override`. BLING is passive here: all physical fields stay bitwise identical, SYPD increases by ~10%, and restarts shrink from 26 to 15 GB.

# Automatization with AI
As explained above, AI agent can help with (see [scripts](scripts)):
1. Script `make_rundir.sh`, which builds a run directory from runDir: links, overrides, layout files, mask table (`make_mask_table.py`), restart, batch script
2. Submit Slurm jobs
3. Perform a sweep of various CPU configurations and identify the fastest and the most efficient one
4. Set simulation length, restart file saving frequency, and create a schedule of long simulations that are performed in multiple successive batch jobs

### Our workflow for long runs (Derecho, PBS)
A template folder (`piControl-template`) holds the full configuration: `input.nml`, `diag_table`, the executable `cm4.x`, `INPUT/` (with links to the input data and the restart at `01540101`), and the [scripts](scripts). Every new run is created from it with one line:
```
piControl-template/scripts/new_run.sh /path/to/MyRun ACCOUNT    # optional arguments: NYEARS (20) YEARS_PER_JOB (2) KEEP_EVERY (5)
```
(`new_run.sh` must be inside the template's `scripts/` folder: it copies the folder one level above it.)
Edit `MyRun/INPUT/MOM_override` (e.g. switch on a parameterization) if needed, and start the whole simulation with one line:
```
cd /path/to/MyRun && qsub run.pbs
```
What happens then, without supervision:
1. [run.pbs](scripts/run.pbs) runs one model year per segment (4.3-5.1 h on 16 nodes, see the table above), two segments per 12-hour job, and resubmits itself until `NYEARS` are done. Settings are read from `MyRun/run.config` at the start of every job, so they can be changed while the run is going (e.g. `SEG_MONTHS=0 SEG_DAYS=2` for a short test). Before each segment it checks the free space on scratch and stops cleanly below `MIN_FREE_TIB` (continue with `qsub run.pbs`).
2. After each segment, `run.pbs` sorts the output by file name into streams (patterns in `run.config`). The streams below match our diag tables; which ones you need, and where they go, depends on the application (adapt `run.config`; an empty destination keeps a stream on Derecho):

   | folder | content | where it ends up |
   |---|---|---|
   | `history/<year>` | monthly and annual output, `ocean.stats.<year>.nc` | stays on Derecho |
   | `history_high_freq/<year>` | 6-hourly and 5-daily emulator output | Skipjack `DST_HIGH_FREQ` |
   | `history_monthly3d/<year>` | monthly 3D ocean (`ocean_month_z`, `ocean_month_rho2`) | Skipjack `DST_MONTHLY3D` |
   | `history_daily/<year>` | daily 3D ocean on z (`ocean_daily_z`) | Skipjack `DST_DAILY3D` |

   Logs go to `logs/<year>`; restarts are kept every `KEEP_EVERY` years in `restarts/`. The text `ocean.stats` stays continuous in the run directory; `ocean.stats.nc` is restarted every year, because MOM6 cannot append to it after a restart (later records would hold only the time, all values 0).
3. It then submits a 1-node job [combine.pbs](scripts/combine.pbs) for that year, which runs while the model computes the next year. It combines the distributed output of all stream folders into single files ([combine_history.sh](scripts/combine_history.sh), `mppnccombine` and `combine-ncc` from [FRE-NCtools](https://github.com/NOAA-GFDL/FRE-NCtools)); pieces are deleted only after a check (bit for bit for every new file layout; see [Do not lose output when combining](#do-not-lose-output-when-combining)). Only one combine job can work on a year at a time.
4. [transfer.sh](scripts/transfer.sh) copies `history_high_freq/<year>`, `history_monthly3d/<year>` and `history_daily/<year>` to Skipjack with Globus (checksum-verified) and deletes the local copy only when Globus reports success and the file names and sizes on Skipjack match. Any failure (Skipjack unreachable, submit error, failed task, file list differs) is retried every 10 min until 10 min before the combine job's walltime ends; anything still not done is reported as `NOT FINISHED` in its log and kept on Derecho. Use `NO_GLOBUS=1 new_run.sh ...` to keep all data on Derecho.

Typical cost per model year: ~15 min combine (~90 min the first time a file layout appears) and ~10 min transfer, on a separate node.

# Validation
In order to test whether your setup is similar to GFDL (2018 year) or to those compiled by me on Derecho (2022 and 2026 years), please see logs in [validation](https://github.com/m2lines/porting-CM4/tree/main/validation). These are the logs of a simulation starting at `01540101` for 1 year. It is best to ask AI agents to compare logs of different simulations (as there is way too much information). 

Humans can look at monthly means, which can be reproduced only statistically (bitwise answers are different on a different machine and for a different version of source code):
![validation/monthly_means.png](validation/monthly_means.png)
The figure was created from logs using [validation/plot_monthly_means.py](validation/plot_monthly_means.py).
### Do not lose output when combining
Distributed output (`name.nc.0000`, `.0001`, ...) must be combined with care, since a wrong combine silently loses data:
1. Land files use a compressed index (land points only); `mppnccombine` keeps only the first piece of such files. Use `combine-ncc` from FRE-NCtools instead (`is-compressed` tells which files need it).
2. Section files (e.g. Drake Passage) can straddle processor boundaries, so that velocity and tracer variables are written by different processors; `mppnccombine` then writes wrong values without an error. Keep such files as pieces.
3. Delete pieces only after checking the combined file against them.

# Diagnostics
In folder [diag_tables](diag_tables), we provide various options for saving diagnostics:
| file | content | output size per model year |
|---|---|---|
| `diag_table.CM4.full` | diag table used by CM4 by default (GFDL's piControl) | ~227 GB |
| `diag_table.CM4.essentials` | minimal necessary output (analysis + parameterization diagnostics) | ~70 GB |
| `diag_table.CM4.emulators` | training data for the Samudra, SamudraACE, FloeNet and ACE emulators: ocean 5-daily (~196 GB) and 6-hourly (~36 GB), ice 6-hourly (~500 GB) and 5-daily (~3 GB), atmosphere and land 6-hourly (~150 GB); plus daily 3D ocean on z (~600 GB, optional to infer vertical heat flux) | ~1.5 TB |