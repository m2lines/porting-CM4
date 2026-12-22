#!/bin/bash
# Create a run directory from piControl-template (configuration, INPUT links, batch scripts, run.config).
# Usage: new_run.sh RUNDIR ACCOUNT [NYEARS=20] [YEARS_PER_JOB=2] [KEEP_EVERY=5]
# Emulator output (history_high_freq) goes to Skipjack .../CM4_high_frequency_output/<run name>, monthly 3D ocean
# (history_monthly3d) to .../CM4_monthly_output/<run name>, daily 3D ocean (history_daily) to .../CM4_daily_output/<run name>;
# NO_GLOBUS=1 keeps everything on Derecho. The streams and destinations are an example: adapt them in run.config to your diag_table.
#   then:  cd RUNDIR; edit run.config if needed; qsub run.pbs
set -euo pipefail
TEMPLATE=$(cd "$(dirname "$0")/.." && pwd)
RUN=$1; ACCOUNT=$2; NAME=$(basename "$RUN"); NYEARS=${3:-20}; YPJ=${4:-2}; KEEP=${5:-5}
[ -e "$RUN" ] && { echo "$RUN exists"; exit 1; }
HF=/ssci-laure-zanna/CM4_high_frequency_output/$NAME; M3=/ssci-laure-zanna/CM4_monthly_output/$NAME; D3=/ssci-laure-zanna/CM4_daily_output/$NAME
[ "${NO_GLOBUS:-0}" = 1 ] && { HF=""; M3=""; D3=""; }
mkdir -p "$RUN"/{RESTART,restarts,logs}; RUN=$(cd "$RUN" && pwd)
cp -a "$TEMPLATE"/{INPUT,input.nml,diag_table,field_table,data_table,cm4.x} "$RUN"/
cp "$TEMPLATE"/scripts/{combine_history.sh,verify_combine.py,transfer.sh} "$RUN"/
sed -e "s|@ACCOUNT@|$ACCOUNT|; s|@NAME@|$NAME|; s|@LOGS@|$RUN/logs/|" "$TEMPLATE"/scripts/run.pbs > "$RUN"/run.pbs
sed -e "s|@ACCOUNT@|$ACCOUNT|; s|@NAME@|${NAME}_combine|; s|@LOGS@|$RUN/logs/|" "$TEMPLATE"/scripts/combine.pbs > "$RUN"/combine.pbs
cat > "$RUN"/run.config <<CFG
# Read by run.pbs, combine.pbs and transfer.sh at the start of every job; can be edited while the run is going.
NYEARS=$NYEARS              # total number of one-year segments
YEARS_PER_JOB=$YPJ         # segments per 12-hour job (one year takes ~4.7 h on 16 nodes with emulator output)
KEEP_EVERY=$KEEP           # keep every KEEP_EVERY-th restart; the others are deleted once the next one exists
SEG_MONTHS=12           # segment length (short tests: SEG_MONTHS=0 SEG_DAYS=2)
SEG_DAYS=0
MIN_FREE_TIB=5          # stop cleanly before a segment if less is free on scratch (a year needs ~1 TB, ~2 TB while combining)

# Output streams: run.pbs sorts every output file by name (extended regular expressions); everything else -> history/
# These streams match diag_table.CM4.essentials + emulators; which ones you need depends on the application.
# To drop a stream: leave DAILY3D_PATTERN empty, or set another pattern to one that matches no file (e.g. 'NONE'; an empty
# HIGH_FREQ/MONTHLY3D pattern would match everything). An empty destination keeps the stream on Derecho.
HIGH_FREQ_PATTERN='ocean_6hourly|ocean_5daily|ice_6hourly|ice_5daily|full_state|fluxes_2d|tendencies_3d|aerosol_budget|[0-9]{8}\.scalar_'
MONTHLY3D_PATTERN='\.ocean_month_(z|rho2)\.nc'
DAILY3D_PATTERN='\.ocean_daily_z_'   # daily 3D ocean on z -> history_daily

# Globus copies to Skipjack (JHU) after combining; empty destination = keep on Derecho
GLOBUS_SRC=d33b3614-6d04-11e5-ba46-22000b92c6ec   # NCAR GLADE
GLOBUS_DST=bdb9634b-c20e-4611-badc-0131113594fd   # Skipjack SSCI Scratch
DST_HIGH_FREQ=$HF
DST_MONTHLY3D=$M3
DST_DAILY3D=$D3
CFG
echo "created $RUN (account $ACCOUNT, $NYEARS segments, $YPJ per job, restarts kept every $KEEP; Skipjack: ${HF:-none}). Start: cd $RUN; qsub run.pbs"
