#!/bin/bash
# Copy SUBDIR/<YEAR> to Skipjack with Globus, wait for it, and delete the local copy once it is safely there.
#   ./transfer.sh YEAR SUBDIR DSTPATH    e.g. ./transfer.sh 0160 history_high_freq /ssci-laure-zanna/CM4_high_frequency_output/CTRL
# The local copy is deleted only after Globus reports SUCCEEDED (checksum-verified) and the destination has the same
# file names and sizes. Any failure (Skipjack unreachable, submit error/timeout, task FAILED, file list differs) is
# retried every RETRY seconds (default 600) until DEADLINE (epoch seconds; combine.pbs sets it to the end of its
# walltime minus 10 min; default: 5 h from now). A task still running is waited on, not resubmitted.
# If still not done at DEADLINE, local data are kept and a "NOT FINISHED" line is written: handle that year by hand.
# Empty DSTPATH: data stay on Derecho. Endpoints GLOBUS_SRC, GLOBUS_DST from run.config.
set -u
source ./run.config
G=/glade/work/pavelp/globus-cli/bin/globus; RETRY=${RETRY:-600}; DEADLINE=${DEADLINE:-$(( $(date +%s) + 18000 ))}
Y=$1; SUB=$2; DST=${3:-}; D=$PWD/$SUB/$Y; R=$DST/$Y
[ -z "$DST" ] && { echo "transfer $SUB $Y: no destination set, data stay here"; exit 0; }
[ -d $D ] || exit 0
ls $D | grep -q '\.nc\.[0-9]\{4\}$' && { echo "transfer $SUB $Y: NOT FINISHED - uncombined pieces left, nothing sent"; exit 1; }
left() { echo $(( DEADLINE - $(date +%s) )); }
retry() { echo "transfer $SUB $Y: $1 at $(date); retry in $((RETRY/60)) min"
          [ $(left) -gt $RETRY ] || { echo "transfer $SUB $Y: NOT FINISHED - $1; deadline reached, local data kept"; exit 1; }
          sleep $RETRY; }

task=""
while true; do
  if [ -z "$task" ]; then
    # create DST and all its parents on Skipjack (globus mkdir makes one level only)
    q=""; for part in $(echo "$DST" | tr '/' ' '); do q="$q/$part"
      $G ls $GLOBUS_DST:$q >/dev/null 2>&1 || $G mkdir $GLOBUS_DST:$q >/dev/null 2>&1; done
    $G ls $GLOBUS_DST:$DST >/dev/null 2>&1 || { retry "cannot reach $DST on Skipjack"; continue; }
    task=$($G transfer $GLOBUS_SRC:$D $GLOBUS_DST:$R --recursive --sync-level checksum --verify-checksum --notify off \
           --label "$(basename $PWD) $SUB $Y" --jmespath task_id -F unix 2>/dev/null) || { task=""; retry "Globus submit failed"; continue; }
    echo "transfer $SUB $Y: Globus task $task submitted $(date)"
  fi
  w=$(( $(left) > 60 ? $(left) : 60 ))
  $G task wait $task --timeout $w --polling-interval 60 >/dev/null 2>&1
  status=$($G task show $task --jmespath status -F unix 2>/dev/null)
  case "$status" in
    SUCCEEDED) ;;
    ACTIVE|INACTIVE) [ $(left) -gt 60 ] && continue
       echo "transfer $SUB $Y: NOT FINISHED - Globus task $task still $status at deadline $(date); local data kept"; exit 1 ;;
    FAILED) task=""; retry "Globus task FAILED"; continue ;;
    *) retry "cannot read status of task $task"; continue ;;
  esac
  # names + sizes must match before deleting (a Globus ls call occasionally returns nothing: retry)
  for try in 1 2 3 4 5; do
    diff <(cd $D && find . -maxdepth 1 -type f ! -name '.*' -printf '%f %s\n' | sort) \
         <($G ls -F json $GLOBUS_DST:$R/ 2>/dev/null | python3 -c "import json,sys; [print(e['name'],e['size']) for e in json.load(sys.stdin)['DATA'] if e['type']=='file']" 2>/dev/null | sort) >/dev/null \
      && { rm -rf $D; echo "transfer $SUB $Y: verified on $R, local $SUB/$Y deleted $(date)"; exit 0; }
    sleep 60
  done
  task=""; retry "Globus SUCCEEDED but file list on $R differs (resubmitting sync)"
done
