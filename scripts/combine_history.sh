#!/bin/bash
# Recombine FMS I/O-layout pieces (name.nc.0000, .0001, ...) into single files name.nc, in place, for each DIR.
# Usage: combine_history.sh DIR [DIR ...]  (env NPAR, default 16; FULL_VERIFY=1 forces the bit-for-bit check)
#  - land files (compressed axis) are combined with combine-ncc, all others with mppnccombine (FRE-NCtools);
#  - files whose pieces hold different variables (sections straddling processor boundaries, e.g. Drake Passage)
#    are left as pieces: mppnccombine silently corrupts them;
#  - the first time a file type appears with a given piece layout (variables, dimension sizes except time,
#    decomposition, compressed land index), the combined file is checked bit for bit against all its pieces
#    (verify_combine.py) and the layout fingerprint is recorded in $SIGDIR. Later files of the same type and
#    layout get a minimal check (combiner succeeded, output non-empty, same variable set as the pieces): the
#    combiners are deterministic, so a layout combined correctly once is combined correctly again.
#  - pieces are deleted only if the check passes; otherwise the combined file is removed and the pieces are kept.
BIN=/glade/work/pavelp/FRE-NCtools/bin
NPAR=${NPAR:-16}
HERE=$(cd "$(dirname "$0")" && pwd)
SIGDIR=${SIGDIR:-/glade/work/pavelp/CM4_work/verified_layouts}; mkdir -p $SIGDIR
module load conda >/dev/null 2>&1; conda activate npl >/dev/null 2>&1
python -c 'import netCDF4' 2>/dev/null || { echo "COMBINE SKIPPED: no python netCDF4 for verification; all pieces kept"; exit 1; }
varset() { ncdump -h $1 2>/dev/null | grep -E '^\s+(float|double|int|short|byte|char|int64) ' | sed 's/(.*//' | sort | md5sum; }
layout() {   # fingerprint of the piece layout, independent of the year and of the number of time records
  for p in "$@"; do ncdump -h $p 2>/dev/null | grep -E '^\s+[A-Za-z_][A-Za-z0-9_]* = [0-9]+ ;|^\s+(float|double|int|short|byte|char|int64) |domain_decomposition|:compress'
    [ -n "$(ncdump -h $p | grep ':compress')" ] && ncdump -v $(ncdump -h $p | grep ':compress' | head -1 | sed 's/^\s*//; s/:.*//') $p | sed -n '/^data:/,$p'
  done | md5sum | cut -c1-32; }
combine_one() {
  out=$1; pieces=$(ls $out.[0-9][0-9][0-9][0-9] 2>/dev/null); first=$(echo $pieces | cut -d' ' -f1)
  [ -z "$pieces" ] && return   # nothing to do (never touch an output whose pieces are gone: it was verified)
  if [ $(for p in $pieces; do varset $p; done | sort -u | wc -l) -gt 1 ]; then
    echo "LEFT AS PIECES: $out (pieces hold different variables)"; return; fi
  # an output file next to its pieces was never verified (e.g. left by a job killed at its time limit): remove it,
  # since mppnccombine/combine-ncc refuse to overwrite an existing file
  rm -f $out
  if $BIN/is-compressed $first >/dev/null 2>&1; then cmd="$BIN/combine-ncc $pieces $out"
  else cmd="$BIN/mppnccombine -64 $out $pieces"; fi
  key=$(basename $out | sed -E 's/^[0-9]{8}\.//; s/_[0-9]{4}_[0-9]{2}\./_YYYY_MM./'); sig=$(layout $pieces)
  known=0; [ -z "${FULL_VERIFY:-}" ] && grep -qx "$sig" $SIGDIR/$key 2>/dev/null && known=1
  if $cmd > $out.combine_log 2>&1 && [ -s $out ] && ! grep -q ERROR $out.combine_log && [ "$(varset $out)" = "$(varset $first)" ]; then
    if [ $known = 1 ]; then
      echo "known layout $sig, minimal check passed" >> $out.combine_log; rm -f $pieces $out.combine_log; return; fi
    if python $HERE/verify_combine.py $out $pieces >> $out.combine_log 2>&1; then
      echo "$sig" >> $SIGDIR/$key; echo "NEW LAYOUT VERIFIED BIT FOR BIT: $key"; rm -f $pieces $out.combine_log; return; fi
  fi
  echo "COMBINE FAILED OR NOT VERIFIED: $out (pieces kept; see $out.combine_log)"
  [ -n "$(ls $out.[0-9][0-9][0-9][0-9] 2>/dev/null)" ] && rm -f $out   # remove only while all pieces still exist
}
export -f combine_one varset layout; export BIN HERE SIGDIR
for d in "$@"; do
  # one combine job per directory at a time: a second job on the same year could delete the first one's output
  [ -d $d ] || continue
  exec 9>$d/.combine.lock; flock -n 9 || { echo "SKIPPED $d: another combine job is working on it"; continue; }
  ls $d/*.nc.[0-9][0-9][0-9][0-9] 2>/dev/null | sed 's/\.[0-9]\{4\}$//' | sort -u | xargs -P $NPAR -I{} bash -c "combine_one {}"
done
