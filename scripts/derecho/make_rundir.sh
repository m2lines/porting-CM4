#!/bin/bash
# Create a CM4 (C96 atmosphere + OM4p25 ocean) run directory for a given processor layout on NCAR Derecho.
#
# usage: make_rundir.sh NAME ATM_LX ATM_LY ICE_LX ICE_LY OCN_LX OCN_LY DAYS WALLTIME
#   atmosphere ranks = 6*ATM_LX*ATM_LY   (land uses the same layout; sea ice runs on the
#                                         atmosphere ranks with layout ICE_LX x ICE_LY)
#   ocean ranks      = OCN_LX*OCN_LY minus land-only blocks (mask table made here)
# Environment overrides: EXE=<cm4.x>  ENVF=<platform .env>  ACCOUNT=<PBS project>  QUEUE=<queue>
#                        TPN=<MPI ranks per node>  MEM=<GB per node, e.g. 480GB for large-memory nodes>
#                        RUNROOT=<parent dir of run dirs> (not WORK: NCAR sets WORK=/glade/work/$USER)
#                        MONTHS=<model months, added to DAYS; default 0>
#                        RESTART_DIR=<dir with combined restarts>: start from these restarts; every restart
#                                    file of the public runDir is removed from INPUT first
#                        DIAG_TABLE=<diag_table to use> (default: scripts/diag_table.snap4h)
#                        RESTART_INTERVAL=y,mo,d,h,m,s: intermediate restarts (coupler_nml restart_interval)
#                        COMPAT_MOM_OVERRIDE=<file>: MOM6 compat override to use with COMPAT2018 (default MOM_override.compat2018;
#                                    MOM_override.compat2018_mom6dev for MOM6 dev/gfdl)
#                        NO_WETDEP_FIX=1: do not copy &wetdep_nml to &atmos_tracer_utilities_nml (see below)
#                        OCEAN_STATS_HOURS=<h>: write ocean.stats every h hours (default 6, like seaice.stats;
#                                    GFDL's runDir writes it every 30 days)
#                        OM4_PARAMS=<OM4_025 dir>: take MOM_input and SIS_input from MOM6-examples ice_ocean_SIS2/OM4_025
#                                    (the commit matching our MOM6), MOM_override = GFDL CM4 lines + OM4_MOM_OVERRIDE
#                                    (default scripts/MOM_override.cm4_with_om4025), SIS_override = GFDL's (empty).
#                                    Replaces the MOM/SIS compat files of COMPAT2018 (its data_override flag still applies).
#                        COMPAT2018=1: reproduce the 2018 GFDL code behaviour (scripts/MOM_override.compat2018,
#                                    SIS_override.compat2018 appended; data_override reproduce_null_char_bug)
# Everything is a link to GFDL's runDir except: input.nml, diag_table, INPUT/MOM_input,
# INPUT/MOM_layout, INPUT/SIS_layout, INPUT/mask_table.*, run.pbs (and the override files with COMPAT2018).
set -e
NAME=$1 ALX=$2 ALY=$3 ILX=$4 ILY=$5 OLX=$6 OLY=$7 DAYS=$8 WALL=$9
[ -n "$WALL" ] || { sed -n '2,13p' $0; exit 1; }
G=/glade/work/pavelp/CM4_data/runDir
S=/glade/work/pavelp/CM4_work/scripts
EXE=${EXE:-/glade/work/pavelp/CM4/exec.derecho-intel2023_craympich.prod-openmp/cm4.x}
ENVF=${ENVF:-/glade/work/pavelp/CM4/exec/templates/derecho/intel2023_craympich.env}
ACCOUNT=${ACCOUNT:-CESM0019}
QUEUE=${QUEUE:-main}
PY=/glade/u/apps/opt/conda/envs/npl-2025b/bin/python
RUNROOT=${RUNROOT:-/glade/derecho/scratch/pavelp/CM4_work}
W=$RUNROOT/$NAME

