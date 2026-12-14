#!/usr/bin/env python
"""Write CONN first-level covariate files from fMRIPrep confounds (practice dataset).

For every BOLD run's *_desc-confounds_timeseries.tsv this writes plain-text files (no header,
one row per volume, space-separated) named <run>_<covariate>.txt:

    realignment             trans_x trans_y trans_z rot_x rot_y rot_z      (6 columns)
    framewise_displacement  framewise_displacement                         (1 column)
    tcompcor                all t_comp_cor_NN columns
    cosine                  all cosineNN columns (fMRIPrep's discrete cosine high-pass basis)
    nonsteady               all non_steady_state_outlierNN columns, or one column of zeros if none

NaN is only allowed in the first row (fMRIPrep leaves derivatives such as framewise_displacement
undefined for volume 0); it is replaced by 0. Any other NaN is an error.

Reads the fMRIPrep folder only; writes only into the output folder.
Run with the "mri" conda env:  python make_conn_covariates.py [--fmriprep-func DIR] [--out DIR]
"""
import argparse
import re
import sys
from pathlib import Path

import numpy as np
import pandas as pd

DERIV = Path("/media/user/Data Disk/practice/princeton/derivatives")
DEFAULT_FUNC = DERIV / "fmriprep-25.2.8" / "sub-001" / "ses-01" / "func"
DEFAULT_OUT = DERIV / "conn_covariates" / "sub-001" / "ses-01"

SUFFIX = "_desc-confounds_timeseries.tsv"
REALIGNMENT = ["trans_x", "trans_y", "trans_z", "rot_x", "rot_y", "rot_z"]
# fMRIPrep names these t_comp_cor_00, cosine00, non_steady_state_outlier00 (an optional "_"
# before the number is accepted as well).
PATTERNS = {
    "tcompcor": re.compile(r"^t_comp_cor_?\d+$"),
    "cosine": re.compile(r"^cosine_?\d+$"),
    "nonsteady": re.compile(r"^non_steady_state_outlier_?\d+$"),
}


def matching(columns, name):
    return sorted(c for c in columns if PATTERNS[name].match(c))


def covariates(tsv):
    """Return {covariate name: 2D array (volumes x columns)} for one confounds file."""
    df = pd.read_csv(tsv, sep="\t")
    missing = [c for c in REALIGNMENT + ["framewise_displacement"] if c not in df.columns]
    if missing:
        raise ValueError(f"{tsv.name}: missing columns {missing}")
    sets = {
        "realignment": REALIGNMENT,
        "framewise_displacement": ["framewise_displacement"],
        "tcompcor": matching(df.columns, "tcompcor"),
        "cosine": matching(df.columns, "cosine"),
    }
    for name in ("tcompcor", "cosine"):
        if not sets[name]:
            raise ValueError(f"{tsv.name}: no {name} columns found")

    out = {}
    for name, cols in sets.items():
        arr = df[cols].to_numpy(dtype=float, copy=True)   # pandas 3 may return a read-only view
        arr[0] = np.nan_to_num(arr[0], nan=0.0)          # first row only
        if np.isnan(arr).any():
            rows = sorted(set(np.where(np.isnan(arr))[0]))
            raise ValueError(f"{tsv.name}: NaN in {name} beyond the first row (rows {rows[:10]})")
        out[name] = arr
    ns_cols = matching(df.columns, "nonsteady")
    out["nonsteady"] = (df[ns_cols].fillna(0).to_numpy(dtype=float) if ns_cols
                        else np.zeros((len(df), 1)))
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--fmriprep-func", type=Path, default=DEFAULT_FUNC,
                    help=f"fMRIPrep func folder (default: {DEFAULT_FUNC})")
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT, help=f"output folder (default: {DEFAULT_OUT})")
    args = ap.parse_args(argv)

    if not args.fmriprep_func.is_dir():
        sys.exit(f"ERROR: fMRIPrep func folder not found: {args.fmriprep_func}")
    tsvs = sorted(args.fmriprep_func.glob(f"*{SUFFIX}"))
    if not tsvs:
        sys.exit(f"ERROR: no *{SUFFIX} files in {args.fmriprep_func} (has fMRIPrep finished?)")
    if args.out.resolve().is_relative_to(args.fmriprep_func.parent.parent.parent.resolve()):
        sys.exit("ERROR: output folder must not be inside the fMRIPrep derivatives folder")

    args.out.mkdir(parents=True, exist_ok=True)
    for tsv in tsvs:
        run = tsv.name[: -len(SUFFIX)]
        covs = covariates(tsv)
        for name, arr in covs.items():
            np.savetxt(args.out / f"{run}_{name}.txt", arr, fmt="%.10g", delimiter=" ")
        shapes = ", ".join(f"{k} {v.shape[1]}" for k, v in covs.items())
        print(f"{run}: {len(covs['realignment'])} volumes | columns: {shapes}")
    print(f"wrote {len(tsvs) * 5} files to {args.out}")


if __name__ == "__main__":
    main()
