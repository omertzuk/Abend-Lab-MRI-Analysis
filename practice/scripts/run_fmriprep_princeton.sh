#!/usr/bin/env bash
# Run fMRIPrep (Docker) on the public Princeton practice dataset, one subject.
# Meant to be started by hand, e.g. inside tmux:  bash practice/scripts/run_fmriprep_princeton.sh
#
# docker run flags:
#   --rm                         remove the container when it exits
#   -u "$(id -u):$(id -g)"       run as the current user so outputs are not owned by root
#   -v "$BIDS":/data:ro          raw BIDS dataset, mounted read-only
#   -v "$OUT":/out               where fMRIPrep writes its derivatives
#   -v "$WORK":/work             scratch/intermediate files (can be deleted after a successful run)
#   -v "$LICENSE":...:ro         FreeSurfer licence, needed even without recon-all
#   -v "$TFLOW":/opt/templateflow  persistent TemplateFlow cache so templates download only once
#   -e TEMPLATEFLOW_HOME=...     tell TemplateFlow inside the container to use that cache
#
# fMRIPrep arguments:
#   /data /out participant       BIDS root, output dir, analysis level
#   --participant-label "$SUB"   process only this subject (without the "sub-" prefix)
#   -w /work                     working directory (the mounted $WORK)
#   --fs-license-file ...        path to the FreeSurfer licence inside the container
#   --output-spaces ...          resample BOLD to MNI152NLin2009cAsym at 2 mm and to native T1w space
#   --fs-no-reconall             skip FreeSurfer surface reconstruction (much faster; no surfaces)
#   --nthreads "$NTHREADS"       maximum number of threads across all processes
#   --mem-mb "$MEM_MB"           upper memory limit in MB for the workflow scheduler
#   --notrack                    do not send usage statistics
#   2>&1 | tee LOG               show output and also save it to a timestamped log next to $OUT
set -euo pipefail

IMAGE=nipreps/fmriprep:25.2.8
BIDS="/media/user/Data Disk/practice/princeton/rawdata"
OUT="/media/user/Data Disk/practice/princeton/derivatives/fmriprep-25.2.8"
WORK="/media/user/Data Disk/_work/princeton-fmriprep-25.2.8"
TFLOW="/media/user/Data Disk/_templateflow"
LICENSE="/media/user/Data Disk/MDMA/license.txt"
SUB=001
NTHREADS=$(( $(nproc) - 4 ))
if (( NTHREADS < 1 )); then NTHREADS=1; fi
MEM_MB=$(( $(awk '/^MemTotal:/ {print $2}' /proc/meminfo) * 8 / 10 / 1024 ))

DATA_DISK="/media/user/Data Disk"
MIN_FREE_GB=60

die() { echo "ERROR: $*" >&2; exit 1; }

# ---- pre-flight checks ------------------------------------------------------
command -v docker >/dev/null 2>&1 || die "docker is not installed or not on PATH."
docker info >/dev/null 2>&1 \
    || die "cannot reach the Docker daemon without sudo. Add yourself to the docker group (sudo usermod -aG docker \"$USER\", then log out and in) or check that the daemon is running."

docker image inspect "$IMAGE" >/dev/null 2>&1 || {
    echo "Docker image $IMAGE is not present. Pull it first with:" >&2
    echo "  docker pull $IMAGE" >&2
    exit 1
}

[[ -f "$LICENSE" ]] || die "FreeSurfer licence not found: $LICENSE"
[[ -f "$BIDS/dataset_description.json" ]] || die "not a BIDS dataset (no dataset_description.json): $BIDS"
[[ -d "$DATA_DISK" ]] || die "Data Disk not mounted: $DATA_DISK"

free_gb=$(df --output=avail -BG "$DATA_DISK" | tail -n 1 | tr -dc '0-9')
(( free_gb >= MIN_FREE_GB )) \
    || die "only ${free_gb} GB free on $DATA_DISK; at least ${MIN_FREE_GB} GB needed."

mkdir -p "$OUT" "$WORK" "$TFLOW"

LOG="$OUT/../fmriprep_sub-${SUB}_$(date +%Y%m%d_%H%M).log"
echo "fMRIPrep $IMAGE | sub-$SUB | ${NTHREADS} threads | ${MEM_MB} MB | ${free_gb} GB free"
echo "log: $LOG"

# ---- run ----------------------------------------------------------------------
docker run --rm -u "$(id -u):$(id -g)" \
  -v "$BIDS":/data:ro -v "$OUT":/out -v "$WORK":/work \
  -v "$LICENSE":/opt/freesurfer/license.txt:ro \
  -v "$TFLOW":/opt/templateflow -e TEMPLATEFLOW_HOME=/opt/templateflow \
  "$IMAGE" /data /out participant --participant-label "$SUB" \
  -w /work --fs-license-file /opt/freesurfer/license.txt \
  --output-spaces MNI152NLin2009cAsym:res-2 T1w \
  --fs-no-reconall --nthreads "$NTHREADS" --mem-mb "$MEM_MB" --notrack \
  2>&1 | tee "$LOG"
