#!/usr/bin/env bash
# Run the CONN ROI-to-ROI practice analysis on the fMRIPrep output of the Princeton dataset.
#   1. make_conn_covariates.py (conda env "mri") writes covariate text files from the fMRIPrep confounds
#   2. matlab -batch runs conn_princeton_batch.m with CONN 25.b + SPM25 on the path
# Everything is logged to derivatives/conn_princeton_<date>_<time>.log.
# Usage: bash practice/conn/run_conn_princeton.sh   (e.g. inside tmux; takes a while)
#        CONN_STEPS=qc bash practice/conn/run_conn_princeton.sh   (QC only, on the existing project;
#        CONN_STEPS is read by conn_princeton_batch.m: "main", "qc" or the default "main,qc")
set -euo pipefail

DERIV="/media/user/Data Disk/practice/princeton/derivatives"
FMRIPREP="$DERIV/fmriprep-25.2.8"
CONN_DIR="${CONN_DIR:-$HOME/software/conn25b}"
SPM_DIR="${SPM_DIR:-$HOME/software/spm25.01.02}"
PYTHON="${PYTHON:-$HOME/miniforge3/envs/mri/bin/python}"
MATLAB="${MATLAB:-/usr/local/bin/matlab}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

die() { echo "ERROR: $*" >&2; exit 1; }

# ---- pre-flight -------------------------------------------------------------------------------
[[ -d "$FMRIPREP/sub-001" ]] \
    || die "fMRIPrep output not found at $FMRIPREP/sub-001. Run practice/scripts/run_fmriprep_princeton.sh first."
func="$FMRIPREP/sub-001/ses-01/func"
anat="$FMRIPREP/sub-001/ses-01/anat"
space="space-MNI152NLin2009cAsym_res-2"
missing=()
for run in task-story_run-01 task-story_run-02 task-story_run-03 task-story_run-04 task-faces_run-01; do
    for f in "$func/sub-001_ses-01_${run}_${space}_desc-preproc_bold.nii.gz" \
             "$func/sub-001_ses-01_${run}_desc-confounds_timeseries.tsv"; do
        [[ -f "$f" ]] || missing+=("$f")
    done
done
for suffix in desc-preproc_T1w label-GM_probseg label-WM_probseg label-CSF_probseg; do
    f="$anat/sub-001_ses-01_${space}_${suffix}.nii.gz"
    [[ -f "$f" ]] || missing+=("$f")
done
if (( ${#missing[@]} )); then
    printf 'ERROR: fMRIPrep output is incomplete (has fMRIPrep finished?). Missing:\n' >&2
    printf '  %s\n' "${missing[@]}" >&2
    exit 1
fi
[[ -f "$CONN_DIR/conn.m" ]] || die "CONN not found: $CONN_DIR (set CONN_DIR)"
[[ -f "$SPM_DIR/spm.m" ]]   || die "SPM not found: $SPM_DIR (set SPM_DIR)"
[[ -x "$PYTHON" ]]          || die "python of the mri env not found: $PYTHON (set PYTHON)"
[[ -x "$MATLAB" ]]          || die "matlab not found: $MATLAB (set MATLAB)"

LOG="$DERIV/conn_princeton_$(date +%Y%m%d_%H%M).log"
echo "log: $LOG"

# ---- run (both steps into one log) ------------------------------------------------------------
{
    echo "=== $(date -Is) make_conn_covariates.py"
    "$PYTHON" "$HERE/make_conn_covariates.py"
    echo "=== $(date -Is) CONN batch"
    "$MATLAB" -batch "addpath('$SPM_DIR'); addpath('$CONN_DIR'); run('$HERE/conn_princeton_batch.m')"
    echo "=== $(date -Is) done"
} 2>&1 | tee "$LOG"