[ -e $W ] && { echo "$W exists"; exit 1; }
[ $((ILX*ILY)) -eq $((6*ALX*ALY)) ] || { echo "ice layout must have 6*ALX*ALY PEs"; exit 1; }
mkdir -p $W/INPUT $W/RESTART
cd $W
ln -s $G/field_table $G/data_table .
ln -s $EXE .
cp ${DIAG_TABLE:-$S/diag_table.snap4h} diag_table
ln -s $G/INPUT/* INPUT/
rm -f INPUT/MOM_input INPUT/MOM_layout INPUT/SIS_layout INPUT/input.nml

# restarts: replace every restart of the public runDir by the given set (no stale restart may remain)
isres() { case $1 in coupler.res|landuse.res|*.res.nc|*.res.tile[1-6].nc|*.res_[0-9]*.nc) return 0;; esac; return 1; }
if [ -n "$RESTART_DIR" ]; then
  for f in INPUT/*; do isres $(basename $f) && rm $f; done
  n=0; for f in $RESTART_DIR/*; do isres $(basename $f) && { ln -s $f INPUT/; n=$((n+1)); }; done
  [ -e INPUT/coupler.res ] || { echo "no coupler.res in $RESTART_DIR"; exit 1; }
  echo "linked $n restart files from $RESTART_DIR (date: $(sed -n 3p INPUT/coupler.res | awk '{print $1"-"$2"-"$3}'))"
fi

# 2018 compatibility switches (MOM6/SIS2 parameters that did not exist in the 2018 code)
if [ -n "$OM4_PARAMS" ]; then
  rm -f INPUT/MOM_override INPUT/SIS_override INPUT/SIS_input
  cat $G/INPUT/MOM_override ${OM4_MOM_OVERRIDE:-$S/MOM_override.cm4_with_om4025} > INPUT/MOM_override
  cp $G/INPUT/SIS_override INPUT/SIS_override
  cp $OM4_PARAMS/SIS_input INPUT/SIS_input
elif [ -n "$COMPAT2018" ]; then
  for m in MOM SIS; do
    rm -f INPUT/${m}_override
    f=$S/${m}_override.compat2018; [ $m = MOM ] && [ -n "$COMPAT_MOM_OVERRIDE" ] && f=$COMPAT_MOM_OVERRIDE
    cat $G/INPUT/${m}_override $f > INPUT/${m}_override
  done
fi
# ocean.stats every OCEAN_STATS_HOURS hours (MOM6 ENERGYSAVEDAYS; diagnostics only, does not change the solution)
OSH=${OCEAN_STATS_HOURS:-6}
[ -L INPUT/MOM_override ] && { rm INPUT/MOM_override; cp $G/INPUT/MOM_override INPUT/MOM_override; }
ESD=$(awk -v h=$OSH 'BEGIN{printf "%.12g", h/24}')
if command grep -q '^#override ENERGYSAVEDAYS' INPUT/MOM_override; then
  sed -i "s|^#override ENERGYSAVEDAYS.*|#override ENERGYSAVEDAYS = $ESD  ! ocean.stats every $OSH h (GFDL runDir: 30 days)|" INPUT/MOM_override
else
  echo "#override ENERGYSAVEDAYS = $ESD  ! ocean.stats every $OSH h" >> INPUT/MOM_override
fi
# Restarts written by GFDL's 2018 SIS2: its stored checksums of edge (symmetric) fields such as sym_u_ice_C
# include the periodic duplicate column (1441 columns), SIS2-2022 sums 1440 columns when reading, so the
# check always fails although the data are identical (verified with combine_restarts.py: all checksums match).
if [ -n "$RESTART_DIR" ]; then
  [ -L INPUT/SIS_override ] && { rm INPUT/SIS_override; cp $G/INPUT/SIS_override INPUT/SIS_override; }
  printf '%s\n' '! restart from GFDL 2018 files: checksum convention for symmetric fields differs (see make_rundir.sh)' \
                'RESTART_CHECKSUMS_REQUIRED = False' >> INPUT/SIS_override
fi

# ocean: mask table for this layout (same algorithm as GFDL's tables)
MT=$($PY -I $S/make_mask_table.py $G/INPUT/topog.nc $OLX $OLY INPUT | awk '{print $1}')
MT=$(basename $MT)
NOCN=$(( OLX*OLY - $(head -1 INPUT/$MT) ))
NATM=$(( 6*ALX*ALY ))

# MOM_input: 2 parameters obsolete in MOM6-2022 (FATAL otherwise)
cp ${OM4_PARAMS:-$G/INPUT}/MOM_input INPUT/
sed -i -e 's/^MIN_Z_DIAG_INTERVAL/!&/' -e 's/^Z_OUTPUT_GRID_FILE/!&/' INPUT/MOM_input
cat > INPUT/MOM_layout <<EOF
#override IO_LAYOUT = 1,1
#override LAYOUT    = $OLX,$OLY
#override MASKTABLE = $MT
EOF
cat > INPUT/SIS_layout <<EOF
#override IO_LAYOUT = 1,1
#override LAYOUT    = $ILX,$ILY
EOF

# restart flag: 'r' if the ocean restart is present, else 'n' (initialise from INPUT data)
RF=n; [ -e INPUT/MOM.res.nc ] && RF=r

# input.nml from GFDL's template, placeholders filled in; 1 OpenMP thread
sed -e "s/\$restart_flag/$RF/" \
    -e "s/\$nxblock/1/" -e "s/\$nyblock/1/" \
    -e "s/\$months/${MONTHS:-0}/" -e "s/\$days/$DAYS/" \
    -e "s/\$ocn_ranks/$NOCN/" -e "s/\$atm_ranks/$NATM/" -e "s/\$atmos_threads/1/" \
    -e "s/\$atm_layout/$ALX,$ALY/" -e "s/\$atm_io_layout/1,1/" \
    -e "s/\$lnd_layout/$ALX,$ALY/" -e "s/\$lnd_io_layout/1,1/" \
    -e "s/^\( *\)ncores_per_node/\1!ncores_per_node/" \
    -e "s/use_hyper_thread *= *\.T\./use_hyper_thread=.false./" \
    $G/input.nml.unexpanded > input.nml
if command grep -n '\$' input.nml; then echo "unfilled placeholders in input.nml"; exit 1; fi
# atmos_phys renamed wetdep_nml to atmos_tracer_utilities_nml in 2019 (commit 434414cc). FMS ignores namelist groups
# no code reads, so with the 2022 code GFDL's "&wetdep_nml drydep_exp=.true." was silently lost: dry deposition then
# removes k*tracer per step instead of tracer*(1-exp(-k*dt))/dt, ~25% faster over ocean (sea-salt AOD -20%).
# Repeat the group under its new name (set NO_WETDEP_FIX=1 to reproduce the earlier Derecho runs).
if [ -z "$NO_WETDEP_FIX" ] && command grep -q '^ *&wetdep_nml' input.nml && ! command grep -q '^ *&atmos_tracer_utilities_nml' input.nml; then
  sed -n '/^ *&wetdep_nml/,/^ *\//p' input.nml | sed 's/&wetdep_nml/\&atmos_tracer_utilities_nml/' >> input.nml
  command grep -A3 '&atmos_tracer_utilities_nml' input.nml | command grep -q 'drydep_exp *= *\.true\.' || { echo "atmos_tracer_utilities_nml edit failed"; exit 1; }
fi
if [ -n "$RESTART_INTERVAL" ]; then   # intermediate restarts, e.g. RESTART_INTERVAL=0,6,0,0,0,0 (y,mo,d,h,m,s)
  sed -i "/^ *&coupler_nml/a\        restart_interval = $RESTART_INTERVAL," input.nml
fi
if [ -n "$COMPAT2018" ]; then   # GFDL's 2018 FMS read data_override grids with mpp_io (and its bug)
  if command grep -q '^ *&data_override_nml' input.nml; then
    sed -i '/^ *&data_override_nml/a\        reproduce_null_char_bug = .true.' input.nml
  else
    printf ' &data_override_nml\n        reproduce_null_char_bug = .true.\n/\n' >> input.nml
  fi
  command grep -A2 '&data_override_nml' input.nml | command grep -q reproduce_null_char_bug || { echo "data_override_nml edit failed"; exit 1; }
fi

NTASKS=$((NATM+NOCN))
# Whole nodes (128 cores): NODES = ceil(ranks/128); fewer than 128 ranks per node only to fit the rank count
# (e.g. 351 ranks -> 3 nodes x 117).  Override with TPN=...
NODES=$(( (NTASKS+127)/128 ))
TPN=${TPN:-$(( (NTASKS+NODES-1)/NODES ))}
NODES=$(( (NTASKS+TPN-1)/TPN ))
SEL="select=$NODES:ncpus=128:mpiprocs=$TPN:ompthreads=1"
[ -n "$MEM" ] && SEL="$SEL:mem=$MEM"
cat > run.pbs <<EOF
#!/bin/bash
#PBS -N $NAME
#PBS -A $ACCOUNT
#PBS -q $QUEUE
#PBS -l $SEL
#PBS -l walltime=$WALL
#PBS -j oe
#PBS -o $W/
# CM4 test: atmosphere $NATM ranks (layout $ALX,$ALY x 6 tiles; ice $ILX x $ILY),
#           ocean $NOCN ranks (layout $OLX,$OLY, $MT), $DAYS model days, no OpenMP.
source \$MODULESHOME/init/bash
source $ENVF
ulimit -s unlimited
export OMP_NUM_THREADS=1
cd $W
lscpu | grep "Model name"; ls -l \$(readlink -f cm4.x)
mpiexec -n $NTASKS -ppn $TPN --cpu-bind core ./cm4.x
EOF
echo "$NAME: nodes=$NODES atm=$NATM ($ALX,$ALY) ice=($ILX,$ILY) ocn=$NOCN ($OLX,$OLY) tasks=$NTASKS on $NODES nodes x $TPN months=${MONTHS:-0} days=$DAYS restart=$RF account=$ACCOUNT"
