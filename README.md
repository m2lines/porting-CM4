Here, we explain how to setup CM4 climate model ([Held et al 2019](https://agupubs.onlinelibrary.wiley.com/doi/full/10.1029/2019MS001829)) on any cluster.

# Source code
We use the source code prepared by Niki Zadeh ([CM4 codebase](https://github.com/nikizadehgfdl/CM4/tree/codebase_2022.03)):
```
git clone -b codebase_2022.03 --recursive https://github.com/nikizadehgfdl/CM4.git
```
This repository contains all required source code, version of 2022 year.

# Compiling source code
In order to compile the source code, we need to provide two cluster-specific files (`.env`, `.mk`), which explain how to load required libraries (compiler, MPI wrapper, NETCDF-C, NETCDF-FORTRAN, HDF5) and compiler options. To compile on clusters `torch` (NYU), `skipjack` (JHU) or `derecho` (NCAR), do
```
cp -r templates/* CM4/exec/templates/
```
