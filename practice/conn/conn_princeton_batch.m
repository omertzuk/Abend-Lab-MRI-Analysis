%% CONN batch: ROI-to-ROI connectivity on the fMRIPrep output of the Princeton practice dataset
%
% Written for CONN 25.b + SPM25 (25.01.02); field names follow `help conn_batch` of that release.
% Run through practice/conn/run_conn_princeton.sh (which first writes the covariate files).
%
% Source tags:  [Tut] lab tutorial (confound set)
%               [A22] Abend et al. 2022 (band-pass, detrending, no smoothing, non-steady-state removal)
%               [Rec] practice choice (default ROIs, conditions)
%               [CONN] CONN default, stated explicitly so the run does not depend on hidden defaults
%
% Setup
%   project        derivatives/conn-<conn('ver')>/conn_princeton.mat, new project (Setup.isnew=1)   [Rec]
%   subjects       1 subject (sub-001)                                                              [Rec]
%   sessions       5: story run-01..04, then faces run-01                                           [Rec]
%   RT             1.5 s                                                     (raw BIDS sidecars)
%   functionals    fMRIPrep space-MNI152NLin2009cAsym_res-2_desc-preproc_bold, decompressed copies
%                  in derivatives/conn_input/ (CONN's own unzip writes next to the source file)
%   structural     fMRIPrep space-MNI152NLin2009cAsym_res-2_desc-preproc_T1w (decompressed copy)
%   masks          Grey/White/CSF = fMRIPrep MNI res-2 label-GM/WM/CSF probseg (decompressed copies);
%                  binarised at 0.5, WM/CSF eroded 1 voxel                                          [CONN]
%   conditions     "story" = sessions 1-4, "faces" = session 5; whole session (onset 0, duration
%                  Inf), empty onsets/durations where the condition is absent                      [Rec]
%   covariates     realignment, framewise_displacement, tcompcor, cosine, nonsteady
%                  (text files from make_conn_covariates.py)                                       [Tut]
%   preprocessing  none: no Setup.preprocessing field, so no smoothing or other steps             [A22]
%   ROIs           CONN's atlas.nii + networks.nii (multi-label), given explicitly so that the
%                  extra schaefer.nii shipped in conn25b/rois is NOT imported                       [Rec]
%   secondary      dataset 1 = the same functional files (functionals_type 1); CONN's default rule
%   dataset        (type 2: drop a leading "s") would point at "ub-001_..." for BIDS names
%   analyses       Setup.analyses = 1 (ROI-to-ROI only; no voxel-level denoised volumes)            [Rec]
%
% Denoising                                                                       (Denoising.done=1)
%   confounds      White Matter (5 PCA comps), CSF (5 comps)                       [Tut] dims [CONN]
%                  realignment (6, no derivatives), framewise_displacement,
%                  tcompcor (all), cosine (all)                                                     [Tut]
%                  nonsteady (one regressor per non-steady-state volume)                            [A22]
%                  deriv = 0 for all: CONN would otherwise add 1st derivatives to "realignment"
%   filter         band-pass [0.008 0.09] Hz                                                        [A22]
%   detrending     1 = linear                                                                       [A22]
%   regbp          1 = regression then band-pass; despiking 0                                       [CONN]
%
% First-level analysis                                                             (Analysis.done=1)
%   name           ROI-to-ROI_bivariate
%   type           1 = ROI-to-ROI; measure 1 = correlation (bivariate)                              [Rec]
%   weight         2 = hrf (condition weighting)                                                    [CONN]
%   sources        all ROIs that are not confounds (atlas + networks)                               [CONN]
%
% Quality control (step "qc"; see the QC section at the end)
%   ART            Setup.preprocessing.steps = {'functional_art'} on the existing project: flags outlier
%                  scans from the realignment covariate + global signal; adds 1st-level covariates
%                  QC_timeseries and scrubbing (NOT used in denoising) and the 2nd-level QC_* covariates.
%                  Images are not modified. art_thresholds [5 .9] = CONN "intermediate" defaults    [CONN]
%   QC plots       BATCH.QA.plots (as documented in help conn_batch) into results/qa/QA_denoising
%   QC scores      conn_qascores DataValidity / DataSensitivity / DataQuality into results/qa/QC_*;
%                  this also fills CONN_x.Preproc.qa, which the Denoising tab of the GUI requires
%
% parallel.N = 0 (run locally); no Results step, no GUI.
%
% Steps: environment variable CONN_STEPS, comma-separated, default "main,qc"
%   main  Setup + Denoising + first-level analysis (creates the project from scratch)
%   qc    quality control on the existing project only, e.g.  CONN_STEPS=qc bash run_conn_princeton.sh

%% ---- paths -------------------------------------------------------------------------------------
global CONN_x;                    % CONN's project state (read in the QC step)
deriv    = '/media/user/Data Disk/practice/princeton/derivatives';
fmriprep = fullfile(deriv, 'fmriprep-25.2.8', 'sub-001', 'ses-01');
covdir   = fullfile(deriv, 'conn_covariates', 'sub-001', 'ses-01');
inputdir = fullfile(deriv, 'conn_input', 'sub-001', 'ses-01');
projdir  = fullfile(deriv, ['conn-' conn('ver')]);
project  = fullfile(projdir, 'conn_princeton.mat');
connrois = fullfile(fileparts(which('conn')), 'rois');

runs  = {'task-story_run-01', 'task-story_run-02', 'task-story_run-03', 'task-story_run-04', ...
         'task-faces_run-01'};
space = 'space-MNI152NLin2009cAsym_res-2';
covnames = {'realignment', 'framewise_displacement', 'tcompcor', 'cosine', 'nonsteady'};
nses = numel(runs);

fprintf('CONN %s | SPM %s\nproject: %s\n', conn('ver'), spm('version'), project);
steps = strtrim(strsplit(lower(getenv('CONN_STEPS')), ','));
if all(cellfun(@isempty, steps)), steps = {'main', 'qc'}; end
assert(all(ismember(steps, {'main', 'qc'})), 'CONN_STEPS must be a comma-separated subset of main,qc');
fprintf('steps: %s\n', strjoin(steps, ', '));
if ~exist(projdir, 'dir'), mkdir(projdir); end

if any(strcmp(steps, 'main'))
    %% ---- decompressed inputs (read-only use of the fMRIPrep folder) --------------------------------
    func = cell(1, nses);
    for s = 1:nses
        func{s} = local_gunzip(fullfile(fmriprep, 'func', ...
            sprintf('sub-001_ses-01_%s_%s_desc-preproc_bold.nii.gz', runs{s}, space)), fullfile(inputdir, 'func'));
    end
    anat  = @(suffix) local_gunzip(fullfile(fmriprep, 'anat', ...
            sprintf('sub-001_ses-01_%s_%s.nii.gz', space, suffix)), fullfile(inputdir, 'anat'));
    t1w   = anat('desc-preproc_T1w');
    gm    = anat('label-GM_probseg');
    wm    = anat('label-WM_probseg');
    csf   = anat('label-CSF_probseg');

    %% ---- batch -------------------------------------------------------------------------------------
    clear BATCH;
    BATCH.filename   = project;
    BATCH.parallel.N = 0;

    % Setup
    BATCH.Setup.isnew      = 1;
    BATCH.Setup.done       = 1;
    BATCH.Setup.overwrite  = 1;
    BATCH.Setup.nsubjects  = 1;
    BATCH.Setup.RT         = 1.5;
    BATCH.Setup.acquisitiontype = 1;
    BATCH.Setup.analyses   = 1;
    BATCH.Setup.functionals{1} = func;
    BATCH.Setup.structurals{1} = t1w;
    BATCH.Setup.masks.Grey{1}  = gm;
    BATCH.Setup.masks.White{1} = wm;
    BATCH.Setup.masks.CSF{1}   = csf;
    BATCH.Setup.secondarydatasets.functionals_type = 1;

    BATCH.Setup.rois.names          = {'atlas', 'networks'};
    BATCH.Setup.rois.files          = {fullfile(connrois, 'atlas.nii'), fullfile(connrois, 'networks.nii')};
    BATCH.Setup.rois.multiplelabels = [1, 1];

    BATCH.Setup.conditions.names = {'story', 'faces'};
    present = {1:4, 5};
    for c = 1:2
        for s = 1:nses
            if ismember(s, present{c})
                BATCH.Setup.conditions.onsets{c}{1}{s}    = 0;
                BATCH.Setup.conditions.durations{c}{1}{s} = inf;
            else
                BATCH.Setup.conditions.onsets{c}{1}{s}    = [];
                BATCH.Setup.conditions.durations{c}{1}{s} = [];
            end
        end
    end

    BATCH.Setup.covariates.names = covnames;
    for k = 1:numel(covnames)
        for s = 1:nses
            f = fullfile(covdir, sprintf('sub-001_ses-01_%s_%s.txt', runs{s}, covnames{k}));
            assert(exist(f, 'file') == 2, 'covariate file missing: %s', f);
            BATCH.Setup.covariates.files{k}{1}{s} = f;
        end
    end

    % Denoising
    BATCH.Denoising.done        = 1;
    BATCH.Denoising.overwrite   = 1;
    BATCH.Denoising.filter      = [0.008 0.09];
    BATCH.Denoising.detrending  = 1;
    BATCH.Denoising.despiking   = 0;
    BATCH.Denoising.regbp       = 1;
    BATCH.Denoising.confounds.names      = [{'White Matter', 'CSF'}, covnames];
    BATCH.Denoising.confounds.dimensions = [{5, 5}, repmat({inf}, 1, numel(covnames))];
    BATCH.Denoising.confounds.deriv      = repmat({0}, 1, 2 + numel(covnames));

    % First-level analysis
    BATCH.Analysis.done      = 1;
    BATCH.Analysis.overwrite = 1;
    BATCH.Analysis.name      = 'ROI-to-ROI_bivariate';
    BATCH.Analysis.type      = 1;
    BATCH.Analysis.measure   = 1;
    BATCH.Analysis.weight    = 2;

    t0 = tic;
    conn_batch(BATCH);
    fprintf('conn_batch finished in %.1f min\n', toc(t0) / 60);
end

%% ---- quality control: ART + denoising QC plots + Data Validity/Quality/Sensitivity scores --------
if any(strcmp(steps, 'qc'))
    assert(exist(project, 'file') == 2, 'project not found (run step "main" first): %s', project);
    conn('load', project);
    qadir = CONN_x.folders.qa;                                        % <project>/results/qa
    t0 = tic;

    % 1) ART outlier detection -> QC_InvalidScans, QC_ProportionValidScans, QC_MeanMotion, ... (2nd level)
    clear QC;
    QC.filename   = project;
    QC.parallel.N = 0;
    QC.Setup.preprocessing.steps          = {'functional_art'};
    QC.Setup.preprocessing.art_thresholds = [5 .9];
    conn_batch(QC);

    % 2) denoising QC plots through the documented BATCH.QA fields
    clear QC;
    QC.filename      = project;
    QC.parallel.N    = 0;
    QC.QA.foldername = fullfile(qadir, 'QA_denoising');
    QC.QA.plots      = {'QA_NORM structural', 'QA_NORM functional', 'QA_TIMEART functional', ...
                        'QA_DENOISE histogram', 'QA_DENOISE timeseries', 'QA_DENOISE scatterplot'};
    conn_batch(QC);

    % 3) QC scores (same calls as the GUI's Denoising tab). Order: Data Validity first, because its FC
    %    histogram creates QC_DOF/QC_PeakFC/QC_StdFC that Data Sensitivity uses.
    conn('load', project);
    scores.DataValidity    = conn_qascores('DataValidity',    fullfile(qadir, 'QC_DataValidity'));
    scores.DataSensitivity = conn_qascores('DataSensitivity', fullfile(qadir, 'QC_DataSensitivity'));
    scores.DataQuality     = conn_qascores('DataQuality',     fullfile(qadir, 'QC_DataQuality'));
    conn save;

    qa = CONN_x.Preproc.qa;
    fprintf('QC scores (0-1): validity %s | sensitivity %s | quality %s\n', ...
        mat2str(scores.DataValidity, 3), mat2str(scores.DataSensitivity, 3), mat2str(scores.DataQuality, 3));
    for k = 1:numel(qa.folders), fprintf('  qa.folders{%d} = %s\n', k, char(qa.folders{k})); end
    if numel(qa.folders) < 3 || any(cellfun(@isempty, qa.folders))
        warning('conn_princeton:qc', 'not all QC scores could be computed (see messages above)');
    end
    if CONN_x.Setup.nsubjects < 2
        % Data Quality (QC-FC correlations across subjects) and Data Sensitivity (QC_COV outlier scores
        % across subjects -> QC_ValidSubjects) need several subjects. With one subject the files and the
        % GUI fields exist, but DQ is trivially 100% and DS counts 0 valid subjects (score = 0.05).
        warning('conn_princeton:qc', ['only %d subject: Data Quality and Data Sensitivity scores are not ' ...
            'meaningful (between-subject measures); Data Validity is'], CONN_x.Setup.nsubjects);
    end
    fprintf('QC finished in %.1f min\n', toc(t0) / 60);
end

%% ---- local functions ---------------------------------------------------------------------------
function out = local_gunzip(src, outdir)
% Decompress src into outdir (only if the copy is missing or older); never writes next to src.
assert(exist(src, 'file') == 2, 'input missing: %s', src);
if ~exist(outdir, 'dir'), mkdir(outdir); end
[~, name] = fileparts(src);                 % strips .gz -> name.nii
out = fullfile(outdir, name);
s = dir(src); o = dir(out);
if isempty(o) || o.datenum < s.datenum
    fprintf('decompressing %s\n', name);
    gunzip(src, outdir);
end
end
