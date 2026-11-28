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
./linux-build.bash -m torch -p intel2023_openmpi4.1.8 -t prod-openmp -f cm4.       # on torch
gcc=on ./linux-build.bash -m skipjack -p gnu9.3_openmpi4.1.6 -t prod-openmp -f cm4 # on skipjack
./linux-build.bash -m derecho -p intel2023_craympich -t prod-openmp -f cm4         # on derecho
```
The resulting executable will be here (in case of derecho):
```
CM4/exec.derecho-intel2023_craympich.prod-openmp/cm4.x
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
