# GNU (gfortran/gcc 9.3.0) + OpenMPI 4.1.6 make template for CM4 on the JHU Schmidt Sciences
# cluster (Skipjack, Sapphire Rapids nodes).  Copy to CM4/exec/templates/gnu.mk: the stock
# Makefile.CM4 uses that file when make sees gcc=on  (gcc=on ./linux-build.bash ...).
# Adapted from templates/stellar/intel.mk and the FMS mkmf linux-gnu.mk template.

############
# Commands Macros
############
FC = mpif90
CC = mpicc
LD = mpif90
# Note: land_lad2 needs an ANSI preprocessor (## and #x in macros).  Its mkmf
# Makefile already runs `cpp -C` on every file before calling $(FC), so nothing
# special is needed here.

#######################
# Build target macros (set on the make command line, e.g. make PROD=1 OPENMP=1)
DEBUG =
REPRO =
TEST  =
VERBOSE =
OPENMP =
NETCDF =
COVERAGE =

# HDF5_ROOT is set by the .env file; land_lad2/predefined_tiles uses the HDF5 Fortran API.
INCLUDES := -I$(shell nf-config --includedir) -I$(shell nc-config --includedir) -I$(HDF5_ROOT)/include

# Instruction set.  GCC 9 does not know -march=sapphirerapids; icelake-server is
# the newest AVX-512 target it has and is a subset of Sapphire Rapids.
ISA ?= -march=icelake-server

# Need to use at least GNU Make version 3.81
need := 3.81
ok := $(filter $(need),$(firstword $(sort $(MAKE_VERSION) $(need))))
ifneq ($(need),$(ok))
$(error Need at least make version $(need).)
endif

# REPRO, DEBUG and TEST need to be mutually exclusive of each other.
ifdef REPRO
ifneq ($(DEBUG),)
$(error Options REPRO and DEBUG cannot be used together)
else ifneq ($(TEST),)
$(error Options REPRO and TEST cannot be used together)
endif
else ifdef DEBUG
ifneq ($(TEST),)
$(error Options DEBUG and TEST cannot be used together)
endif
endif

# Required Preprocessor Macros:
CPPDEFS += -Duse_netCDF
CPPDEFS += -DHAVE_SCHED_GETAFFINITY -DHAVE_GETTID

# Macro for Fortran preprocessor
FPPFLAGS := -cpp -Wp,-w $(INCLUDES)
FPPFLAGS += $(shell nf-config --fflags)

# Base set of Fortran compiler flags (GFDL models are compiled with 8-byte reals)
FFLAGS := -fcray-pointer -fdefault-real-8 -fdefault-double-8 -Waliasing \
          -ffree-line-length-none -fno-range-check -fbacktrace -g

# Flags based on performance target
FFLAGS_OPT   = -O2 $(ISA)
FFLAGS_REPRO = -O2 $(ISA)
FFLAGS_DEBUG = -O0 -g -W -fbounds-check -ffpe-trap=invalid,zero,overflow -finit-real=snan
FFLAGS_OPENMP = -fopenmp
FFLAGS_VERBOSE = -Wall -Wextra
FFLAGS_COVERAGE = --coverage

# Macro for C preprocessor
CPPFLAGS := $(INCLUDES)
CPPFLAGS += $(shell nc-config --cflags)

# Base set of C compiler flags
CFLAGS := -g
CFLAGS_OPT   = -O2 $(ISA)
CFLAGS_REPRO = -O2 $(ISA)
CFLAGS_DEBUG = -O0 -g
CFLAGS_OPENMP = -fopenmp
CFLAGS_VERBOSE = -Wall -Wextra
CFLAGS_COVERAGE = --coverage

FFLAGS_TEST := $(FFLAGS_OPT)
CFLAGS_TEST := $(CFLAGS_OPT)

# Linking flags
LDFLAGS :=
LDFLAGS_OPENMP := -fopenmp
LDFLAGS_VERBOSE := -Wl,-V,--verbose,-cref,-M
LDFLAGS_COVERAGE = --coverage

# Libraries (rpath so the executable runs without LD_LIBRARY_PATH)
NF_LIBDIR := $(shell nf-config --prefix)/lib
NC_LIBDIR := $(shell nc-config --libdir)
LIBS := -L$(NF_LIBDIR) -Wl,-rpath,$(NF_LIBDIR) -lnetcdff \
        -L$(NC_LIBDIR) -Wl,-rpath,$(NC_LIBDIR) -lnetcdf \
        -L$(HDF5_ROOT)/lib -Wl,-rpath,$(HDF5_ROOT)/lib -lhdf5_fortran -lhdf5_hl -lhdf5

# Get compile flags based on target macros.
ifdef REPRO
CFLAGS += $(CFLAGS_REPRO)
FFLAGS += $(FFLAGS_REPRO)
else ifdef DEBUG
CFLAGS += $(CFLAGS_DEBUG)
FFLAGS += $(FFLAGS_DEBUG)
else ifdef TEST
CFLAGS += $(CFLAGS_TEST)
FFLAGS += $(FFLAGS_TEST)
else
CFLAGS += $(CFLAGS_OPT)
FFLAGS += $(FFLAGS_OPT)
endif

ifdef OPENMP
CFLAGS += $(CFLAGS_OPENMP)
FFLAGS += $(FFLAGS_OPENMP)
LDFLAGS += $(LDFLAGS_OPENMP)
endif

ifdef VERBOSE
CFLAGS += $(CFLAGS_VERBOSE)
FFLAGS += $(FFLAGS_VERBOSE)
LDFLAGS += $(LDFLAGS_VERBOSE)
endif

ifeq ($(NETCDF),3)
  CPPDEFS += -Duse_LARGEFILE
endif

ifdef COVERAGE
CFLAGS += $(CFLAGS_COVERAGE)
FFLAGS += $(FFLAGS_COVERAGE)
LDFLAGS += $(LDFLAGS_COVERAGE)
endif

LDFLAGS += $(LIBS)

#---------------------------------------------------------------------------
# Suffix rules (the component Makefiles carry explicit rules for every object;
# these are only fall-backs).
RM = rm -f
TMPFILES = .*.m *.B *.L *.i *.i90 *.l *.s *.mod *.opt

.SUFFIXES: .F .F90 .H .L .T .f .f90 .h .i .i90 .l .o .s .opt .x

.f.o:
	$(FC) $(FFLAGS) -c $*.f
.f90.o:
	$(FC) $(FFLAGS) -c $*.f90
.F.o:
	$(FC) $(CPPDEFS) $(FPPFLAGS) $(FFLAGS) -c $*.F
.F90.o:
	$(FC) $(CPPDEFS) $(FPPFLAGS) $(FFLAGS) -c $*.F90
.c.o:
	$(CC) $(CPPDEFS) $(CPPFLAGS) $(CFLAGS) -c $*.c
.F90.i90:
	$(FC) $(CPPDEFS) $(FPPFLAGS) -E -P $*.F90 > $*.i90
