%% NoiseModelAndControls.m
clearvars, clc
close all

%% ── Parameters ────────────────────────────────────────────────────────
Folder   = 'C:\Users\giarroccof2\OneDrive - National Institutes of Health\Franco\NeuralData\';
outDir   = Folder;
cd(Folder)
Sessions = importdata('RecordingSessionsM1M2_Final.txt');

Test = 'TestPumpy2_';
Year = '2022';

nSess      = length(Sessions);
nAreas     = 8;
areaLabels = {'PMd','vlPFC','Put','Cd','lVS','mVS','GPi','Amy'};
monkey     = double((1:nSess) > 32) + 1;

runCompute     = false;
rawAngles      = true;
setappdata(0, 'SHVA_rawAngles', rawAngles);
if rawAngles, angTag = 'raw 0-180'; outTag = '_raw'; else, angTag = 'folded'; outTag = ''; end
minNeurons     = 1 ;
if minNeurons > 1, outTag = sprintf('%s_minNeu%d', outTag, minNeurons); end
runSignCV      = false;
nSignCV        = 100;
useParBoot     = true;
setappdata(0, 'SHVA_parBoot', useParBoot);
designMode     = 'full';
fixedBinSource = 'own';
alphaSig       = 0.05;

nSplits       = 200;
commonN       = NaN;
minTrialsHalf = 25;
nBoot         = 1000;

runCurve     = true;
curveGrid    = 25:25:250;
nSplitsCurve = 50;
minSessCurve = 8;
srGrid       = 25:25:500;
nPredMax     = 1000;
figSizeJ     = [1300 680];
nPredMaxJ    = 10000;
tailStartJ   = 9750;
mkScaleJ     = 0.75;
hideNoiseJ   = true;
ssrrColJ     = [0.25 0.25 0.25; 0.6 0.6 0.6];
nOffSet      = [];
fracSessShow = 1;

mtField      = '';

winPostMs    = [450 650];
winPreMs     = [-600 -400];

classWindowMs = [0 600];
classBinMs    = 250;
classExclusive = false;

poolBand     = 'sd';

restrictToSimilar = false;
simSessions = [11 15 34 35 37 45 49 50];


pAdjust   = 'bonferroni';
nWorkers  = [];
if useParBoot
    try
        if isempty(gcp('nocreate')), if isempty(nWorkers), parpool; else, parpool(nWorkers); end, end
    catch
        setappdata(0, 'SHVA_parBoot', false);
    end
end

runModels   = true;
eyeWinMs    = 250;
modPaper    = {'dir', 'value', 'outcome', 'image', 'rt'};
modNames    = {'Paper', '-RT', '-Image ID', '-Direction', '-Outcome', '+MT', 'Block for image ID', ...
               'Trial number for image ID', 'Cum. reward for image ID', '+Eye X,Y'};
modTerms    = {modPaper, ...
               {'dir', 'value', 'outcome', 'image'}, ...
               {'dir', 'value', 'outcome', 'rt'}, ...
               {'value', 'outcome', 'image', 'rt'}, ...
               {'dir', 'value', 'image', 'rt'}, ...
               [modPaper, {'mt'}], ...
               {'dir', 'value', 'outcome', 'block', 'rt'}, ...
               {'dir', 'value', 'outcome', 'trial', 'rt'}, ...
               {'dir', 'value', 'outcome', 'cumrew', 'rt'}, ...
               [modPaper, {'eyex', 'eyey'}]};
nMod        = numel(modNames);
cmpOrder    = {'-Image ID', '-Outcome', '-Direction', '-RT', '+MT', '+Eye X,Y', 'Block for image ID', ...
               'Cum. reward for image ID', 'Trial number for image ID'};
[~, iCmp]   = ismember(cmpOrder, modNames);
assert(numel(modTerms) == nMod && all(iCmp > 1) && isequal(sort(iCmp), 2:nMod), 'Model lists do not match.')
modCmp      = [ones(nMod - 1, 1), iCmp(:)];
modCmpNames = modNames(iCmp);

runEarlyLate = true;
recomputeEL  = false;
nDrawsEL     = 30;
minTrialsEL  = 25;
minBlocksEL  = 4;

runSignBoot = true;
nBootTr     = 1000;
bootUnit    = 'trial';
runGLMM     = true;

Colors = [ [54  140  66]/255;
           [210 212 113]/255;
           [59  127 137]/255;
           [175 149 132]/255;
           [67  170 175]/255;
           [232 174 135]/255;
           [140 140 140]/255;
           [243 168 168]/255 ];

partName = {'trial'};
partN    = commonN;
nMain    = 1;
if runCurve
    for g = 1:numel(curveGrid)
        partName{end+1} = sprintf('trial_n%d', curveGrid(g));
        partN(end+1)    = curveGrid(g);
        nSplits(end+1)  = nSplitsCurve;
    end
end
nPart = numel(partName);

poolNames = {'All neurons', 'Coding (union)', 'Shared (intersection)', ...
             'Motor-system invariant', 'Motor-system specific'};
nPoolT = numel(poolNames);

%% ── COMPUTATION ───────────────────────────────────────────────────────
gramFile = fullfile(outDir, ['SplitHalfValue_Grams_control_' designMode '_' bootUnit '.mat']);

if runCompute

    pool = gcp('nocreate');
    if isempty(pool)
        if isempty(nWorkers), pool = parpool; else, pool = parpool(nWorkers); end
    end
    wait(parfevalOnAll(pool, @path, 0, path));
    D = parallel.pool.DataQueue;
    afterEach(D, @(msg) fprintf('%s\n', msg));

    isUndefErr = @(ME) contains(ME.identifier, 'UndefinedFunction') || ...
                      contains(ME.message, 'UndefinedFunction') || contains(ME.message, 'Undefined function');
    M = pool.NumWorkers;

    pass1 = cell(1, nSess);

    for attempt = 1:2
        try
            parfor (nSession = 1:nSess, M)

                S = loadSession(nSession, Sessions, Folder, Test, Year, true, mtField);

                r = struct();
                r.nTr    = [numel(S.NovelTrialsEye) numel(S.NovelTrialsHand)];
                r.nBl    = [numel(unique(S.blkEye)) numel(unique(S.blkArm))];
                r.valid  = false(1, nAreas);
                r.nNeu   = zeros(1, nAreas);
                r.nBins  = nan(1, nAreas);
                r.binOwn = nan(nAreas, 2);
                r.SS     = cell(nAreas, 2);
                r.Gpool  = nan(nAreas, nPoolT, 4);
                r.nPool  = zeros(nAreas, nPoolT);
                r.nBoth  = zeros(1, nAreas);
                r.msgs   = S.msgs;
                r.info   = S.info;
                r.hasMT  = S.hasMT;
                r.Gwin   = nan(nAreas, 2, 4);
                r.winT   = {[], []};
                r.Gax    = nan(nAreas, 3, 4);
                r.pkAx   = nan(nAreas, 3, 2);
                r.Gmod   = nan(nAreas, nMod, 4);
                r.vifMod = nan(nMod, 2);
                r.nTrMod = nan(1, 2);
                r.nDrop  = nan(1, 2);
                r.eyeDrop = nan(nAreas, 2);
                r.cosBoot = nan(nAreas, nBootTr);
                r.neu     = cell(nAreas, 1);
                r.cv      = nan(nAreas, 6);
                bIdx = {};
                if runSignBoot
                    rng(30000 + nSession)
                    bIdx = {bootIdx(S.blkEye, nBootTr, bootUnit), bootIdx(S.blkArm, nBootTr, bootUnit)};
                end
                MD = [];
                if runModels
                    MD = modelDesigns(S, modTerms);
                    r.vifMod = MD.vif;  r.nTrMod = MD.nTr;  r.nDrop = MD.nDrop;
                end
                EY = [];
                vifEye = nan(nAreas, nMod, 2);
                if runModels && any(cellfun(@any, MD.eye))
                    [EY, eyeMsg] = loadEyeBins(S, Folder, eyeWinMs);
                    if ~isempty(eyeMsg), r.msgs{end+1} = eyeMsg; end
                end
                tt = S.times(:)';
                if max(abs(tt)) < 50, tt = tt * 1000; end
                winIdx = {find(tt >= winPostMs(1) - 1e-6 & tt <= winPostMs(2) + 1e-6), ...
                          find(tt >= winPreMs(1)  - 1e-6 & tt <= winPreMs(2)  + 1e-6)};
                for w = 1:2, r.winT{w} = tt(winIdx{w}); end

                chk = false;
                for ar = 1:nAreas

                    DM = S.data_Obj{ar};
                    DO = S.data_Out{ar};

                    if isempty(DM) || isempty(DO), continue, end
                    if size(DM, 3) ~= size(DO, 3), continue, end

                    BE = valueBetas(DM, S.NovelTrialsEye,  S.X_Eye, designMode);
                    BA = valueBetas(DM, S.NovelTrialsHand, S.X_Arm, designMode);

                    if ~chk
                        neu = 1;  bin = max(1, round(size(DM, 2) / 2));
                        BEc = valueBetas(DM, S.NovelTrialsEye,  S.X_Eye, 'full');
                        BAc = valueBetas(DM, S.NovelTrialsHand, S.X_Arm, 'full');
                        PEc = valuePvals(DM, S.NovelTrialsEye,  S.X_Eye, 'full', bin);
                        fE = fitlm(S.X_Eye, DM(S.NovelTrialsEye,  bin, neu), 'linear', 'CategoricalVars', [1 3]);
                        fA = fitlm(S.X_Arm, DM(S.NovelTrialsHand, bin, neu), 'linear', 'CategoricalVars', [1 3]);
                        assert(abs(fE.Coefficients{3,1} - BEc(neu, bin)) < 1e-6 * max(1, abs(BEc(neu, bin))), ...
                            'Vectorized OLS does not match fitlm (saccade), session %d.', nSession)
                        assert(abs(fA.Coefficients{3,1} - BAc(neu, bin)) < 1e-6 * max(1, abs(BAc(neu, bin))), ...
                            'Vectorized OLS does not match fitlm (reach), session %d.', nSession)
                        assert(abs(fE.Coefficients{3,4} - PEc(neu)) < 1e-8 + 1e-6 * abs(fE.Coefficients{3,4}), ...
                            'Vectorized p-value does not match fitlm (saccade), session %d.', nSession)
                        chk = true;
                    end

                    [~, pe] = max(colNorm(BE));
                    [~, pa] = max(colNorm(BA));
                    pe = pe(1);
                    pa = pa(1);

                    pEv = valuePvals(DM, S.NovelTrialsEye,  S.X_Eye, designMode, pe);
                    pAv = valuePvals(DM, S.NovelTrialsHand, S.X_Arm, designMode, pa);
                    sE  = (pEv < alphaSig)';
                    sA  = (pAv < alphaSig)';

                    [sInv, sSpec] = jointClasses(DM, S, alphaSig, classWindowMs, classBinMs);

                    VE = BE(:, pe);
                    VA = BA(:, pa);

                    r.neu{ar} = [VE, VA, pEv(:), pAv(:)];
                    if runSignBoot
                        for b = 1:nBootTr
                            iE  = bIdx{1}{b};
                            iA  = bIdx{2}{b};
                            bEb = valueBetas(DM(:, pe, :), S.NovelTrialsEye(iE),  S.X_Eye(iE, :), designMode);
                            bAb = valueBetas(DM(:, pa, :), S.NovelTrialsHand(iA), S.X_Arm(iA, :), designMode);
                            gb  = gramFinite([bEb, bAb]);
                            r.cosBoot(ar, b) = min(max(gb(3) / sqrt(gb(1) * gb(4)), -1), 1);
                        end
                    end
                    if runSignCV
                        rng(40000 + 100 * nSession + ar)
                        nE  = numel(S.NovelTrialsEye);  nA = numel(S.NovelTrialsHand);
                        acc = zeros(1, 4);  cA = 0;  cN = 0;  nOk = 0;
                        for b = 1:nSignCV
                            hE  = randperm(nE);  hA = randperm(nA);
                            e1  = hE(1:floor(nE / 2));  e2 = hE(floor(nE / 2) + 1:end);
                            a1  = hA(1:floor(nA / 2));  a2 = hA(floor(nA / 2) + 1:end);
                            b1E = valueBetas(DM(:, pe, :), S.NovelTrialsEye(e1),  S.X_Eye(e1, :), designMode);
                            b1A = valueBetas(DM(:, pa, :), S.NovelTrialsHand(a1), S.X_Arm(a1, :), designMode);
                            p1E = valuePvals(DM, S.NovelTrialsEye(e1),  S.X_Eye(e1, :), designMode, pe);
                            p1A = valuePvals(DM, S.NovelTrialsHand(a1), S.X_Arm(a1, :), designMode, pa);
                            b2E = valueBetas(DM(:, pe, :), S.NovelTrialsEye(e2),  S.X_Eye(e2, :), designMode);
                            b2A = valueBetas(DM(:, pa, :), S.NovelTrialsHand(a2), S.X_Arm(a2, :), designMode);
                            ok2 = isfinite(b2E) & isfinite(b2A);
                            bth = p1E(:) < alphaSig & p1A(:) < alphaSig & isfinite(b1E) & isfinite(b1A) & ok2;
                            fO  = bth & sign(b1E) ~= sign(b1A);
                            fS  = bth & sign(b1E) == sign(b1A);
                            acc = acc + [nnz(fO), nnz(fO & sign(b2E) ~= sign(b2A)), nnz(fS), nnz(fS & sign(b2E) == sign(b2A))];
                            g1  = gramFinite([b2E, b2A]);  g2 = gramFinite([b2E(~fO), b2A(~fO)]);
                            c1  = g1(3) / sqrt(g1(1) * g1(4));  c2 = g2(3) / sqrt(g2(1) * g2(4));
                            if isfinite(c1) && isfinite(c2), cA = cA + c1;  cN = cN + c2;  nOk = nOk + 1; end
                        end
                        if nOk > 0, r.cv(ar, :) = [acc, cA / nOk, cN / nOk]; end
                    end

                    if runModels && ~isempty(MD)
                        for im = 1:nMod
                            if ~MD.fit(im), continue, end
                            if any(MD.eye{im})
                                if isempty(EY), continue, end
                                [bEm, dE, vE] = eyeModelBetas(DM(:, pe, :), MD.tr{1}, MD.Xd{im, 1}, MD.vc(im), EY, MD.eye{im}, pe);
                                [bAm, dA, vA] = eyeModelBetas(DM(:, pa, :), MD.tr{2}, MD.Xd{im, 2}, MD.vc(im), EY, MD.eye{im}, pa);
                                r.eyeDrop(ar, :) = max([r.eyeDrop(ar, :); dE dA], [], 1);
                                vifEye(ar, im, :) = reshape([vE vA], 1, 1, 2);
                            else
                                bEm = designBetas(DM(:, pe, :), MD.tr{1}, MD.Xd{im, 1}, MD.vc(im));
                                bAm = designBetas(DM(:, pa, :), MD.tr{2}, MD.Xd{im, 2}, MD.vc(im));
                            end
                            r.Gmod(ar, im, :) = gramFinite([bEm, bAm]);
                        end
                    end

                    if numel(tt) == size(DM, 2)
                        for w = 1:2
                            if isempty(winIdx{w}), continue, end
                            r.Gwin(ar, w, :) = gramFinite([mean(BE(:, winIdx{w}), 2), mean(BA(:, winIdx{w}), 2)]);
                        end
                    end
                    r.nBoth(ar) = nnz(sInv & sSpec & isfinite(VE) & isfinite(VA));
                    if classExclusive, sInv = sInv & ~sSpec; end
                    masks = {true(size(VE)), sE | sA, sE & sA, sInv, sSpec};
                    for q = 1:nPoolT
                        m = masks{q};
                        r.Gpool(ar, q, :) = gramFinite([VE(m), VA(m)]);
                        r.nPool(ar, q)    = nnz(m & isfinite(VE) & isfinite(VA));
                    end

                    colAx = [3 2 4];
                    for ax = 1:3
                        if ax == 1 && strcmp(designMode, 'full')
                            bE = BE;  bA = BA;
                        else
                            bE = valueBetas(DM, S.NovelTrialsEye,  S.X_Eye, 'full', colAx(ax));
                            bA = valueBetas(DM, S.NovelTrialsHand, S.X_Arm, 'full', colAx(ax));
                        end
                        [~, qe] = max(colNorm(bE));  qe = qe(1);
                        [~, qa] = max(colNorm(bA));  qa = qa(1);
                        r.Gax(ar, ax, :) = gramFinite([bE(:, qe), bA(:, qa)]);
                        if numel(tt) == size(DM, 2), r.pkAx(ar, ax, :) = [tt(qe) tt(qa)]; end
                    end

                    r.valid(ar)    = true;
                    r.nNeu(ar)     = size(DM, 3);
                    r.nBins(ar)    = size(DM, 2);
                    r.binOwn(ar,:) = [pe pa];
                    r.SS{ar, 1}    = sum(BE.^2, 1, 'omitnan');
                    r.SS{ar, 2}    = sum(BA.^2, 1, 'omitnan');
                end

                if runModels && ~isempty(MD)
                    for im = find(cellfun(@any, MD.eye))
                        r.vifMod(im, :) = reshape(median(vifEye(:, im, :), 1, 'omitnan'), 1, 2);
                    end
                end
                pass1{nSession} = r;
                send(D, sprintf('Pass 1: session %d / %d done', nSession, nSess));
            end
            break
        catch ME
            if attempt == 1 && M > 0 && isUndefErr(ME)
                fprintf(['\nparfor workers could not find a function (%s).\n' ...
                         'Running the sessions serially in this MATLAB session instead.\n\n'], ME.message)
                M = 0;
            else
                rethrow(ME)
            end
        end
    end

    validArea = false(nSess, nAreas);
    nNeuAr    = zeros(nSess, nAreas);
    binOwn    = nan(nSess, nAreas, 2);
    SSprof    = cell(nSess, nAreas, 2);
    Gpool     = nan(nSess, nAreas, nPoolT, 4);
    nPool     = zeros(nSess, nAreas, nPoolT);
    nBoth     = zeros(nSess, nAreas);
    nTrials   = nan(nSess, 2);
    nBlocks   = nan(nSess, 2);
    hasMT     = false(nSess, 1);
    Gax       = nan(nSess, nAreas, 3, 4);
    pkAx      = nan(nSess, nAreas, 3, 2);
    Gwin      = nan(nSess, nAreas, 2, 4);
    Gmod      = nan(nSess, nAreas, nMod, 4);
    vifMod    = nan(nSess, nMod, 2);
    nTrMod    = nan(nSess, 2);
    nDropMod  = nan(nSess, 2);
    eyeDrop   = nan(nSess, nAreas, 2);
    cosBoot   = nan(nSess, nAreas, nBootTr);
    neuSign   = cell(nSess, nAreas);
    cvSign    = nan(nSess, nAreas, 6);
    winTimes  = {[], []};
    nBinsRef  = NaN;
    infoShown = false;

    for s = 1:nSess
        r = pass1{s};
        nTrials(s, :)      = r.nTr;
        nBlocks(s, :)      = r.nBl;
        validArea(s, :)    = r.valid;
        nNeuAr(s, :)       = r.nNeu;
        binOwn(s, :, :)    = reshape(r.binOwn, 1, nAreas, 2);
        Gpool(s, :, :, :)  = reshape(r.Gpool,  1, nAreas, nPoolT, 4);
        nPool(s, :, :)     = reshape(r.nPool,  1, nAreas, nPoolT);
        nBoth(s, :)        = r.nBoth;
        hasMT(s)           = r.hasMT;
        Gwin(s, :, :, :)   = reshape(r.Gwin, 1, nAreas, 2, 4);
        Gax(s, :, :, :)    = reshape(r.Gax,  1, nAreas, 3, 4);
        pkAx(s, :, :, :)   = reshape(r.pkAx, 1, nAreas, 3, 2);
        Gmod(s, :, :, :)   = reshape(r.Gmod, 1, nAreas, nMod, 4);
        vifMod(s, :, :)    = reshape(r.vifMod, 1, nMod, 2);
        nTrMod(s, :)       = r.nTrMod;
        nDropMod(s, :)     = r.nDrop;
        eyeDrop(s, :, :)   = reshape(r.eyeDrop, 1, nAreas, 2);
        cosBoot(s, :, :)   = reshape(r.cosBoot, 1, nAreas, nBootTr);
        neuSign(s, :)      = r.neu';
        cvSign(s, :, :)    = reshape(r.cv, 1, nAreas, 6);
        for w = 1:2
            if isempty(winTimes{w}) && ~isempty(r.winT{w}), winTimes{w} = r.winT{w}; end
        end
        for ar = 1:nAreas
            for e = 1:2
                SSprof{s, ar, e} = r.SS{ar, e};
            end
        end
        nb = r.nBins(r.valid);
        if ~isempty(nb)
            if isnan(nBinsRef), nBinsRef = nb(1); end
            if any(nb ~= nBinsRef)
                error('Session %d: number of bins differs from earlier sessions.', s)
            end
        end
        for i = 1:numel(r.msgs)
            warning('Session %d: %s', s, r.msgs{i})
        end
        if ~infoShown && ~isempty(r.info)
            fprintf('\n--- Session %d: data notes ---\n', s)
            for i = 1:numel(r.info), fprintf('%s\n', r.info{i}); end
            infoShown = true;
        end
    end
    fprintf('OLS check vs fitlm (betas and p-values) passed in every session.\n')
    fprintf('Sessions with a movement-time field: %d / %d\n', nnz(hasMT), nSess)
    fprintf('Fixed-window vectors: post-stimulus bins (ms) %s | pre-stimulus bins (ms) %s\n', ...
        mat2str(winTimes{1}), mat2str(winTimes{2}))

    binFix = nan(nSess, nAreas, 2);
    if strcmp(fixedBinSource, 'own')
        binFix = binOwn;
    elseif strcmp(fixedBinSource, 'loso')
        for ar = 1:nAreas
            s_ok = find(validArea(:, ar));
            if numel(s_ok) < 2, continue, end
            for e = 1:2
                SSsum = zeros(1, nBinsRef);  Nsum = 0;
                for s = s_ok'
                    SSsum = SSsum + SSprof{s, ar, e};
                    Nsum  = Nsum + nNeuAr(s, ar);
                end
                for s = s_ok'
                    prof = (SSsum - SSprof{s, ar, e}) / (Nsum - nNeuAr(s, ar));
                    [~, b] = max(prof);
                    binFix(s, ar, e) = b;
                end
            end
        end
    else
        error('fixedBinSource must be ''own'' or ''loso''.')
    end

    pass2 = cell(1, nSess);

    for attempt = 1:2
        try
            parfor (nSession = 1:nSess, M)

                rng(20000 + nSession)

                r2 = struct();
                r2.Gf = cell(1, nPart);
                r2.nu = cell(1, nPart);
                r2.dg = cell(1, nPart);
                for p = 1:nPart
                    r2.Gf{p} = nan(nAreas, nSplits(p), 16);
                    r2.nu{p} = nan(nAreas, nSplits(p));
                    r2.dg{p} = nan(nAreas, nSplits(p), 2);
                end
                r2.Gx     = nan(nAreas, numel(srGrid), nSplitsCurve, 4);

                va = validArea(nSession, :);
                bf = squeeze(binFix(nSession, :, :));

                if any(va)

                    S = loadSession(nSession, Sessions, Folder, Test, Year, false, mtField);

                    for ar = 1:nAreas

                        if ~va(ar), continue, end
                        if any(isnan(bf(ar, :))), continue, end

                        DM = S.data_Obj{ar};
                        bE = bf(ar, 1);
                        bA = bf(ar, 2);
                        fixBins = [bE bE bA bA];

                        for p = 1:nPart
                            for k = 1:nSplits(p)
                                sets = drawSets(S, minTrialsHalf, partN(p));
                                if isempty(sets), continue, end
                                [gf, dgv] = splitGrams(DM, S, sets, fixBins, designMode);
                                r2.Gf{p}(ar, k, :) = gf;
                                r2.nu{p}(ar, k)    = sets.n;
                                r2.dg{p}(ar, k, :) = dgv;
                            end
                        end

                        if runCurve
                            DMb = DM(:, [bE bA], :);
                            nEt = numel(S.NovelTrialsEye);  nAt = numel(S.NovelTrialsHand);
                            for h = 1:numel(srGrid)
                                n = srGrid(h);
                                if n > nEt || n > nAt, continue, end
                                for k = 1:nSplitsCurve
                                    e = subsampleStrat((1:nEt)', S.strataEye, n);
                                    a = subsampleStrat((1:nAt)', S.strataArm, n);
                                    bEv = valueBetas(DMb(:, 1, :), S.NovelTrialsEye(e),  S.X_Eye(e, :), designMode);
                                    bAv = valueBetas(DMb(:, 2, :), S.NovelTrialsHand(a), S.X_Arm(a, :), designMode);
                                    r2.Gx(ar, h, k, :) = gramFinite([bEv, bAv]);
                                end
                            end
                        end
                    end
                end

                pass2{nSession} = r2;
                send(D, sprintf('Pass 2: session %d / %d done', nSession, nSess));
            end
            break
        catch ME
            if attempt == 1 && M > 0 && isUndefErr(ME)
                fprintf(['\nparfor workers could not find a function (%s).\n' ...
                         'Running the sessions serially in this MATLAB session instead.\n\n'], ME.message)
                M = 0;
            else
                rethrow(ME)
            end
        end
    end

    Gfix  = cell(1, nPart);
    nUsed = cell(1, nPart);
    Ddiag = cell(1, nPart);
    for p = 1:nPart
        Gfix{p}  = nan(nSess, nAreas, nSplits(p), 16);
        nUsed{p} = nan(nSess, nAreas, nSplits(p));
        Ddiag{p} = nan(nSess, nAreas, nSplits(p), 2);
        for s = 1:nSess
            r2 = pass2{s};
            Gfix{p}(s, :, :, :)  = reshape(r2.Gf{p}, 1, nAreas, nSplits(p), 16);
            nUsed{p}(s, :, :)    = reshape(r2.nu{p}, 1, nAreas, nSplits(p));
            Ddiag{p}(s, :, :, :) = reshape(r2.dg{p}, 1, nAreas, nSplits(p), 2);
        end
    end
    Gsr = nan(nSess, nAreas, numel(srGrid), nSplitsCurve, 4);
    for s = 1:nSess
        Gsr(s, :, :, :, :) = reshape(pass2{s}.Gx, [1 nAreas numel(srGrid) nSplitsCurve 4]);
    end
    clear pass1 pass2

    save(gramFile, 'Gfix', 'Gpool', 'nPool', 'nUsed', 'Ddiag', 'validArea', 'nNeuAr', 'binOwn', 'binFix', ...
        'nTrials', 'nBlocks', 'hasMT', 'partName', 'nSplits', 'nPart', 'nMain', 'monkey', ...
        'areaLabels', 'designMode', 'fixedBinSource', 'commonN', 'curveGrid', 'nSplitsCurve', 'runCurve', ...
        'poolNames', 'nPoolT', 'classWindowMs', 'classBinMs', 'classExclusive', ...
        'nBoth', 'Gwin', 'Gax', 'pkAx', 'winTimes', 'winPostMs', 'winPreMs', ...
        'Gmod', 'vifMod', 'nTrMod', 'nDropMod', 'eyeDrop', 'eyeWinMs', 'modNames', 'modTerms', 'runModels', ...
        'cosBoot', 'neuSign', 'nBootTr', 'bootUnit', 'runSignBoot', 'cvSign', 'nSignCV', 'runSignCV', 'Gsr', 'srGrid', '-v7.3')

else

    fprintf('Loading %s ...\n', gramFile)
    load(gramFile)
    fprintf('Loaded. (Parameters that define the computation were taken from the file.)\n')

end

%% ── Early vs late in the session (FIGURE 1E): computed once, saved in its own file ──
elFile = fullfile(outDir, ['SplitHalfValue_EarlyLate_' designMode '.mat']);
Gel = [];  nUsedEL = [];
if runEarlyLate
    if ~recomputeEL && exist(elFile, 'file') == 2
        L = load(elFile, 'Gel', 'nUsedEL');
        Gel = L.Gel;  nUsedEL = L.nUsedEL;
        fprintf('Early vs late (FIGURE 1E): loaded %s\n', elFile)
    else
        fprintf('Early vs late (FIGURE 1E): computing (%d draws per session) ...\n', nDrawsEL)
        cEL = cell(1, nSess);  nEL = nan(1, nSess);
        bf0 = binFix;  va0 = validArea;  dmode = designMode;
        try
            parfor s = 1:nSess
                [cEL{s}, nEL(s)] = earlyLateGrams(s, Sessions, Folder, Test, Year, mtField, va0(s, :), ...
                    reshape(bf0(s, :, :), [], 2), dmode, nDrawsEL, minTrialsEL, minBlocksEL);
            end
        catch ME
            fprintf('Early vs late: parallel loop failed (%s); running the sessions serially.\n', ME.message)
            for s = 1:nSess
                [cEL{s}, nEL(s)] = earlyLateGrams(s, Sessions, Folder, Test, Year, mtField, va0(s, :), ...
                    reshape(bf0(s, :, :), [], 2), dmode, nDrawsEL, minTrialsEL, minBlocksEL);
            end
        end
        Gel = nan(nSess, nAreas, nDrawsEL, 2, 4);
        for s = 1:nSess, Gel(s, :, :, :, :) = reshape(cEL{s}, 1, nAreas, nDrawsEL, 2, 4); end
        nUsedEL = nEL(:);
        save(elFile, 'Gel', 'nUsedEL', 'nDrawsEL', 'minTrialsEL', 'minBlocksEL', 'designMode', '-v7.3')
        fprintf('Early vs late: saved %s (sessions usable: %d of %d; trials per vector: median %.0f)\n', elFile, ...
            nnz(isfinite(nUsedEL)), nSess, median(nUsedEL, 'omitnan'))
    end
end

%% ── Diagnostics (computation summary) ─────────────────────────────────
figTag('Diagnostics');
anyV = any(validArea, 2);
fprintf('\n=== Novel trials / blocks per session (sessions with data: %d) ===\n', nnz(anyV))
fprintf('Saccade trials: median %5.0f  [min %d  max %d]   Reach trials: median %5.0f  [min %d  max %d]\n', ...
    median(nTrials(anyV, 1)), min(nTrials(anyV, 1)), max(nTrials(anyV, 1)), ...
    median(nTrials(anyV, 2)), min(nTrials(anyV, 2)), max(nTrials(anyV, 2)))
fprintf('Saccade blocks: median %5.0f  [min %d  max %d]   Reach blocks: median %5.0f  [min %d  max %d]\n', ...
    median(nBlocks(anyV, 1)), min(nBlocks(anyV, 1)), max(nBlocks(anyV, 1)), ...
    median(nBlocks(anyV, 2)), min(nBlocks(anyV, 2)), max(nBlocks(anyV, 2)))

fprintf('\n=== Peak bins (bin index) ===\n')
fprintf('%-6s %8s %8s %10s\n', 'Area', 'medSacc', 'medReach', 'med|diff|')
for ar = 1:nAreas
    v = validArea(:, ar);
    if ~any(v), continue, end
    fprintf('%-6s %8.1f %8.1f %10.1f\n', areaLabels{ar}, ...
        median(binOwn(v, ar, 1)), median(binOwn(v, ar, 2)), ...
        median(abs(binOwn(v, ar, 1) - binOwn(v, ar, 2))))
end

fprintf('\n=== Trials per vector used in the splits (designMode = %s) ===\n', designMode)
for p = 1:nMain
    nu = squeeze(mean(nUsed{p}, 3, 'omitnan'));
    v  = mean(nu, 2, 'omitnan');
    v  = v(~isnan(v));
    if isempty(v)
        fprintf('%-6s no session could be split\n', partName{p});
        continue
    end
    fprintf('%-6s sessions: %3d | n per vector: min %5.1f  p25 %5.1f  median %5.1f  p75 %5.1f  max %5.1f\n', ...
        partName{p}, numel(v), min(v), prctile(v, 25), median(v), prctile(v, 75), max(v))
end

fprintf('\n=== Design of the half-data regressions (VIF of value; condition number of standardized predictors) ===\n')
for p = 1:nMain
    dd = reshape(Ddiag{p}, [], 2);
    dd = dd(~any(isnan(dd), 2), :);
    if isempty(dd), continue, end
    nInf = sum(any(isinf(dd), 2));
    dd   = dd(all(isfinite(dd), 2), :);
    fprintf('%-6s VIF: median %5.2f  p95 %6.2f | cond: median %6.1f  p95 %7.1f | constant-predictor fits: %d\n', ...
        partName{p}, median(dd(:, 1)), prctile(dd(:, 1), 95), median(dd(:, 2)), prctile(dd(:, 2), 95), nInf)
end

%% ── PREP: cleaned Gram matrices and session-level metrics (run once) ──
keepNeu = nNeuAr >= minNeurons;
fprintf('\nminNeurons = %d: session-area combinations excluded (fewer neurons) / valid before:\n', minNeurons)
fprintf('%s\n', strjoin(arrayfun(@(a) sprintf('%s %d/%d', areaLabels{a}, nnz(validArea(:, a) & ~keepNeu(:, a)), ...
    nnz(validArea(:, a))), 1:nAreas, 'UniformOutput', false), ', '))
validArea = validArea & keepNeu;
isSel = ismember((1:nSess)', simSessions(:));
if restrictToSimilar
    inclS = isSel;
    fprintf('\n*** restrictToSimilar = true: figures and statistics below use only sessions %s ***\n', mat2str(simSessions))
else
    inclS = true(nSess, 1);
end

angAll = nan(nSess, nAreas);
for s = 1:nSess
    for ar = 1:nAreas
        if ~validArea(s, ar), continue, end
        g = squeeze(Gpool(s, ar, 1, :));
        angAll(s, ar) = vecAngle(g(3) / sqrt(g(1) * g(4)));
    end
end
angFull = angAll;
angFull(~inclS, :) = NaN;

Res = struct();
rng(1)
fprintf('\nPREP done. Run the FIGURE sections below one at a time.\n')

%% ══ FIGURE 1 — Saccade-reach value angle: single sessions, all trials ══
figTag('FIGURE 1');
fprintf('\n##########################################################\n')
fprintf('FIGURE 1: saccade-reach angle, single sessions, all trials (%s)\n', angTag)
fprintf('##########################################################\n')

nA1 = zeros(1, nAreas);  m1 = nan(1, nAreas);  se1 = nan(1, nAreas);
lbl1 = cell(1, nAreas);
sem_ = @(v) std(v) / sqrt(numel(v));
fprintf('%-6s %5s | %-14s | %-18s | %-18s\n', 'Area', 'nSess', 'All sessions', 'Monkey 1', 'Monkey 2')
for ar = 1:nAreas
    v = angFull(:, ar);
    ok = ~isnan(v);
    nA1(ar) = nnz(ok);
    if nA1(ar) >= 2
        m1(ar)  = mean(v(ok));
        se1(ar) = sem_(v(ok));
    end
    s1 = '';  s2 = '';
    for mk = 1:2
        w = v(ok & monkey(:) == mk);
        if numel(w) >= 2, str = sprintf('%5.1f+-%4.1f (n=%d)', mean(w), sem_(w), numel(w));
        else, str = sprintf('(n=%d)', numel(w)); end
        if mk == 1, s1 = str; else, s2 = str; end
    end
    fprintf('%-6s %5d | %5.1f+-%5.2f   | %-18s | %-18s\n', areaLabels{ar}, nA1(ar), m1(ar), se1(ar), s1, s2)
    lbl1{ar} = {sprintf('%s n = %d', areaLabels{ar}, nA1(ar)), sprintf('(%.2f° ± %.2f°)', m1(ar), se1(ar))};
end
fprintf('Mean across areas: %.2f +- %.2f deg (mean +- SEM across the %d areas of the area means)\n', ...
    mean(m1, 'omitnan'), std(m1, 'omitnan') / sqrt(nnz(~isnan(m1))), nnz(~isnan(m1)))

[mu, lo, hi] = sessionSeries(angFull, 1);
plotPolar(mu, lo, hi, lbl1, {'-'}, {'area'}, 0.25, ...
    'FIGURE 1: single sessions', '', Colors);

rng(1)
areaAnovan(angFull, monkey, areaLabels, 'FIGURE 1: area effect on the saccade-reach angle', true);

Res.fig1 = struct('angFull', angFull, 'mean', m1, 'sem', se1, 'n', nA1);

%% ══ FIGURE 1 (raw and folded) — Saccade-reach value angle raw (0-180) and folded (0-90): single sessions, one row ══
figTag('FIGURE 1 (raw and folded)');
fprintf('\n##########################################################\n')
fprintf('FIGURE 1 (raw and folded): saccade-reach angle raw (0-180) and folded (0-90), single sessions, all trials\n')
fprintf('##########################################################\n')
cosRF = nan(nSess, nAreas);
for s = 1:nSess
    for ar = 1:nAreas
        if ~validArea(s, ar) || ~inclS(s), continue, end
        g = squeeze(Gpool(s, ar, 1, :));
        if all(isfinite(g)), cosRF(s, ar) = min(max(g(3) / sqrt(g(1) * g(4)), -1), 1); end
    end
end
angRawRF = acosd(cosRF);
angFldRF = foldAngle(cosRF);
if rawAngles, angRef = angRawRF; else, angRef = angFldRF; end
fprintf('Check: %s angle here vs FIGURE 1, max abs difference = %.3g deg (0 expected)\n', angTag, ...
    max(abs(angRef - angFull), [], 'all', 'omitnan'))

YRF = cat(3, angRawRF, angFldRF);
[muRF, loRF, hiRF] = sessionSeries(YRF, 1:2);
semRF = muRF - loRF;
nRF   = reshape(sum(~isnan(YRF), 1), nAreas, 2);
mdRF  = nan(1, nAreas);  sdRF = nan(1, nAreas);
fprintf('\n=== Single sessions: angle (deg, mean +- SEM across sessions) ===\n')
fprintf('%-6s %5s | %-16s | %-16s | %-16s | %s\n', 'Area', 'nSess', 'raw 0-180', 'folded 0-90', 'raw - folded', '> 90 deg')
for ar = 1:nAreas
    ok = ~isnan(angRawRF(:, ar));
    d  = angRawRF(ok, ar) - angFldRF(ok, ar);
    mdRF(ar) = mean(d);  sdRF(ar) = std(d) / sqrt(numel(d));
    fprintf('%-6s %5d | %6.2f +- %5.2f  | %6.2f +- %5.2f  | %6.2f +- %5.2f  | %d\n', areaLabels{ar}, nRF(ar, 1), ...
        muRF(ar, 1), semRF(ar, 1), muRF(ar, 2), semRF(ar, 2), mdRF(ar), sdRF(ar), nnz(angRawRF(ok, ar) > 90))
end
okA = ~isnan(muRF(:, 1)) & ~isnan(muRF(:, 2));
mA  = mean(muRF(okA, :), 1);  sA = std(muRF(okA, :), 0, 1) / sqrt(nnz(okA));
dA  = muRF(okA, 1) - muRF(okA, 2);
fprintf('%-6s %5s | %6.2f +- %5.2f  | %6.2f +- %5.2f  | %6.2f +- %5.2f  |\n', 'Mean', '', mA(1), sA(1), mA(2), sA(2), ...
    mean(dA), std(dA) / sqrt(numel(dA)))
fprintf(['(last row: mean +- SEM across the %d area means; > 90 deg = sessions with a negative cosine, the only ones ' ...
    'changed by folding)\n'], nnz(okA))

TRF = condAnovan(YRF, {'raw', 'folded'}, monkey, areaLabels, ...
    'FIGURE 1 (raw and folded) | single sessions | Condition = raw vs folded', false);
pTRF = nan(1, nAreas);  tTRF = nan(1, nAreas);  pIntRF = NaN;  postRun = false;
if ~isempty(TRF), pIntRF = TRF.p(contains(TRF.terms, 'Condition') & contains(TRF.terms, 'Area')); end
if isempty(pIntRF) || isnan(pIntRF)
    pIntRF = NaN;
    fprintf('Condition x Area interaction not available: post-hoc not run.\n')
elseif pIntRF >= 0.05
    fprintf('Condition x Area interaction n.s. (p = %.4g): post-hoc per area not run.\n', pIntRF)
else
    postRun = true;
    fprintf('\nPost-hoc per area (Condition x Area p = %.4g): paired t-test raw vs folded across sessions, Bonferroni x %d areas\n', ...
        pIntRF, nAreas)
    fprintf('%-6s %5s | %-16s | %8s %8s | %10s\n', 'Area', 'nSess', 'raw - folded', 't', 'df', 'p(Bonf)')
    for ar = 1:nAreas
        ok = ~isnan(angRawRF(:, ar)) & ~isnan(angFldRF(:, ar));
        if nnz(ok) < 3, fprintf('%-6s %5d | (too few sessions)\n', areaLabels{ar}, nnz(ok)); continue, end
        d = angRawRF(ok, ar) - angFldRF(ok, ar);
        if all(d == 0)
            pTRF(ar) = 1;
            fprintf('%-6s %5d | %6.2f +- %5.2f  | %8s %8s | %10s  (no session > 90 deg)\n', areaLabels{ar}, nnz(ok), 0, 0, '-', '-', '1')
            continue
        end
        [~, pp, ~, st] = ttest(angRawRF(ok, ar), angFldRF(ok, ar));
        tTRF(ar) = st.tstat;  pTRF(ar) = min(1, pp * nAreas);
        fprintf('%-6s %5d | %6.2f +- %5.2f  | %8.3f %8d | %10.4g %s\n', areaLabels{ar}, nnz(ok), mean(d), ...
            std(d) / sqrt(numel(d)), st.tstat, st.df, pTRF(ar), pStars(pTRF(ar)))
    end
end

lblRF = cell(1, nAreas);
for ar = 1:nAreas
    if ~postRun
        sPost = 'post-hoc not run';
    elseif isnan(pTRF(ar))
        sPost = '(too few sessions)';
    elseif isnan(tTRF(ar))
        sPost = sprintf('t = -, p = %.3g', pTRF(ar));
    else
        sPost = sprintf('t = %.2f, p = %.3g', tTRF(ar), pTRF(ar));
    end
    lblRF{ar} = {sprintf('%s n = %d', areaLabels{ar}, nRF(ar, 1)), ...
        sprintf('raw - folded %.2f° ± %.2f°', mdRF(ar), sdRF(ar)), sPost};
end
ttlRF = {'FIGURE 1 (raw and folded): single sessions'};
if ~isempty(TRF)
    sA1 = '';
    for k = 1:numel(TRF.terms)
        if strcmpi(TRF.terms{k}, 'Session'), continue, end
        sA1 = [sA1 sprintf('%s F(%d,%d) = %.2f, p = %.3g;   ', strrep(TRF.terms{k}, '*', ' x '), TRF.df(k), TRF.dfErr, ...
            TRF.F(k), TRF.p(k))];
    end
    ttlRF{2} = ['ANOVAN (session blocking): ' sA1(1:end-4)];
end
plotPolar(muRF, loRF, hiRF, lblRF, {'-', '--'}, {'area', 'area'}, [0.25 0.15], ...
    ttlRF, 'solid = raw (0-180), dashed = folded (0-90); p = Bonferroni-corrected paired t-test', Colors, 1);
Res.fig1rawFolded = struct('angRaw', angRawRF, 'angFolded', angFldRF, 'mean', muRF, 'sem', semRF, 'n', nRF, ...
    'diffMean', mdRF, 'diffSem', sdRF, 'meanAreas', mA, 'semAreas', sA, 'anovan', TRF, 'pInteraction', pIntRF, ...
    'tPost', tTRF, 'pPostBonf', pTRF);

%% ══ FIGURE 1E — Saccade-reach value angle under alternative regression models  ══
figTag('FIGURE 1E');
fprintf('\n##########################################################\n')
fprintf('FIGURE 1E: saccade-reach value angle under alternative regression models\n')
fprintf('##########################################################\n')
rng(1)
if ~exist('Gmod', 'var') || all(isnan(Gmod(:)))
    fprintf('No model-family vectors in the data: run the computation (runCompute = true, runModels = true) with the current script.\n')
else
    nMod = numel(modNames);
    nCmp = size(modCmp, 1);
    okS  = any(validArea, 2) & inclS;
    ms_  = @(v) sprintf('%5.1f+-%4.1f', mean(v), std(v) / sqrt(numel(v)));

    fprintf('Models (value axis = value coefficient):\n')
    for m = 1:nMod, fprintf('  %d  %-32s %s\n', m, modNames{m}, strjoin(modTerms{m}, ' + ')), end
    fprintf('Comparisons (second - first):\n')
    for j = 1:nCmp, fprintf('  %-24s = model %d - model %d\n', modCmpNames{j}, modCmp(j, 2), modCmp(j, 1)), end
    fprintf('\nTrials per regression (the same in every model): saccade median %.0f [min %d max %d] | reach median %.0f [min %d max %d]\n', ...
        median(nTrMod(okS, 1), 'omitnan'), min(nTrMod(okS, 1)), max(nTrMod(okS, 1)), ...
        median(nTrMod(okS, 2), 'omitnan'), min(nTrMod(okS, 2)), max(nTrMod(okS, 2)))
    fprintf('Trials excluded relative to FIGURE 1 (missing values in an added predictor): saccade %d, reach %d (sum over sessions); sessions affected: %d\n', ...
        sum(nDropMod(okS, 1), 'omitnan'), sum(nDropMod(okS, 2), 'omitnan'), nnz(any(nDropMod(okS, :) > 0, 2)))
    iEye = find(cellfun(@(tm) any(ismember(tm, {'eyex', 'eyey'})), modTerms));
    if ~isempty(iEye) && exist('eyeDrop', 'var') == 1
        hasE = okS & any(~isnan(Gmod(:, :, iEye(1), 1)), 2);
        fprintf(['Eye models (%s): fitted in %d of %d sessions (window %d ms around each bin centre); trials without eye data ' ...
            'at the bin, left out of the eye models only: saccade %d, reach %d (sum over sessions and areas)\n'], ...
            strjoin(modNames(iEye), ', '), nnz(hasE), nnz(okS), eyeWinMs, sum(sum(eyeDrop(hasE, :, 1), 'omitnan')), ...
            sum(sum(eyeDrop(hasE, :, 2), 'omitnan')))
    end
    fprintf('\n%-3s %-32s %8s | %-24s | %-24s\n', '', 'Model', 'sessions', 'value VIF, saccade', 'value VIF, reach')
    for m = 1:nMod
        v = reshape(vifMod(okS, m, :), [], 2);
        v = v(all(~isnan(v), 2), :);
        if isempty(v), fprintf('%-3d %-32s %8d | not fitted\n', m, modNames{m}, 0); continue, end
        fprintf('%-3d %-32s %8d | %6.2f [p95 %7.2f]     | %6.2f [p95 %7.2f]\n', m, modNames{m}, size(v, 1), ...
            median(v(:, 1)), prctile(v(:, 1), 95), median(v(:, 2)), prctile(v(:, 2), 95))
    end
    fprintf('(median and 95th percentile across sessions; sessions = sessions where the model was fitted in both effectors)\n')

    angM = nan(nSess, nAreas, nMod);
    for s = find(okS)'
        for ar = find(validArea(s, :))
            for m = 1:nMod
                g = squeeze(Gmod(s, ar, m, :));
                if all(isfinite(g)), angM(s, ar, m) = vecAngle(g(3) / sqrt(g(1) * g(4))); end
            end
        end
    end
    same = okS & all(nDropMod == 0, 2);
    dChk = max(abs(angM(same, :, 1) - angFull(same, :)), [], 'all', 'omitnan');
    fprintf('\nCheck: model 1 vs FIGURE 1 (sessions with no excluded trials), max abs difference = %.3g deg (0 expected with designMode = full)\n', dChk)

    fprintf('\n=== Single sessions: angle (deg, mean +- SEM across sessions, n sessions) ===\n')
    h = sprintf('%-6s |', 'Area');
    for m = 1:nMod, h = [h sprintf(' %-19s', sprintf('model %d', m))]; end
    fprintf('%s\n', h)
    for ar = 1:nAreas
        s = sprintf('%-6s |', areaLabels{ar});
        for m = 1:nMod
            v = angM(~isnan(angM(:, ar, m)), ar, m);
            if numel(v) < 2, s = [s sprintf(' %-19s', '-')]; else, s = [s sprintf(' %s (%3d)  ', ms_(v), numel(v))]; end
        end
        fprintf('%s\n', s)
    end

    dS = cell(nAreas, nCmp);  pT = nan(nAreas, nCmp);
    for j = 1:nCmp
        for ar = 1:nAreas
            d = angM(:, ar, modCmp(j, 2)) - angM(:, ar, modCmp(j, 1));
            dS{ar, j} = d(~isnan(d));
            if numel(dS{ar, j}) >= 3, [~, pT(ar, j)] = ttest(dS{ar, j}); end
        end
        pT(:, j) = adjustP(pT(:, j), pAdjust);
    end
    cmpFig = modCmpNames;  aEL = [];
    if ~isempty(Gel)
        aEL = nan(nSess, nAreas, 2);
        for hh = 1:2
            G = reshape(Gel(:, :, :, hh, :), nSess, nAreas, [], 4);
            aEL(:, :, hh) = mean(vecAngle(G(:, :, :, 3) ./ sqrt(G(:, :, :, 1) .* G(:, :, :, 4))), 3, 'omitnan');
        end
        aEL(repmat(~(validArea & inclS), 1, 1, 2)) = NaN;
        pEL = nan(nAreas, 1);
        for ar = 1:nAreas
            d = aEL(:, ar, 1) - aEL(:, ar, 2);
            dS{ar, nCmp + 1} = d(~isnan(d));
            if numel(dS{ar, nCmp + 1}) >= 3, [~, pEL(ar)] = ttest(dS{ar, nCmp + 1}); end
        end
        pT(:, nCmp + 1) = adjustP(pEL, pAdjust);
        cmpFig = [modCmpNames, {'Early - Late'}];
        fprintf(['\n=== Single sessions: early vs late in the session (saccade-reach angle, deg, mean +- SEM across sessions; ' ...
            '%d draws, trials per vector matched: median %.0f) ===\n'], size(Gel, 3), median(nUsedEL, 'omitnan'))
        fprintf('%-6s %5s | %-13s %-13s | %-13s %8s\n', 'Area', 'nSess', 'early', 'late', 'early - late', 'p(adj)')
        for ar = 1:nAreas
            d = dS{ar, nCmp + 1};
            if numel(d) < 3, continue, end
            k = isfinite(aEL(:, ar, 1)) & isfinite(aEL(:, ar, 2));
            fprintf('%-6s %5d | %-13s %-13s | %-13s %8.4f\n', areaLabels{ar}, numel(d), ms_(aEL(k, ar, 1)), ...
                ms_(aEL(k, ar, 2)), ms_(d), pT(ar, nCmp + 1))
        end
        fprintf(['early / late = first / second half of each effector''s novel blocks in temporal order; p = paired t-test ' ...
            'across sessions, adjusted across areas (%s).\n'], pAdjust)
    else
        fprintf('\nEarly vs late: no data (runEarlyLate = false).\n')
    end
    if exist('Gwin', 'var') && ~all(isnan(Gwin(:)))
        wNames = {sprintf('Window %d to %d ms', winPostMs), sprintf('Pre-stimulus %d to %d ms', winPreMs)};
        aWin = nan(nSess, nAreas, 2);
        for w = 1:2
            G = reshape(Gwin(:, :, w, :), nSess, nAreas, 4);
            aWin(:, :, w) = vecAngle(G(:, :, 3) ./ sqrt(G(:, :, 1) .* G(:, :, 4)));
        end
        aWin(repmat(~(validArea & inclS), 1, 1, 2)) = NaN;
        nC0 = numel(cmpFig);
        for w = 1:2
            pW = nan(nAreas, 1);
            for ar = 1:nAreas
                d = aWin(:, ar, w) - angFull(:, ar);
                dS{ar, nC0 + w} = d(~isnan(d));
                if numel(dS{ar, nC0 + w}) >= 3, [~, pW(ar)] = ttest(dS{ar, nC0 + w}); end
            end
            pT(:, nC0 + w) = adjustP(pW, pAdjust);
        end
        cmpFig = [cmpFig, wNames];
        fprintf(['\n=== Single sessions: window-averaged vectors minus the paper angle (peak bin, FIGURE 1) ' ...
            '(deg, mean +- SEM across sessions), paired t-test adjusted across areas (%s) ===\n'], pAdjust)
        fprintf('%-6s | %-34s | %-34s\n', 'Area', wNames{1}, wNames{2})
        for ar = 1:nAreas
            str = sprintf('%-6s |', areaLabels{ar});
            for w = 1:2
                d = dS{ar, nC0 + w};
                if numel(d) < 3, str = [str sprintf(' %-34s |', '-')]; else, str = [str sprintf(' %s (%3d) p=%7.4f  |', ms_(d), numel(d), pT(ar, nC0 + w))]; end
            end
            fprintf('%s\n', str)
        end
    else
        fprintf('\nWindow-averaged vectors: not in the data.\n')
    end
    fprintf('\n=== Single sessions: paired differences (deg, mean +- SEM across sessions), paired t-test adjusted across areas (%s) ===\n', pAdjust)
    h = sprintf('%-6s |', 'Area');
    for j = 1:nCmp, h = [h sprintf(' %-22s |', modCmpNames{j})]; end
    fprintf('%s\n', h)
    for ar = 1:nAreas
        s = sprintf('%-6s |', areaLabels{ar});
        for j = 1:nCmp
            d = dS{ar, j};
            if numel(d) < 3, s = [s sprintf(' %-22s |', '-')]; else, s = [s sprintf(' %s p=%7.4f  |', ms_(d), pT(ar, j))]; end
        end
        fprintf('%s\n', s)
    end

    base  = ~isnan(angM(:, :, 1));
    fullM = false(1, nMod);
    for m = 1:nMod, fullM(m) = all(~isnan(angM(:, :, m)) | ~base, 'all'); end
    idxA = find(fullM);
    if numel(idxA) < nMod
        fprintf('\nANOVAN without: %s (not fitted in every session; see the paired comparisons).\n', strjoin(modNames(~fullM), ', '))
    end
    condAnovan(angM(:, :, idxA), modNames(idxA), monkey, areaLabels, 'FIGURE 1E | single sessions | Model', false);

    validM = ~any(isnan(Gmod), 4) & (validArea & inclS);
    GlM = cell(1, nAreas);
    for ar = 1:nAreas
        GlM{ar} = cell(1, nMod);
        for m = 1:nMod
            Gq = reshape(Gmod(:, ar, m, :), nSess, 4);
            Gq(~validM(:, ar, m), :) = 0;
            GlM{ar}{m} = Gq;
        end
    end

    muM = nan(nAreas, nMod);  sdM = nan(nAreas, nMod);
    for ar = 1:nAreas
        for m = 1:nMod
            sess = find(validM(:, ar, m));
            if numel(sess) < 3, continue, end
            Rb = bootPools(GlM{ar}(m), sess, monkey, nBoot, [1 1]);
            muM(ar, m) = Rb.point(1);  sdM(ar, m) = Rb.sd(1);
        end
    end
    fprintf('\n=== Pseudo-population, all neurons, all trials: angle (deg) +- SD across session bootstraps ===\n')
    h = sprintf('%-6s |', 'Area');
    for m = 1:nMod, h = [h sprintf(' %-13s', sprintf('model %d', m))]; end
    fprintf('%s\n', h)
    for ar = 1:nAreas
        s = sprintf('%-6s |', areaLabels{ar});
        for m = 1:nMod, s = [s sprintf(' %5.1f+-%4.1f  ', muM(ar, m), sdM(ar, m))]; end
        fprintf('%s\n', s)
    end

    dP = nan(nAreas, nCmp);  dLo = nan(nAreas, nCmp);  dHi = nan(nAreas, nCmp);  pB = nan(nAreas, nCmp);
    for j = 1:nCmp
        for ar = 1:nAreas
            sess = find(validM(:, ar, modCmp(j, 1)) & validM(:, ar, modCmp(j, 2)));
            if numel(sess) < 3, continue, end
            Rb = bootPools(GlM{ar}(modCmp(j, :)), sess, monkey, nBoot, [1 2]);
            dP(ar, j) = Rb.dPoint;  dLo(ar, j) = Rb.dLo;  dHi(ar, j) = Rb.dHi;  pB(ar, j) = Rb.dP;
        end
        pB(:, j) = adjustP(pB(:, j), pAdjust);
    end
    fprintf('\n=== Pseudo-population: paired differences (deg) [95%% CI], bootstrap p adjusted across areas (%s) ===\n', pAdjust)
    h = sprintf('%-6s |', 'Area');
    for j = 1:nCmp, h = [h sprintf(' %-28s |', modCmpNames{j})]; end
    fprintf('%s\n', h)
    for ar = 1:nAreas
        s = sprintf('%-6s |', areaLabels{ar});
        for j = 1:nCmp
            if isnan(dP(ar, j)), s = [s sprintf(' %-28s |', '-')]; continue, end
            s = [s sprintf(' %5.1f [%5.1f %5.1f] p=%6.3f |', dP(ar, j), dLo(ar, j), dHi(ar, j), pB(ar, j))];
        end
        fprintf('%s\n', s)
    end

    jE = nan(1, nCmp);  jLo = nan(1, nCmp);  jHi = nan(1, nCmp);  jP = nan(1, nCmp);  jN = zeros(1, nCmp);
    RjM = cell(1, nCmp);
    for j = 1:nCmp
        c  = modCmp(j, :);
        vJ = validM(:, :, c(1)) & validM(:, :, c(2));
        Rj = bootAreas(@(w, ar) poolAngles(w, GlM{ar}, c), vJ, monkey, nBoot, 2, 3);
        if isempty(Rj), continue, end
        Rj = jointContrasts(Rj, [-1 1], 'none');
        jE(j) = Rj.cEst;  jLo(j) = Rj.cLo;  jHi(j) = Rj.cHi;  jP(j) = Rj.cP;  jN(j) = numel(Rj.areas);
        RjM{j} = Rj;
    end
    jPa = adjustP(jP, pAdjust);
    fprintf('\n=== Pseudo-population, joint session bootstrap across areas: mean difference across areas (deg) ===\n')
    fprintf('%-24s %6s | %-24s %8s %8s | %s\n', 'Comparison', 'areas', 'estimate [95% CI]', 'p', 'p(adj)', 'largest |95% CI bound| in one area')
    for j = 1:nCmp
        if jN(j) == 0, fprintf('%-24s  too few areas\n', modCmpNames{j}); continue, end
        bnd = max(abs([dLo(:, j); dHi(:, j)]), [], 'omitnan');
        fprintf('%-24s %6d | %6.2f [%6.2f %6.2f]   %8.4f %8.4f | %5.1f deg\n', modCmpNames{j}, jN(j), jE(j), jLo(j), jHi(j), jP(j), jPa(j), bnd)
    end
    fprintf('p = two-sided bootstrap (sessions resampled once for all areas, within monkey); p(adj) = %s across the %d comparisons.\n', pAdjust, nCmp)

    oF = 1:numel(cmpFig);
    iI = find(strcmp(cmpFig, '-Image ID'));  iR = find(strcmp(cmpFig, '-RT'));
    if ~isempty(iI) && ~isempty(iR), oF(iI) = [];  oF = [oF(1:find(oF == iR)), iI, oF(find(oF == iR) + 1:end)]; end
    lF = cmpFig(oF);
    lF = strrep(lF, 'Block for image ID', 'Block');
    lF = strrep(lF, 'Cum. reward for image ID', 'Cum. reward');
    lF = strrep(lF, 'Trial number for image ID', 'Trial number');
    lF(strncmp(lF, 'Window ', 7)) = {'Fixed large windows'};
    lF(strncmp(lF, 'Pre-stimulus', 12)) = {'Prestimulus'};
    lF = regexprep(lF, '^[+-]\s*', '');
    plotModelSessByVar(dS(:, oF), pT(:, oF), areaLabels, lF, Colors, ...
        'FIGURE 1E (by variable): change in angle vs the paper model, single sessions');
    Res.fig1e = struct('angM', angM, 'pseudoAngle', muM, 'pseudoSD', sdM, 'diffPseudo', dP, 'diffLo', dLo, ...
        'diffHi', dHi, 'pPseudo', pB, 'jointEst', jE, 'jointLo', jLo, 'jointHi', jHi, 'jointP', jPa, 'vif', vifMod);
    Res.fig1e.joint = RjM;
    Res.fig1e.earlyLate = struct('angle', aEL, 'nTrials', nUsedEL, 'order', {cmpFig});
    if exist('aWin', 'var'), Res.fig1e.window = aWin; end
end

%% ══ FIGURE 1F — Sign of the saccade-reach value relation: raw (0-180) vs folded angles, signed cosine ══
figTag('FIGURE 1F');
fprintf('\n##########################################################\n')
fprintf('FIGURE 1F: raw (0-180) vs folded (0-90) saccade-reach value angle, signed cosine\n')
fprintf('##########################################################\n')
rng(1)
cosS = nan(nSess, nAreas);
for s = 1:nSess
    for ar = 1:nAreas
        if ~validArea(s, ar) || ~inclS(s), continue, end
        g = squeeze(Gpool(s, ar, 1, :));
        if all(isfinite(g)), cosS(s, ar) = min(max(g(3) / sqrt(g(1) * g(4)), -1), 1); end
    end
end
angRaw = acosd(cosS);
angFld = foldAngle(cosS);
if rawAngles, angRef = angRaw; else, angRef = angFld; end
fprintf('Check: %s angle here vs FIGURE 1, max abs difference = %.3g deg (0 expected)\n', angTag, ...
    max(abs(angRef - angFull), [], 'all', 'omitnan'))

pC = nan(1, nAreas);
for ar = 1:nAreas
    v = cosS(~isnan(cosS(:, ar)), ar);
    if numel(v) >= 3, [~, pC(ar)] = ttest(v); end
end
pC = adjustP(pC, pAdjust);

msA = @(v) sprintf('%5.1f+-%4.1f', mean(v), std(v) / sqrt(numel(v)));
fprintf('\n=== Single sessions: raw vs folded angle (deg, mean +- SEM across sessions) and signed cosine ===\n')
fprintf('%-6s %5s | %-12s | %-12s | %-12s | %-12s | %-16s %8s\n', 'Area', 'nSess', '> 90 deg', 'raw 0-180', ...
    'folded 0-90', 'raw - folded', 'signed cosine', 'p(adj)')
for ar = 1:nAreas
    ok = ~isnan(cosS(:, ar));
    n  = nnz(ok);
    if n < 3, fprintf('%-6s %5d | (too few sessions)\n', areaLabels{ar}, n); continue, end
    c  = cosS(ok, ar);
    fprintf('%-6s %5d | %3d (%3.0f%%)   | %s  | %s  | %s  | %6.3f+-%5.3f  %8.4f\n', areaLabels{ar}, n, ...
        nnz(c < 0), 100 * mean(c < 0), msA(angRaw(ok, ar)), msA(angFld(ok, ar)), ...
        msA(angRaw(ok, ar) - angFld(ok, ar)), mean(c), std(c) / sqrt(n), pC(ar))
end
fprintf(['> 90 deg = sessions with a negative cosine (changed by folding). p = one-sample t-test of the signed cosine ' ...
    'vs 0 across sessions, adjusted across areas (%s).\n'], pAdjust)

cosP = nan(nAreas, 3);  cosLo = nan(nAreas, 3);  cosHi = nan(nAreas, 3);
fprintf('\n=== Pseudo-population, all neurons, all trials: point [95%% CI across session bootstraps, nBoot = %d] ===\n', nBoot)
fprintf('%-6s %5s | %-24s | %-24s | %-24s\n', 'Area', 'nSess', 'signed cosine', 'raw angle 0-180', 'folded angle 0-90')
for ar = 1:nAreas
    sess = find(validArea(:, ar) & inclS);
    if numel(sess) < 3, fprintf('%-6s %5d | (too few sessions)\n', areaLabels{ar}, numel(sess)); continue, end
    Gq = reshape(Gpool(:, ar, 1, :), nSess, 4);
    Gq(isnan(Gq)) = 0;
    Rb = bootSeries(@(w) signedPool(w, Gq), sess, monkey, nBoot, nSess);
    cosP(ar, :) = Rb.point;  cosLo(ar, :) = Rb.lo;  cosHi(ar, :) = Rb.hi;
    fprintf('%-6s %5d | %6.3f [%6.3f %6.3f]   | %5.1f [%5.1f %5.1f]      | %5.1f [%5.1f %5.1f]\n', areaLabels{ar}, numel(sess), ...
        Rb.point(1), Rb.lo(1), Rb.hi(1), Rb.point(2), Rb.lo(2), Rb.hi(2), Rb.point(3), Rb.lo(3), Rb.hi(3))
end
fprintf('A 95%% CI of the signed cosine entirely below 0 = consistent sign reversal; entirely above 0 = same sign.\n')
Res.fig1f = struct('cosSess', cosS, 'angRaw', angRaw, 'angFolded', angFld, 'pCos', pC, ...
    'cosPseudo', cosP, 'cosPseudoLo', cosLo, 'cosPseudoHi', cosHi);

%% ══ FIGURE 1G — Single-neuron sign of value coding, saccade vs reach ══
figTag('FIGURE 1G');
fprintf('\n##########################################################\n')
fprintf('FIGURE 1G: single-neuron sign of value coding, saccade vs reach\n')
fprintf('##########################################################\n')
rng(1)
if ~exist('neuSign', 'var') || all(cellfun(@isempty, neuSign(:)))
    fprintf('No single-neuron value betas in the data: run the computation (runCompute = true) with this script.\n')
else
    clsName = {'neither', 'saccade only', 'reach only', 'both, same sign', 'both, opposite signs'};
    cntA  = zeros(nAreas, 5);
    nb    = nan(nAreas, 7);
    neuAr = cell(nAreas, 1);
    for ar = 1:nAreas
        Mn = vertcat(neuSign{validArea(:, ar) & inclS, ar});
        if isempty(Mn), continue, end
        Mn = Mn(all(isfinite(Mn), 2), :);
        neuAr{ar} = Mn;
        N    = size(Mn, 1);
        sigE = Mn(:, 3) < alphaSig;
        sigA = Mn(:, 4) < alphaSig;
        same = sigE & sigA & sign(Mn(:, 1)) == sign(Mn(:, 2));
        opp  = sigE & sigA & sign(Mn(:, 1)) ~= sign(Mn(:, 2));
        cntA(ar, :) = [nnz(~sigE & ~sigA), nnz(sigE & ~sigA), nnz(~sigE & sigA), nnz(same), nnz(opp)];
        nNull = alphaSig / 2 * (nnz(sigE) + nnz(sigA));
        pExc  = 1 - binocdf(nnz(opp) - 1, N, min(nNull / N, 1));
        nb(ar, :) = [N, nnz(sigE), nnz(sigA), nnz(sigE & sigA), nnz(opp), nNull, pExc];
    end
    nb(:, 7) = adjustP(nb(:, 7), pAdjust);
    okA = cntA(:, 1) + sum(cntA(:, 2:5), 2) > 0;
    Ntot = sum(cntA, 2);

    fprintf('\n=== (B) Single neurons: value coding at the Figure 1 bins (significant = p < %.2f), %% of ALL neurons of the area ===\n', alphaSig)
    fprintf('%-6s %6s | %-12s %-12s %-12s %-12s %-12s | %-15s | %-24s\n', 'Area', 'N', clsName{1}, 'sacc only', 'reach only', ...
        'both same', 'both opp', 'opp/(same+opp)', 'opposite vs chance')
    for ar = 1:nAreas
        if ~okA(ar), fprintf('%-6s (no neurons)\n', areaLabels{ar}); continue, end
        c = cntA(ar, :);  n = Ntot(ar);
        fprintf('%-6s %6d | %4d (%4.1f%%) %4d (%4.1f%%) %4d (%4.1f%%) %4d (%4.1f%%) %4d (%4.1f%%) | %4.1f%% (%d/%d) | %3d vs %5.1f  p(adj)=%.4f\n', ...
            areaLabels{ar}, n, c(1), 100 * c(1) / n, c(2), 100 * c(2) / n, c(3), 100 * c(3) / n, c(4), 100 * c(4) / n, ...
            c(5), 100 * c(5) / n, 100 * c(5) / max(c(4) + c(5), 1), c(5), c(4) + c(5), nb(ar, 5), nb(ar, 6), nb(ar, 7))
    end
    fprintf(['opp/(same+opp) = fraction of the neurons coding value for both effectors that flip sign.\n' ...
        'chance = conservative number of opposite-sign neurons expected from false positives: %.1f%% x (saccade-significant + ' ...
        'reach-significant neurons); p = one-sided binomial test, adjusted across areas (%s).\n'], 100 * alphaSig / 2, pAdjust)

    fprintf('\n=== (B) Chi-square tests across areas ===\n')
    [X2, df, pX, minE] = chi2Counts(cntA(okA, :));
    fprintf('Overall (areas x 5 classes): chi2(%d) = %.2f, p = %.4g  (smallest expected count %.1f)\n', df, X2, pX, minE)
    clsPlot = [3 2 4 5];
    pClass  = nan(1, 4);
    for i = 1:4
        k = clsPlot(i);
        [X2, df, pClass(i), minE] = chi2Counts([cntA(okA, k), Ntot(okA) - cntA(okA, k)]);
        fprintf('%-22s (in class vs all other neurons, areas): chi2(%d) = %7.2f, p = %.4g, p(Bonferroni x 4) = %.4g  (smallest expected %.1f)\n', ...
            clsName{k}, df, X2, pClass(i), min(1, 4 * pClass(i)), minE)
    end
    pClass = min(1, 4 * pClass);
    [X2, df, pF, minE] = chi2Counts(cntA(okA, [5 4]));
    fprintf('Flip rate among both-effector neurons (opposite vs same, areas): chi2(%d) = %.2f, p = %.4g  (smallest expected %.1f)\n', df, X2, pF, minE)

    arIdx = find(okA)';
    nPair = nchoosek(numel(arIdx), 2);
    fprintf('\nPairwise area comparisons per class (2 x 2 chi-square, Bonferroni across the %d pairs), pairs with p(adj) < 0.05:\n', nPair)
    pPairM = nan(nAreas, nAreas, 4);
    for i = 1:4
        k = clsPlot(i);
        s = '';
        for a1 = 1:numel(arIdx)
            for a2 = a1 + 1:numel(arIdx)
                u = arIdx(a1);  v = arIdx(a2);
                [~, ~, pp] = chi2Counts([cntA([u v], k), Ntot([u v]) - cntA([u v], k)]);
                pp = min(1, pp * nPair);
                pPairM(u, v, i) = pp;
                if pp < 0.05
                    s = [s sprintf('  %s-%s (%.1f%% vs %.1f%%, p = %.3g)', areaLabels{u}, areaLabels{v}, ...
                        100 * cntA(u, k) / Ntot(u), 100 * cntA(v, k) / Ntot(v), pp)];
                end
            end
        end
        if isempty(s), s = '  none'; end
        fprintf('%-22s:%s\n', clsName{k}, s)
    end

    flipR    = 100 * cntA(:, 5) ./ max(cntA(:, 4) + cntA(:, 5), 1);
    pFlip    = pF;
    pFlipPair = nan(nAreas, nAreas);
    s = '';
    for a1 = 1:numel(arIdx)
        for a2 = a1 + 1:numel(arIdx)
            u = arIdx(a1);  v = arIdx(a2);
            [~, ~, pp] = chi2Counts(cntA([u v], [5 4]));
            pp = min(1, pp * nPair);
            pFlipPair(u, v) = pp;
            if pp < 0.05
                s = [s sprintf('  %s-%s (%.1f%% vs %.1f%%, p = %.3g)', areaLabels{u}, areaLabels{v}, flipR(u), flipR(v), pp)];
            end
        end
    end
    if isempty(s), s = '  none'; end
    fprintf('%-22s:%s\n', 'flip rate (opp/both)', s)

    G = [];
    if runGLMM
        aV = [];  sV = [];  kV = [];
        for ar = 1:nAreas
            for s = find(validArea(:, ar) & inclS)'
                Ms = neuSign{s, ar};
                if isempty(Ms), continue, end
                Ms = Ms(all(isfinite(Ms), 2), :);
                kk = neuClass(Ms, alphaSig);
                aV = [aV; repmat(ar, numel(kk), 1)];  sV = [sV; repmat(s, numel(kk), 1)];  kV = [kV; kk];
            end
        end
        cntChk = accumarray([aV kV], 1, [nAreas 5]);
        fprintf('\n=== (B) Mixed-effects check: inClass ~ area + (1 | session), binomial (session = random effect) ===\n')
        fprintf('Check: neuron counts per area and class identical to the chi-square table: %d\n', isequal(cntChk, cntA))
        G = struct('p', nan(1, 5), 'F', nan(1, 5), 'df', nan(5, 2), 'pPair', nan(nAreas, nAreas, 5));
        tName = [clsName(clsPlot), {'flip rate (opp/both)'}];
        for i = 1:5
            if i <= 4
                yv = double(kV == clsPlot(i));  ok = true(size(kV));
            else
                ok = kV >= 4;  yv = double(kV(ok) == 5);
            end
            Rg = glmmAreas(yv, aV(ok), sV(ok), areaLabels);
            if ~isempty(Rg.msg), fprintf('%-22s: model failed (%s)\n', tName{i}, Rg.msg); continue, end
            nBon = 4 * (i <= 4) + (i == 5);
            G.F(i) = Rg.F;  G.df(i, :) = [Rg.df1 Rg.df2];  G.p(i) = min(1, nBon * Rg.p);
            G.pPair(:, :, i) = min(1, Rg.pPair * nPair);
            s = '';
            for a1 = 1:numel(arIdx)
                for a2 = a1 + 1:numel(arIdx)
                    u = arIdx(a1);  v = arIdx(a2);
                    if G.pPair(u, v, i) < 0.05, s = [s sprintf('  %s-%s (p = %.3g)', areaLabels{u}, areaLabels{v}, G.pPair(u, v, i))]; end
                end
            end
            if isempty(s), s = '  none'; end
            fprintf('%-22s: area F(%d,%d) = %6.2f, p = %.4g%s | pairs (Bonferroni x %d):%s\n', tName{i}, Rg.df1, Rg.df2, Rg.F, ...
                G.p(i), repmat(' (x 4)', 1, i <= 4), nPair, s)
        end
        fprintf(['Compare with the chi-square results above: differences that survive here do not depend on treating ' ...
            'neurons of the same session as independent.\n'])
    end

    plotNeuSign(neuAr, alphaSig, areaLabels, Colors, pClass, pPairM, pFlip, pFlipPair, 'FIGURE 1G: value beta per neuron, saccade vs reach');

    Res.fig1g = struct('neuronStats', nb, 'neuronCounts', cntA, 'pClass', pClass, 'pPair', pPairM, 'flipRate', flipR, ...
        'pFlip', pFlip, 'pFlipPair', pFlipPair, 'glmm', G);
end

%% ══ FIGURE 3 — Pseudo-population angles by neuron class (Extended Data Figure 4) ══
figTag('FIGURE 3');
fprintf('\n##########################################################\n')
fprintf('FIGURE 3: pseudo-population angles by neuron class (bootstrap over sessions, nBoot = %d)\n', nBoot)
fprintf('##########################################################\n')
rng(1)

qShow    = [1 5 4];
pairsQ   = [1 5; 1 4; 5 4];
pairLbl  = {'Spec-All', 'Inv-All', 'Inv-Spec'};
poolRes  = cell(nAreas, 1);
poolSess = zeros(nAreas, 1);
poolN    = zeros(nAreas, nPoolT);

for ar = 1:nAreas
    sess = find(validArea(:, ar) & inclS);
    poolSess(ar) = numel(sess);
    if numel(sess) < 3, continue, end
    Gl = cell(1, nPoolT);
    for q = 1:nPoolT
        Gq = reshape(Gpool(:, ar, q, :), nSess, 4);
        Gq(isnan(Gq)) = 0;
        Gl{q} = Gq;
        poolN(ar, q) = sum(nPool(sess, ar, q));
    end
    poolRes{ar} = bootPools(Gl, sess, monkey, nBoot, pairsQ);
end

pD = nan(nAreas, size(pairsQ, 1));
for ar = 1:nAreas
    if ~isempty(poolRes{ar}), pD(ar, :) = poolRes{ar}.dP; end
end
for j = 1:size(pairsQ, 1), pD(:, j) = adjustP(pD(:, j), pAdjust); end

fprintf(['\n=== Angle (deg, ' angTag ') by neuron class: point estimate, SD across bootstraps, [95%% CI] ===\n'])
fprintf('%-6s %5s | %-30s | %-30s | %-30s\n', 'Area', 'nSess', 'All neurons', 'Motor-system specific', 'Motor-system invariant')
for ar = 1:nAreas
    if isempty(poolRes{ar}), fprintf('%-6s %5d | (too few sessions)\n', areaLabels{ar}, poolSess(ar)); continue, end
    r = poolRes{ar};
    s = sprintf('%-6s %5d |', areaLabels{ar}, poolSess(ar));
    for q = qShow
        s = [s sprintf(' n=%4d %5.1f+-%4.1f [%5.1f %5.1f] |', poolN(ar, q), r.point(q), r.sd(q), r.lo(q), r.hi(q))];
    end
    fprintf('%s\n', s(1:end-1))
end
fprintf('(n = neurons in the pool, summed over sessions.)\n')
nBothAr = sum(nBoth(inclS, :), 1);
fprintf('Neurons significant for BOTH the value main effect and the interaction (classExclusive = %d): %s\n', classExclusive, ...
    strjoin(arrayfun(@(a) sprintf('%s %d', areaLabels{a}, nBothAr(a)), 1:nAreas, 'UniformOutput', false), ', '))

for blk = {1:3}
    jj = blk{1};
    bt = 'neuron classes (All / Specific / Invariant)';
    fprintf('\n=== Paired differences between %s (deg) [95%% CI], bootstrap p adjusted across areas (%s) ===\n', bt, pAdjust)
    fprintf('%-6s | %-26s | %-26s | %-26s\n', 'Area', [pairLbl{jj(1)} '  p'], [pairLbl{jj(2)} '  p'], [pairLbl{jj(3)} '  p'])
    for ar = 1:nAreas
        if isempty(poolRes{ar}), continue, end
        r = poolRes{ar};
        s = sprintf('%-6s |', areaLabels{ar});
        for j = jj
            s = [s sprintf(' %5.1f [%5.1f %5.1f] %6.3f |', r.dPoint(j), r.dLo(j), r.dHi(j), pD(ar, j))];
        end
        fprintf('%s\n', s(1:end-1))
    end
end

yA = [];  gC = {};  gA = {};
cn = {'All neurons', 'Specific', 'Invariant'};
for ar = 1:nAreas
    if isempty(poolRes{ar}), continue, end
    for j = 1:3
        yA(end+1) = poolRes{ar}.point(qShow(j));  gC{end+1} = cn{j};  gA{end+1} = areaLabels{ar};
    end
end
if numel(yA) >= 12
    [~, tblP, stP] = anovan(yA', {gC', gA'}, 'model', 'linear', 'varnames', {'Class', 'Area'}, 'display', 'off');
    fprintf('\nTwo-way ANOVA on the point estimates (areas treated as replicates, as in the paper): Class F(%d,%d) = %.3f, p = %.4g;  Area F(%d,%d) = %.3f, p = %.4g\n', ...
        tblP{2, 3}, tblP{end-1, 3}, tblP{2, 6}, tblP{2, 7}, tblP{3, 3}, tblP{end-1, 3}, tblP{3, 6}, tblP{3, 7})
    cc = multcompare(stP, 'Dimension', 1, 'CType', 'bonferroni', 'Display', 'off');
    for i = 1:size(cc, 1)
        fprintf('   %-12s vs %-12s: diff %6.1f deg, p (Bonferroni) = %.4g\n', stP.grpnames{1}{cc(i, 1)}, stP.grpnames{1}{cc(i, 2)}, cc(i, 4), cc(i, 6))
    end
    for j = 1:3
        fprintf('   %-12s mean of area estimates %.2f deg, mean SD across bootstraps %.2f deg\n', cn{j}, ...
            mean(yA(strcmp(gC, cn{j}))), mean(cellfun(@(x) x.sd(qShow(j)), poolRes(~cellfun(@isempty, poolRes)))))
    end
end

mu = nan(nAreas, 3);  lo = nan(nAreas, 3);  hi = nan(nAreas, 3);
for ar = 1:nAreas
    if isempty(poolRes{ar}), continue, end
    for j = 1:3
        q = qShow(j);
        mu(ar, j) = poolRes{ar}.point(q);
        if strcmp(poolBand, 'sd')
            lo(ar, j) = mu(ar, j) - poolRes{ar}.sd(q);   hi(ar, j) = mu(ar, j) + poolRes{ar}.sd(q);
        else
            lo(ar, j) = poolRes{ar}.lo(q);               hi(ar, j) = poolRes{ar}.hi(q);
        end
    end
end
plotPolar(mu, lo, hi, areaLabels, {'-', ':', '--'}, {'area', 'area', 'area'}, [0.25 0.20 0.15], ...
    'FIGURE 3: neuron classes, pseudo-population', ...
    '— All neurons    ··· Motor-system specific    - - Motor-system invariant', Colors);

Res.pools = poolRes;

Gp = cell(1, nAreas);
for ar = 1:nAreas
    Gp{ar} = cell(1, nPoolT);
    for q = 1:nPoolT
        Gq = reshape(Gpool(:, ar, q, :), nSess, 4);
        Gq(isnan(Gq)) = 0;
        Gp{ar}{q} = Gq;
    end
end
validJ = validArea & inclS;
CONq   = [-1 1 0; -1 0 1; 0 -1 1];
rng(1)
Rjc = bootAreas(@(w, ar) poolAngles(w, Gp{ar}, [1 5 4]), validJ, monkey, nBoot, 3, 3);
printJoint(Rjc, areaLabels, {'All neurons', 'Motor-system specific', 'Motor-system invariant'}, CONq, ...
    {'Specific - All', 'Invariant - All', 'Invariant - Specific'}, 'FIGURE 3 | neuron classes', pAdjust);
Res.jointClasses = Rjc;

%% ══ FIGURE 9 — Behaviorally similar sessions (Extended Data Figure 9) ══
figTag('FIGURE 9');
fprintf('\n##########################################################\n')
fprintf('FIGURE 9: behaviorally similar sessions %s\n', mat2str(simSessions))
fprintf('##########################################################\n')
rng(1)

angSel = angAll;
angSel(~isSel, :) = NaN;
nSel = sum(~isnan(angSel), 1);
mSel = nan(1, nAreas);  seSel = nan(1, nAreas);  lblS = cell(1, nAreas);
for ar = 1:nAreas
    v = angSel(~isnan(angSel(:, ar)), ar);
    if ~isempty(v), mSel(ar) = mean(v); end
    if numel(v) > 1, seSel(ar) = std(v) / sqrt(numel(v)); end
    lblS{ar} = {sprintf('%s n = %d', areaLabels{ar}, nSel(ar)), sprintf('(%.2f° ± %.2f°)', mSel(ar), seSel(ar))};
end
[mu, lo, hi] = sessionSeries(angSel, 1, 1);
plotPolar180(mu, lo, hi, lblS, 'FIGURE 9: similar sessions, single sessions', Colors);
vAll = angSel(~isnan(angSel));
fprintf('Pooled over session x area observations (n = %d): %.2f +- %.2f deg\n', numel(vAll), mean(vAll), std(vAll) / sqrt(numel(vAll)))

fprintf('\n--- Full-data saccade-reach angle: all sessions vs selected sessions ---\n')
fprintf('%-8s %6s %14s %6s %14s   %s\n', 'Area', 'nAll', 'All (deg)', 'nSel', 'Selected (deg)', 'Selected sessions')
for ar = 1:nAreas
    vA = angAll(~isnan(angAll(:, ar)), ar);
    vS = angAll(isSel & ~isnan(angAll(:, ar)), ar);
    selStr = strjoin(arrayfun(@num2str, find(isSel & ~isnan(angAll(:, ar)))', 'UniformOutput', false), ',');
    fprintf('%-8s %6d %6.1f+-%5.1f %6d %6.1f+-%5.1f   [%s]\n', areaLabels{ar}, ...
        numel(vA), mean(vA), std(vA) / sqrt(numel(vA)), ...
        numel(vS), mean(vS), std(vS) / sqrt(max(numel(vS), 1)), selStr)
end
areaAnovan(angSel, monkey, areaLabels, 'FIGURE 9: selected sessions only', false);

angSelF = min(angSel, 180 - angSel);
nSelF = sum(~isnan(angSelF), 1);
mSelF = nan(1, nAreas);  seSelF = nan(1, nAreas);  lblSF = cell(1, nAreas);
fprintf('\n--- Folded (0-90) saccade-reach angle, selected sessions only ---\n')
fprintf('%-8s %6s %16s   %s\n', 'Area', 'nSel', 'Folded (deg)', 'Selected sessions')
for ar = 1:nAreas
    v = angSelF(~isnan(angSelF(:, ar)), ar);
    if ~isempty(v), mSelF(ar) = mean(v); end
    if numel(v) > 1, seSelF(ar) = std(v) / sqrt(numel(v)); end
    lblSF{ar} = {sprintf('%s n = %d', areaLabels{ar}, nSelF(ar)), sprintf('(%.2f° ± %.2f°)', mSelF(ar), seSelF(ar))};
    selStr = strjoin(arrayfun(@num2str, find(~isnan(angSelF(:, ar)))', 'UniformOutput', false), ',');
    fprintf('%-8s %6d %7.2f +- %6.2f   [%s]\n', areaLabels{ar}, nSelF(ar), mSelF(ar), seSelF(ar), selStr)
end
vAllF = angSelF(~isnan(angSelF));
fprintf('Pooled over session x area observations (n = %d): %.2f +- %.2f deg\n', numel(vAllF), mean(vAllF), std(vAllF) / sqrt(numel(vAllF)))
fprintf('Mean across areas: %.2f +- %.2f deg (mean +- SEM across the %d areas of the area means)\n', ...
    mean(mSelF, 'omitnan'), std(mSelF, 'omitnan') / sqrt(nnz(~isnan(mSelF))), nnz(~isnan(mSelF)))
[mu, lo, hi] = sessionSeries(angSelF, 1, 1);
plotPolar(mu, lo, hi, lblSF, {'-'}, {'area'}, 0.25, ...
    'FIGURE 9: similar sessions, single sessions, folded angles', '', Colors);
areaAnovan(angSelF, monkey, areaLabels, 'FIGURE 9: selected sessions only, folded angles', true);

behavAnovan(angAll, simSessions, monkey, areaLabels, 'full-data saccade-reach angle, all sessions (as in the paper)');

muS = nan(nAreas, 1);  sdS = nan(nAreas, 1);  lblPS = cell(1, nAreas);  nSelP = zeros(nAreas, 1);
fprintf('\n=== Pseudo-population, selected sessions, all neurons, all trials: angle +- SD across session bootstraps (nBoot = %d) ===\n', nBoot)
fprintf('%-6s %5s %6s | %-14s %-16s | %s\n', 'Area', 'nSess', 'nNeu', 'angle +- SD', '[95% CI]', 'all sessions')
for ar = 1:nAreas
    sess = find(validArea(:, ar) & isSel);
    nSelP(ar) = numel(sess);
    lblPS{ar} = {sprintf('%s n = %d', areaLabels{ar}, numel(sess)), '(< 2 sessions)'};
    if numel(sess) < 2, fprintf('%-6s %5d  (fewer than 2 selected sessions)\n', areaLabels{ar}, numel(sess)); continue, end
    Gq = reshape(Gpool(:, ar, 1, :), nSess, 4);
    Gq(isnan(Gq)) = 0;
    Rb = bootPools({Gq}, sess, monkey, nBoot, [1 1]);
    muS(ar) = Rb.point(1);  sdS(ar) = Rb.sd(1);
    aAll = fullAngle(double(validArea(:, ar))', Gq);
    fprintf('%-6s %5d %6d | %5.1f +- %4.1f   [%5.1f %5.1f]   | %5.1f\n', areaLabels{ar}, numel(sess), sum(nPool(sess, ar, 1)), ...
        muS(ar), sdS(ar), Rb.lo(1), Rb.hi(1), aAll)
    lblPS{ar} = {sprintf('%s n = %d', areaLabels{ar}, numel(sess)), sprintf('(%.2f° ± %.2f°)', muS(ar), sdS(ar))};
end
fprintf('SD = standard deviation over %d bootstrap resamples of the selected sessions (within monkey); with only a few sessions per area it is a rough estimate.\n', nBoot)
plotPolar(muS, muS - sdS, muS + sdS, lblPS, {'-'}, {'area'}, 0.25, ...
    'FIGURE 9: similar sessions, pseudo-population', '', Colors);
Res.fig9 = struct('angSel', angSel, 'angSelFolded', angSelF, 'pseudoAngle', muS, 'pseudoSD', sdS, 'nSelSessions', nSelP);

%% ══ FIGURE 4E — prep: curves for the extrapolation (run once, before FIGURE 4E) ══
figTag('FIGURE 4E prep');
fprintf('\n##########################################################\n')
fprintf('FIGURE 4E prep: curves for the extrapolation (split halves %d-%d, saccade-reach without split %d-%d trials per vector)\n', ...
    min(curveGrid), max(curveGrid), min(srGrid), max(srGrid))
fprintf('##########################################################\n')
haveFit = runCurve && exist('Gsr', 'var') == 1;
if ~haveFit
    fprintf('No saccade-reach curve without split in the data: run the computation (runCompute = true, runCurve = true) with this script.\n')
else
    nG3   = numel(curveGrid);  nH3 = numel(srGrid);
    Xd0   = buildDesign(zeros(1, 5), designMode);
    nOff  = size(Xd0, 2) + 1;
    if ~isempty(nOffSet), nOff = nOffSet; end
    fprintf('Effective trials: n - %d (nOffSet = %s)\n', nOff, mat2str(nOffSet))
    nPl   = srGrid(1):5:nPredMax;
    nValSR    = max(curveGrid);
    [tf, loc] = ismember(curveGrid, srGrid);
    assert(all(tf), 'Every n of curveGrid must also be in srGrid.')
    assert(nPredMax >= max(srGrid) && mod(nPredMax - srGrid(1), 5) == 0, 'nPredMax must be >= max(srGrid), on the 5-trial grid.')

    cS  = nan(nSess, nAreas, nG3, 3);
    cX  = nan(nSess, nAreas, nH3);
    for s = 1:nSess
        for ar = 1:nAreas
            if ~validArea(s, ar) || ~inclS(s), continue, end
            Gs = nan(nG3, nSplitsCurve, 16);
            for g = 1:nG3, Gs(g, :, :) = reshape(Gfix{nMain + g}(s, ar, :, :), 1, nSplitsCurve, 16); end
            cS(s, ar, :, :) = reshape(splitCurveCos(Gs), 1, 1, nG3, 3);
            cX(s, ar, :)    = reshape(srCurveCos(reshape(Gsr(s, ar, :, :, :), nH3, nSplitsCurve, 4)), 1, 1, nH3);
        end
    end
    angS = vecAngle(cS);
    angX = vecAngle(cX);

    fprintf('Effective trials in the models: n - %d (%d regression columns + 1, designMode = %s)\n', nOff, nOff - 1, designMode)
    okAll = validArea & inclS & isfinite(cS(:, :, :, 1)) & isfinite(cS(:, :, :, 2)) & isfinite(cX(:, :, loc));
    kS = zeros(nSess, nAreas);
    hS = zeros(nSess, nAreas);
    for s = 1:nSess
        for ar = 1:nAreas
            v = reshape(okAll(s, ar, :), 1, nG3);
            j = find(~v, 1);  if isempty(j), kS(s, ar) = nG3; else, kS(s, ar) = j - 1; end
            v = reshape(isfinite(cX(s, ar, :)), 1, nH3) & validArea(s, ar) & inclS(s);
            j = find(~v, 1);  if isempty(j), hS(s, ar) = nH3; else, hS(s, ar) = j - 1; end
        end
    end
    useF = kS >= 4;
    nTrU = nTrials;
    if strcmp(designMode, 'full') && exist('nTrMod', 'var') == 1 && exist('nDropMod', 'var') == 1
        v = nTrMod + nDropMod;
        ok = all(isfinite(v), 2);
        nTrU(ok, :) = v(ok, :);
        dr = 1 - nTrU(ok, :) ./ nTrials(ok, :);
        fprintf(['Trials used by the regression (all predictors finite) in %d of %d sessions: median %.1f%% fewer than the ' ...
            'novel trials (max %.1f%%); nominal counts elsewhere.\n'], nnz(ok), nSess, 100 * median(dr(:)), 100 * max(dr(:)))
    else
        fprintf('Trials per effector: nominal novel trials (no model-family counts for designMode = %s).\n', designMode)
    end
    nFr  = numel(fracSessShow);
    kP   = zeros(nFr, nAreas);
    hP   = zeros(nFr, nAreas);
    thrP = zeros(nFr, nAreas);
    for iF = 1:nFr
        for ar = 1:nAreas
            k = useF(:, ar);
            thrP(iF, ar) = max(minSessCurve, ceil(fracSessShow(iF) * nnz(k)));
            g = find(arrayfun(@(i) nnz(k & kS(:, ar) >= i), 1:nG3) >= thrP(iF, ar), 1, 'last');
            h = find(arrayfun(@(i) nnz(k & hS(:, ar) >= i), 1:nH3) >= thrP(iF, ar), 1, 'last');
            if ~isempty(g) && ~isempty(h), kP(iF, ar) = g;  hP(iF, ar) = h; end
        end
    end
    fprintf(['Every session uses each n it reaches (fits, validation); across-session means and pseudo-population points need ' ...
        '>= max(%d, fracSessShow x the area''s sessions) sessions, fracSessShow = %s.\n'], minSessCurve, mat2str(fracSessShow))
    fprintf('%-6s %5s %8s | %-28s | %-28s\n', 'Area', 'nSess', 'dropped', 'split halves up to n (range)', 'saccade-reach up to n (range)')
    for ar = 1:nAreas
        k = useF(:, ar);
        nDr = nnz(validArea(:, ar) & inclS & ~k);
        if kP(1, ar) == 0, fprintf('%-6s %5d %8d | (fewer than %d sessions)\n', areaLabels{ar}, nnz(k), nDr, minSessCurve); continue, end
        fprintf('%-6s %5d %8d | %4d-%-4d (%2d sessions at %d) | %4d-%-4d (%2d sessions at %d)\n', areaLabels{ar}, nnz(k), nDr, ...
            min(curveGrid(kS(k, ar))), max(curveGrid(kS(k, ar))), nnz(k & kS(:, ar) >= nG3), curveGrid(end), ...
            min(srGrid(hS(k, ar))), max(srGrid(hS(k, ar))), nnz(k & hS(:, ar) >= nH3), srGrid(end))
    end
    fprintf('dropped = sessions with the area but fewer than 4 split-half points (fewer than %d trials of an effector).\n', 2 * curveGrid(4))

    fprintf('\nCheck: saccade-reach angle between split halves minus saccade-reach angle without split, same n (deg, mean +- SEM across sessions)\n')
    for ar = 1:nAreas
        if ~any(useF(:, ar)), continue, end
        d = mean(angS(useF(:, ar), ar, :, 3) - angX(useF(:, ar), ar, loc), 3, 'omitnan');
        fprintf('  %-6s %6.2f +- %4.2f (%d sessions)\n', areaLabels{ar}, mean(d), std(d) / sqrt(numel(d)), numel(d))
    end
    fprintf('(both are angles between two n-trial vectors, so the difference should be close to 0)\n')
end

%% ══ FIGURE 4E (J) — Extrapolation of the angle-vs-trials curves to 10000 trials and infinity, model 1 fits to the mean curve ══
figTag('FIGURE 4E');
fprintf('\n##########################################################\n')
fprintf('FIGURE 4E (J): extrapolation of the angle-vs-trials curves, model 1 fits to the mean curve across sessions\n')
fprintf('##########################################################\n')
rng(1)
if ~haveFit
    fprintf('No saccade-reach curve without split: run the prep section (and the computation with runCompute = true).\n')
else
    GJ25 = cell(nAreas, 1);  TJ25 = nan(nAreas, 11);
    fJ25 = zeros(nSess, nAreas);  lJ25 = zeros(nSess, nAreas);
    for s = 1:nSess
        for ar = 1:nAreas
            v = reshape(okAll(s, ar, :), 1, nG3);
            f = find(v, 1);  if isempty(f), continue, end
            j = find(~v(f:end), 1);  if isempty(j), l = nG3; else, l = f + j - 2; end
            fJ25(s, ar) = f;  lJ25(s, ar) = l;
        end
    end
    okJ25 = validArea & inclS(:) & fJ25 > 0 & lJ25 - fJ25 >= 3 & hS >= 2;
    jA = nan(1, nAreas);  jB = nan(1, nAreas);  jH = nan(1, nAreas);
    for ar = 1:nAreas
        c = find(okJ25(:, ar));
        if numel(c) < minSessCurve, continue, end
        a1 = min(fJ25(c, ar));  b1 = min(lJ25(c, ar));
        if b1 - a1 < 3, continue, end
        jA(ar) = a1;  jB(ar) = b1;  jH(ar) = min(hS(c, ar));
    end
    for ar = 1:nAreas
        if isnan(jH(ar)), continue, end
        jr = jA(ar):jB(ar);  nj = numel(jr);  hhM = jH(ar);  cohJ = find(okJ25(:, ar));
        [GJ25{ar}, TJ25(ar, :)] = meanCurveJack(curveGrid(jr), reshape(cS(cohJ, ar, jr, 1:2), numel(cohJ), nj, 2), ...
            srGrid(1:hhM), reshape(cX(cohJ, ar, 1:hhM), numel(cohJ), hhM), nTrU(cohJ, :), cosd(angFull(cohJ, ar)), nPl, nOff);
    end
    printMeanCurveJack(TJ25, areaLabels, '(22) FIGURE 4E (J), 25-trial grid: model 1 fits to the mean curve, jackknife SE over sessions (deg)');
    fprintf('FIGURE 4E (J), 25-trial grid: n of the curves (split halves first-last; saccade-reach up to)')
    for ar = 1:nAreas
        if isnan(jH(ar)), continue, end
        fprintf('\n  %-6s %d-%d; %d', areaLabels{ar}, curveGrid(jA(ar)), curveGrid(jB(ar)), srGrid(jH(ar)));
        s1 = find(okJ25(:, ar) & fJ25(:, ar) > 1)';
        if ~isempty(s1), fprintf('  (joining later: session %s)', ...
                strjoin(arrayfun(@(q) sprintf('%d from n = %d', q, curveGrid(fJ25(q, ar))), s1, 'UniformOutput', false), ', ')); end
    end
    fprintf('\n')
    nTopJ = 5;
    fprintf(['\n=== (22d) FIGURE 4E (J), 25-trial grid: saccade-reach angle at infinity without each session (jackknife ' ...
        'replicates; deg), the %d sessions with the largest share of the jackknife variance per area ===\n'], nTopJ)
    fprintf('%-6s %5s | %-15s | %7s | %-14s %-12s %-9s %-12s\n', 'Area', 'nSess', 'SR inf (all)', 'session', ...
        'SR inf without', 'shift', 'share (%)', 'paper angle')
    infLOO = cell(nAreas, 1);
    for ar = 1:nAreas
        if isnan(jH(ar)), continue, end
        jr = jA(ar):jB(ar);  nj = numel(jr);  hhM = jH(ar);  cohJ = find(okJ25(:, ar));
        if isnan(TJ25(ar, 2)), continue, end
        [vAll, vI] = jackInfluence(curveGrid(jr), reshape(cS(cohJ, ar, jr, 1:2), numel(cohJ), nj, 2), ...
            srGrid(1:hhM), reshape(cX(cohJ, ar, 1:hhM), numel(cohJ), hhM), nTrU(cohJ, :), cosd(angFull(cohJ, ar)), nPl, nOff);
        infLOO{ar} = [cohJ(:), vI];
        ok = isfinite(vI);  n = nnz(ok);
        sh = nan(size(vI));  sh(ok) = (n - 1) / n * (vI(ok) - mean(vI(ok))) .^ 2;  sh = 100 * sh / sum(sh(ok));
        [~, o] = sort(sh, 'descend', 'MissingPlacement', 'last');
        for q = 1:min(nTopJ, numel(o))
            i = o(q);
            if q == 1, a1 = sprintf('%-6s %5d | %5.1f +- %5.1f |', areaLabels{ar}, numel(cohJ), vAll, TJ25(ar, 3));
            else, a1 = sprintf('%-6s %5s | %15s |', '', '', ''); end
            fprintf('%s %7d | %14.1f %+12.1f %9.1f %12.1f\n', a1, cohJ(i), vI(i), vI(i) - vAll, sh(i), angFull(cohJ(i), ar))
        end
    end
    fprintf(['SR inf (all) = FIGURE 4E (J) (estimate +- jackknife SE); SR inf without = the same fit with that session left ' ...
        'out; shift = without - all (a session pulling the estimate up gives a negative shift); share = its part of the ' ...
        'jackknife variance, (n - 1)/n (x_i - mean x)^2, in %% of the total; paper angle = the session''s own angle with all ' ...
        'trials (FIGURE 1); session = row of Sessions.\n'])
    fprintf(['\n=== (22e) FIGURE 4E (J), 25-trial grid: error of the saccade-reach angle at infinity from the t ' ...
        'leave-one-out values (deg) ===\n'])
    fprintf('%-6s %4s | %12s %14s %12s | %16s %8s %6s\n', 'Area', 't', 'jackknife SE', 'SEM pseudo-v.', 'table (22)', ...
        'std(LOO)/sqrt(t)', 'ratio', 't - 1')
    for ar = 1:nAreas
        if isempty(infLOO{ar}), continue, end
        vI = infLOO{ar}(:, 2);  vI = vI(isfinite(vI));  t = numel(vI);
        if t < 3, continue, end
        sJ  = sqrt((t - 1) / t * sum((vI - mean(vI)) .^ 2));
        th  = t * TJ25(ar, 2) - (t - 1) * vI;
        sP  = std(th) / sqrt(t);
        sL  = std(vI) / sqrt(t);
        fprintf('%-6s %4d | %12.2f %14.2f %12.2f | %16.3f %8.1f %6d\n', areaLabels{ar}, t, sJ, sP, TJ25(ar, 3), sL, sJ / sL, t - 1)
    end
    fprintf(['jackknife SE = sqrt((t - 1)/t sum (x_i - mean x)^2) of the leave-one-out values x_i (FIGURE 4E (J)); SEM ' ...
        'pseudo-v. = std / sqrt(t) of the pseudo-values t x_all - (t - 1) x_i (the same number); table (22) = the SE ' ...
        'printed there; std(LOO)/sqrt(t) = std / sqrt(t) of the leave-one-out values themselves; ratio = jackknife SE / ' ...
        'std(LOO)/sqrt(t) = t - 1 (the leave-one-out values share t - 2 sessions, so their spread is ~1/(t - 1) of the ' ...
        'spread across sessions).\n'])
    Res.fig4eH25 = struct('jack', {GJ25}, 'jackTable', TJ25, 'jackSess', okJ25, 'jackN', [curveGrid(max(jA, 1)); curveGrid(max(jB, 1)); srGrid(max(jH, 1))]);
    Res.fig4eJinfluence = struct('infWithout', {infLOO});
    assert(tailStartJ > nPredMax && nPredMaxJ > tailStartJ, 'tailStartJ must be > nPredMax and < nPredMaxJ.')
    nPlJ  = [nPl, tailStartJ:10:nPredMaxJ];  if nPlJ(end) < nPredMaxJ, nPlJ(end + 1) = nPredMaxJ; end
    GJ25x = cell(nAreas, 1);
    for ar = 1:nAreas
        if isnan(jH(ar)), continue, end
        jr = jA(ar):jB(ar);  nj = numel(jr);  hhM = jH(ar);  cohJ = find(okJ25(:, ar));
        GJ25x{ar} = meanCurveJack(curveGrid(jr), reshape(cS(cohJ, ar, jr, 1:2), numel(cohJ), nj, 2), ...
            srGrid(1:hhM), reshape(cX(cohJ, ar, 1:hhM), numel(cohJ), hhM), nTrU(cohJ, :), cosd(angFull(cohJ, ar)), nPlJ, nOff);
    end
    plotModelGray(GJ25x, 1, nPredMax, areaLabels, Colors, sprintf(['FIGURE 4E (J, to %d): model 1, 25-trial grid, fits ' ...
        'to the mean curve (SR with the paper angle), jackknife SE'], nPredMaxJ), figSizeJ, [tailStartJ nPredMaxJ], mkScaleJ, ...
        struct('noFloor', hideNoiseJ, 'ssrrCol', ssrrColJ));
    TJ25D = nan(nAreas, 11);
    for ar = 1:nAreas
        if isnan(jH(ar)), continue, end
        jr = jA(ar):jB(ar);  nj = numel(jr);  hhM = jH(ar);  cohJ = find(okJ25(:, ar));
        [~, TJ25D(ar, :)] = meanCurveJack(curveGrid(jr), reshape(cS(cohJ, ar, jr, 1:2), numel(cohJ), nj, 2), ...
            srGrid(1:hhM), reshape(cX(cohJ, ar, 1:hhM), numel(cohJ), hhM), nTrU(cohJ, :), cosd(angFull(cohJ, ar)), nPl, nOff, ...
            false, 'D');
    end
    Res.fig4eJtail = struct('curves', {GJ25x}, 'nPl', nPlJ);
end

%% ══ SUMMARY — Observed paper angle vs saccade-reach angle with infinitely many trials (FIGURE 4E (J)) ══
if exist('TJ25', 'var') == 1 && exist('TJ25D', 'var') == 1
    fprintf('\n=== (24) SUMMARY: observed paper angle (FIGURE 1) - saccade-reach angle at infinity, FIGURE 4E (J), 25-trial grid (deg) ===\n')
    fprintf('%-6s %4s | %-15s | %-15s %12s | %-15s %12s\n', 'Area', 'n', 'paper (FIG 1)', 'inf model D', 'paper - D', ...
        'inf model 1', 'paper - 1')
    T24 = nan(nAreas, 9);
    for ar = 1:nAreas
        v = angFull(isfinite(angFull(:, ar)), ar);
        if isempty(v), continue, end
        T24(ar, :) = [numel(v), mean(v), std(v) / sqrt(numel(v)), TJ25D(ar, 2), TJ25D(ar, 3), mean(v) - TJ25D(ar, 2), ...
            TJ25(ar, 2), TJ25(ar, 3), mean(v) - TJ25(ar, 2)];
        fprintf('%-6s %4d | %5.1f +- %5.1f | %5.1f +- %5.1f %+12.1f | %5.1f +- %5.1f %+12.1f\n', areaLabels{ar}, T24(ar, :))
    end
    fprintf(['paper = mean +- SEM across sessions of the angle with all trials (FIGURE 1, n sessions); inf model D = FIGURE 4E ' ...
        '(J, model D), SR cos = a/(1 + b/m), b = (bSS + bRR)/2; inf model 1 = FIGURE 4E (J), SR a and b ' ...
        'free (table (22)); both +- jackknife SE; paper - D, paper - 1 = differences of the plotted values.\n'])
    Res.summaryPaperVsInf = T24;
else
    fprintf('\nSUMMARY (24): run FIGURE 4E first.\n')
end

%% ══ SUMMARY (25) — Test: observed angle (FIGURE 1) vs saccade-reach angle at infinity, jackknife pseudo-values ══
if exist('okJ25', 'var') == 1 && exist('jH', 'var') == 1
    mdl = {'1'};  mdlName = {'model 1'};
    T25 = cell(1, 1);  Y25 = cell(1, 1);  A25 = cell(1, 1);
    for q = 1:1
        Y = nan(nSess, nAreas, 2);  R = nan(nAreas, 9);
        for ar = 1:nAreas
            if isnan(jH(ar)), continue, end
            jr = jA(ar):jB(ar);  nj = numel(jr);  hhM = jH(ar);  cohJ = find(okJ25(:, ar));
            [vAll, vI] = jackInfluence(curveGrid(jr), reshape(cS(cohJ, ar, jr, 1:2), numel(cohJ), nj, 2), ...
                srGrid(1:hhM), reshape(cX(cohJ, ar, 1:hhM), numel(cohJ), hhM), nTrU(cohJ, :), cosd(angFull(cohJ, ar)), ...
                nPl, nOff, mdl{q});
            okI = isfinite(vI);  n = nnz(okI);
            if ~isfinite(vAll) || n < 3, continue, end
            th = n * vAll - (n - 1) * vI;
            th = th - mean(th(okI)) + vAll;
            ok = okI & isfinite(angFull(cohJ, ar));
            Y(cohJ(ok), ar, 1) = angFull(cohJ(ok), ar);
            Y(cohJ(ok), ar, 2) = th(ok);
            d = angFull(cohJ(ok), ar) - th(ok);  m = numel(d);  sd = std(d) / sqrt(m);
            R(ar, :) = [m, mean(angFull(cohJ(ok), ar)), vAll, std(th(ok)) / sqrt(m), mean(d), sd, mean(d) / sd, ...
                2 * tcdf(-abs(mean(d) / sd), m - 1), NaN];
        end
        R(:, 9) = adjustP(R(:, 8)', 'bonferroni')';
        fprintf(['\n=== (25%s) TEST: observed angle (FIGURE 1) vs saccade-reach angle at infinity, FIGURE 4E (J, %s), ' ...
            '25-trial grid (deg) ===\n'], char('a' + q - 1), mdlName{q})
        fprintf('%-6s %4s | %8s | %-15s | %-15s | %7s %8s %8s\n', 'Area', 'n', 'observed', 'inf (model)', ...
            'observed - inf', 't', 'p', 'p(Bonf)')
        for ar = 1:nAreas
            v = R(ar, :);
            if isnan(v(1)), continue, end
            fprintf('%-6s %4d | %8.1f | %5.1f +- %5.1f | %+5.1f +- %5.1f | %7.2f %8.4f %8.4f\n', areaLabels{ar}, v(1:8), v(9))
        end
        fprintf(['observed = mean of the sessions'' angles with all trials (FIGURE 1); inf = angle at infinity of the ' ...
            'figure +- jackknife SE; observed - inf +- SE of the paired difference (= its jackknife SE); t, p: paired t ' ...
            'test, n - 1 df; p(Bonf): Bonferroni across areas.\n'])
        A25{q} = condAnovan(Y, {'observed', ['inf ' mdlName{q}]}, monkey, areaLabels, sprintf(['TEST (25%s): observed ' ...
            'angle vs saccade-reach angle at infinity (%s, jackknife pseudo-values)'], char('a' + q - 1), mdlName{q}), false);
        T25{q} = R;  Y25{q} = Y;
    end
    Res.testPaperVsInf = struct('models', {mdlName}, 'table', {T25}, 'values', {Y25}, 'anovan', {A25});
else
    fprintf('\nTEST (25): run FIGURE 4E first.\n')
end

%% ══ SUMMARY (26)-(27) — Tests on the plotted points of FIGURE 4E (J, to nPredMaxJ), model 1, jackknife pseudo-values ══
if exist('okJ25', 'var') == 1 && exist('jH', 'var') == 1
    P26 = nan(nSess, nAreas, 4);  E26 = nan(nAreas, 4);  S26 = nan(nAreas, 4);  nJ26 = zeros(nAreas, 1);  nH26 = nan(nAreas, 1);
    for ar = 1:nAreas
        if isnan(jH(ar)), continue, end
        jr = jA(ar):jB(ar);  nj = numel(jr);  hhM = jH(ar);  cohJ = find(okJ25(:, ar));
        [vAll, vI, nH26(ar)] = jackPoints(curveGrid(jr), reshape(cS(cohJ, ar, jr, 1:2), numel(cohJ), nj, 2), ...
            srGrid(1:hhM), reshape(cX(cohJ, ar, 1:hhM), numel(cohJ), hhM), nTrU(cohJ, :), cosd(angFull(cohJ, ar)), nPl, nOff);
        okI = all(isfinite(vI), 2);  n = nnz(okI);
        if any(~isfinite(vAll)) || n < 3, continue, end
        th = n * vAll - (n - 1) * vI;
        th = th - mean(th(okI, :), 1) + vAll;
        P26(cohJ(okI), ar, :) = reshape(th(okI, :), n, 1, 4);
        E26(ar, :) = vAll;  S26(ar, :) = std(th(okI, :), 0, 1) / sqrt(n);  nJ26(ar) = n;
    end
    seD = @(a, b) reshape(std(P26(:, :, a) - P26(:, :, b), 0, 1, 'omitnan'), [], 1) ./ sqrt(max(nJ26, 1));
    okA26 = nJ26 >= 3;

    d26 = E26(:, 1) - E26(:, 4);  sd26 = seD(1, 4);
    fprintf(['\n=== (26) TEST: observed saccade-reach angle (plotted point, paper''s trials) vs saccade-reach angle at ' ...
        'infinity, FIGURE 4E (J), model 1, 25-trial grid (deg) ===\n'])
    fprintf('%-6s %4s %6s | %-15s | %-15s | %-15s\n', 'Area', 'n', 'trials', 'observed SR', 'SR infinity', 'observed - inf')
    for ar = find(okA26)'
        fprintf('%-6s %4d %6.0f | %5.1f +- %5.1f | %5.1f +- %5.1f | %+5.1f +- %5.1f\n', areaLabels{ar}, nJ26(ar), nH26(ar), ...
            E26(ar, 1), S26(ar, 1), E26(ar, 4), S26(ar, 4), d26(ar), sd26(ar))
    end
    m26 = [mean(d26(okA26)), std(d26(okA26)) / sqrt(nnz(okA26))];
    fprintf('%-6s %4s %6s | %15s | %15s | %+5.1f +- %5.1f  (mean +- SEM across %d areas)\n', 'Mean', '', '', '', '', ...
        m26, nnz(okA26))
    fprintf(['observed = plotted saccade-reach point (angle of the mean cosine of the paper angles) at the paper''s trials ' ...
        '(harmonic mean); values +- jackknife SE; observed - inf +- jackknife SE of the difference.\n'])
    A26 = condAnovan(P26(:, :, [1 4]), {'observed SR', 'SR infinity'}, monkey, areaLabels, ...
        'TEST (26): observed saccade-reach angle vs saccade-reach angle at infinity (model 1, jackknife pseudo-values)', false);
    [t26, p26, run26] = jPostArea(P26, A26, [1 4], areaLabels, 'observed SR vs SR infinity');

    d27 = [E26(:, 1) - E26(:, 2), E26(:, 1) - E26(:, 3)];  sd27 = [seD(1, 2), seD(1, 3)];
    fprintf(['\n=== (27) TEST: matched trials: observed saccade-reach angle vs saccade-saccade and reach-reach angles ' ...
        'predicted at the same n, FIGURE 4E (J), model 1, 25-trial grid (deg) ===\n'])
    fprintf('%-6s %4s %6s | %-15s | %-15s | %-15s | %-15s | %-15s\n', 'Area', 'n', 'trials', 'observed SR', 'SS (fit)', ...
        'RR (fit)', 'SR - SS', 'SR - RR')
    for ar = find(okA26)'
        fprintf('%-6s %4d %6.0f | %5.1f +- %5.1f | %5.1f +- %5.1f | %5.1f +- %5.1f | %+5.1f +- %5.1f | %+5.1f +- %5.1f\n', ...
            areaLabels{ar}, nJ26(ar), nH26(ar), E26(ar, 1), S26(ar, 1), E26(ar, 2), S26(ar, 2), E26(ar, 3), S26(ar, 3), ...
            d27(ar, 1), sd27(ar, 1), d27(ar, 2), sd27(ar, 2))
    end
    m27 = [mean(d27(okA26, :), 1); std(d27(okA26, :), 0, 1) / sqrt(nnz(okA26))];
    fprintf('%-6s %4s %6s | %15s | %15s | %15s | %+5.1f +- %5.1f | %+5.1f +- %5.1f  (mean +- SEM across %d areas)\n', ...
        'Mean', '', '', '', '', '', m27(:, 1), m27(:, 2), nnz(okA26))
    fprintf('SS, RR = model 1 fits at the paper''s trials (the gray points); values +- jackknife SE.\n')
    A27 = condAnovan(P26(:, :, 1:3), {'SR (observed)', 'SS (fit)', 'RR (fit)'}, monkey, areaLabels, ...
        'TEST (27): matched trials, observed saccade-reach vs saccade-saccade and reach-reach (model 1, jackknife pseudo-values)', false);
    [t27a, p27a, run27] = jPostArea(P26, A27, [1 2], areaLabels, 'SR vs SS', 2);
    [t27b, p27b]        = jPostArea(P26, A27, [1 3], areaLabels, 'SR vs RR', 2);

    R26 = struct('E', E26, 'S', S26, 'ok', okA26, 'd', [d26, d27], 'sd', [sd26, sd27], 'm', [m26', m27], ...
        'A', {{A26, A27}}, 't', [t26, t27a, t27b], 'p', [p26, p27a, p27b], 'run', [run26, run27]);
    Res.testJPoints = struct('values', E26, 'se', S26, 'n', nJ26, 'trials', nH26, 'pseudo', P26, ...
        'order', {{'SR observed', 'SS fit', 'RR fit', 'SR infinity'}}, 'anovan26', A26, 'anovan27', A27, 'summary', R26);
else
    fprintf('\nTESTS (26)-(27): run FIGURE 4E first.\n')
end

%% ── Save results ──────────────────────────────────────────────────────
Res.angAll = angAll;
Res.minNeurons = minNeurons;  Res.excludedFewNeurons = ~keepNeu;
save(fullfile(outDir, ['SplitHalfValue_Results_control_' designMode '_' bootUnit outTag '.mat']), 'Res', 'areaLabels', ...
    'partName', 'nSplits', 'nBoot', 'designMode', 'fixedBinSource', 'commonN', 'simSessions', ...
    'angAll', 'restrictToSimilar', 'rawAngles')

function S = loadSession(nSession, Sessions, Folder, Test, Year, needOut, mtField)
    msgs    = {};
    Session = Sessions(nSession);
    subpath = fullfile(Folder);

    if nSession > 32
        namefolder = strcat('0', num2str(Session));
        cd(strcat(subpath, '\', namefolder));
        S.folder = strcat(subpath, '\', namefolder);  S.date = namefolder;  S.monkeyDir = 'Lupe';
        L = load('TrialsMarkers.mat');
        TrialsMarkers = L.TrialsMarkers;
    else
        StrSess = num2str(Session);
        subpath = fullfile(Folder, strcat(Test, StrSess(3:6), Year));
        cd(subpath)
        S.folder = subpath;  S.date = strcat(StrSess(3:6), Year);  S.monkeyDir = '';
        L = load('TrialsMarkers_StimOn_100_50.mat');
        TrialsMarkers = L.TrialsMarkers_StimOn_100_50;
    end

    L = load('SessionData_StimOn_250_50.mat');
    SessionData_Obj = L.SessionData_StimOn_250_50;
    L = load('SessionStimValues.mat');
    Value = L.SessionStimValues;

    Directions  = FindDirection(TrialsMarkers);
    N_Block     = TrialsMarkers.BlockCode;
    Reward      = TrialsMarkers.Reward_Output;
    StimulusRew = TrialsMarkers.HighRewProbStimSelected;
    RTs         = TrialsMarkers.RTs;

    if istable(TrialsMarkers), fn = TrialsMarkers.Properties.VariableNames'; else, fn = fieldnames(TrialsMarkers); end
    info   = {sprintf('TrialsMarkers fields: %s', strjoin(fn', ', '))};
    mtName = mtField;
    if isempty(mtName)
        hit = fn(~cellfun('isempty', regexpi(fn, 'mov|^mt')));
        if numel(hit) == 1
            mtName = hit{1};
            info{end+1} = sprintf('Movement time: using field ''%s'' (detected).', mtName);
        elseif numel(hit) > 1
            info{end+1} = sprintf('Movement time: several candidate fields (%s); set mtField.', strjoin(hit', ', '));
        else
            info{end+1} = 'Movement time: no field found (set mtField); the +MT model of FIGURE 1E will be skipped.';
        end
    elseif ~ismember(mtName, fn)
        info{end+1} = sprintf('Movement time: field ''%s'' does not exist; the +MT model of FIGURE 1E will be skipped.', mtName);
        mtName = '';
    end
    MT = nan(numel(Reward), 1);
    if ~isempty(mtName)
        mt = TrialsMarkers.(mtName);
        if numel(mt) == numel(Reward)
            MT = double(mt(:));
        else
            info{end+1} = sprintf('Movement time: field ''%s'' has %d entries, expected %d; ignored.', mtName, numel(mt), numel(Reward));
        end
    end

    NovelTrialsHand = find(TrialsMarkers.NovelBlocksHand == 1);
    NovelTrialsEye  = find(TrialsMarkers.NovelBlocksEye  == 1);
    Alltrials       = 1:length(Reward);
    ImageIDs        = DefineIDs(N_Block, StimulusRew);

    Directions(Directions == 0) = -1;

    if nSession < 33
        X_Eye = [Directions(NovelTrialsEye)', Value(NovelTrialsEye), ...
                 Reward(NovelTrialsEye)', ImageIDs(NovelTrialsEye)', ...
                 RTs(NovelTrialsEye)'];
        X_Arm = [Directions(NovelTrialsHand)', Value(NovelTrialsHand), ...
                 Reward(NovelTrialsHand)', ImageIDs(NovelTrialsHand)', ...
                 RTs(NovelTrialsHand)'];
    else
        X_Eye = [Directions(NovelTrialsEye)', Value(NovelTrialsEye)', ...
                 Reward(NovelTrialsEye)', ImageIDs(NovelTrialsEye)', ...
                 RTs(NovelTrialsEye)'];
        X_Arm = [Directions(NovelTrialsHand)', Value(NovelTrialsHand)', ...
                 Reward(NovelTrialsHand)', ImageIDs(NovelTrialsHand)', ...
                 RTs(NovelTrialsHand)'];
    end

    if ~all(ismember(unique(X_Eye(~isnan(X_Eye(:,1)), 1)), [-1 1])) || ...
       ~all(ismember(unique(X_Arm(~isnan(X_Arm(:,1)), 1)), [-1 1])) || ...
       ~all(ismember(unique(X_Eye(~isnan(X_Eye(:,3)), 3)), [0 1])) || ...
       ~all(ismember(unique(X_Arm(~isnan(X_Arm(:,3)), 3)), [0 1]))
        msgs{end+1} = 'direction is not +-1 or reward is not 0/1.';
    end

    N_Block = N_Block(:);
    blkEye  = N_Block(NovelTrialsEye);   blkEye = blkEye(:);
    blkArm  = N_Block(NovelTrialsHand);  blkArm = blkArm(:);

    if any(mod(blkEye, 2) ~= 0) || any(mod(blkArm, 2) ~= 1)
        msgs{end+1} = 'saccade trials not all in even blocks / reach trials not all in odd blocks.';
    end
    if hasSplitRuns(blkEye) || hasSplitRuns(blkArm)
        msgs{end+1} = 'a BlockCode appears in more than one contiguous run.';
    end

    S.msgs            = msgs;
    S.info            = info;
    S.times           = double(SessionData_Obj.Times(:))';
    S.MT_Eye          = MT(NovelTrialsEye);
    S.MT_Arm          = MT(NovelTrialsHand);
    S.hasMT           = any(isfinite(S.MT_Eye)) && any(isfinite(S.MT_Arm));
    S.NovelTrialsEye  = NovelTrialsEye;
    S.NovelTrialsHand = NovelTrialsHand;
    S.X_Eye     = X_Eye;
    S.X_Arm     = X_Arm;
    S.blkEye    = blkEye;
    S.blkArm    = blkArm;
    S.strataEye = findgroups(X_Eye(:,1), X_Eye(:,2));
    S.strataArm = findgroups(X_Arm(:,1), X_Arm(:,2));

    Rw = double(Reward(:));
    Rw(~isfinite(Rw)) = 0;
    cumRew   = [0; cumsum(Rw(1:end-1))];
    trialNum = (1:numel(Rw))';
    S.Xf_Eye = [X_Eye, MT(NovelTrialsEye), double(blkEye), cumRew(NovelTrialsEye), trialNum(NovelTrialsEye)];
    S.Xf_Arm = [X_Arm, MT(NovelTrialsHand), double(blkArm), cumRew(NovelTrialsHand), trialNum(NovelTrialsHand)];

    [PMd, PFC, dCd, dPut, VS_Cd, VS_Put, GPi, Amy, ~] = ...
        GetElectrodesLocation_BothMonkeys(nSession);
    elecs = {PMd, PFC, dPut, dCd, VS_Put, VS_Cd, GPi, Amy};

    TimeStamp_Obj = find(ismember(SessionData_Obj.Times, SessionData_Obj.Times));
    S.data_Obj = cell(1, 8);
    S.data_Out = cell(1, 8);
    for ar = 1:8
        S.data_Obj{ar} = CreateDataRegression_2(SessionData_Obj, Alltrials, TimeStamp_Obj, elecs{ar});
    end

    if needOut
        L = load('SessionData_250_50_Reward.mat');
        SessionData_Out = L.SessionData_250_50_Reward;
        TimeStamp_Out = find(ismember(SessionData_Out.Times, SessionData_Out.Times));
        for ar = 1:8
            S.data_Out{ar} = CreateDataRegression_2(SessionData_Out, Alltrials, TimeStamp_Out, elecs{ar});
        end
    end
end

function tf = hasSplitRuns(blk)
    if isempty(blk), tf = false; return, end
    [~, ~, ic] = unique(blk);
    starts = [true; diff(blk) ~= 0];
    runs   = accumarray(ic(starts), 1);
    tf     = any(runs > 1);
end

function [Xd, vc] = buildDesign(X, mode)
    one = ones(size(X, 1), 1);
    switch mode
        case 'full'
            Xd = [one, dummy(X(:, 1)), X(:, 2), dummy(X(:, 3)), X(:, 4), X(:, 5)];
            vc = 3;
        case 'valueDir'
            Xd = [one, dummy(X(:, 1)), X(:, 2)];
            vc = 3;
        case 'value'
            Xd = [one, X(:, 2)];
            vc = 2;
        otherwise
            error('designMode must be ''full'', ''value'' or ''valueDir''.')
    end
end

function d = dummy(x)
    d = double(x > 0);
    d(isnan(x)) = NaN;
end

function [B, dg] = valueBetas(DM, trialIdx, X, mode, col)
    [~, nBins, nNeu] = size(DM);
    nT = numel(trialIdx);
    [Xd, vc] = buildDesign(X, mode);
    if nargin < 5 || isempty(col), col = vc; end
    Y  = reshape(DM(trialIdx, :, :), nT, nBins * nNeu);

    ok = all(isfinite(Xd), 2);
    Xd = Xd(ok, :);
    Y  = Y(ok, :);

    b  = nan(1, nBins * nNeu);
    dg = [NaN NaN];

    if size(Xd, 1) > size(Xd, 2) && rank(Xd) == size(Xd, 2)
        bad = any(isnan(Y), 1);
        P   = pinv(Xd);
        b(~bad) = P(col, :) * Y(:, ~bad);
        for c = find(bad)
            r = ~isnan(Y(:, c));
            if nnz(r) > size(Xd, 2) && rank(Xd(r, :)) == size(Xd, 2)
                Pc = pinv(Xd(r, :));
                b(c) = Pc(col, :) * Y(r, c);
            end
        end
        dg = designDiag(Xd, vc);
    end

    B = reshape(b, nBins, nNeu)';
end

function dg = designDiag(Xd, vc)
    Z  = Xd(:, 2:end);
    sd = std(Z, 0, 1);
    if any(sd == 0)
        dg = [Inf Inf];
        return
    end
    Zs  = (Z - mean(Z, 1)) ./ sd;
    R   = (Zs' * Zs) / (size(Zs, 1) - 1);
    vif = diag(inv(R))';
    dg  = [vif(vc - 1), cond(Zs)];
end

function n = colNorm(B)
    n = sqrt(sum(B.^2, 1, 'omitnan'));
end

function g = gramFinite(V)
    n  = size(V, 2);
    ok = all(isfinite(V), 2);
    if nnz(ok) < 2
        g = nan(1, n * n);
    else
        G = V(ok, :)' * V(ok, :);
        g = G(:)';
    end
end

function sets = drawSets(S, minHalf, nFix)
    sets = [];
    [e1, e2] = splitEffector(S.strataEye);
    [a1, a2] = splitEffector(S.strataArm);
    if isempty(e1) || isempty(e2) || isempty(a1) || isempty(a2), return, end

    nAvail = min([numel(e1) numel(e2) numel(a1) numel(a2)]);
    if isnan(nFix)
        n = nAvail;
    else
        if nAvail < nFix, return, end
        n = nFix;
    end
    if n < minHalf, return, end

    sets.E1 = subsampleStrat(e1, S.strataEye, n);
    sets.E2 = subsampleStrat(e2, S.strataEye, n);
    sets.A1 = subsampleStrat(a1, S.strataArm, n);
    sets.A2 = subsampleStrat(a2, S.strataArm, n);
    sets.n  = n;
end

function out = subsampleStrat(pos, strata, n)
    if numel(pos) == n
        out = pos;
        return
    end
    st = strata(pos);
    st(isnan(st)) = 0;
    [u, ~, ic] = unique(st);
    cnt   = accumarray(ic, 1);
    q     = n * cnt / sum(cnt);
    base  = floor(q);
    nExtra = n - sum(base);
    [~, ord] = sort(q - base, 'descend');
    base(ord(1:nExtra)) = base(ord(1:nExtra)) + 1;

    out = zeros(n, 1);
    pos0 = 0;
    for i = 1:numel(u)
        idx = pos(ic == i);
        idx = idx(randperm(numel(idx), base(i)));
        out(pos0 + 1 : pos0 + base(i)) = idx;
        pos0 = pos0 + base(i);
    end
end

function [h1, h2] = splitEffector(strata)
    h = zeros(numel(strata), 1);
    g = unique(strata(~isnan(strata)));
    for i = 1:numel(g)
        p  = find(strata == g(i));
        p  = p(randperm(numel(p)));
        s0 = randi(2);
        h(p(1:2:end)) = s0;
        h(p(2:2:end)) = 3 - s0;
    end
    left = find(h == 0);
    h(left) = randi(2, numel(left), 1);
    h1 = find(h == 1);
    h2 = find(h == 2);
end

function a = foldAngle(c)
    bad = isnan(c);
    c   = min(max(c, -1), 1);
    t   = acosd(c);
    a   = min(t, 180 - t);
    a(bad) = NaN;
end

function a = vecAngle(c)
    if isRawAngles()
        bad = isnan(c);
        a   = acosd(min(max(c, -1), 1));
        a(bad) = NaN;
    else
        a = foldAngle(c);
    end
end

function r = isRawAngles()
    r = isappdata(0, 'SHVA_rawAngles') && logical(getappdata(0, 'SHVA_rawAngles'));
end

function setAngleY()
    if isRawAngles()
        ylim('auto');  yl = ylim;
        ylim([0 max(100, 10 * ceil(yl(2) / 10))]);  yticks(0:30:180)
    else
        ylim([0 100]);  yticks(0:30:90)
    end
end

function a = fullAngle(w, Gl)
    G = w * Gl;
    a = vecAngle(G(3) / sqrt(G(1) * G(4)));
end

function pa = adjustP(p, method)
    pa = nan(size(p));
    ok = find(~isnan(p));
    m  = numel(ok);
    switch method
        case 'none'
            pa(ok) = p(ok);
        case 'bonferroni'
            pa(ok) = min(1, p(ok) * m);
        case 'holm'
            [ps, ord] = sort(p(ok));
            adj = zeros(1, m);
            run = 0;
            for i = 1:m
                run    = max(run, (m - i + 1) * ps(i));
                adj(i) = min(1, run);
            end
            pa(ok(ord)) = adj;
        otherwise
            error('pAdjust must be ''holm'', ''bonferroni'' or ''none''.')
    end
end

function p = valuePvals(DM, trialIdx, X, mode, bin)
    nNeu = size(DM, 3);
    [Xd, vc] = buildDesign(X, mode);
    Y  = reshape(DM(trialIdx, bin, :), numel(trialIdx), nNeu);
    ok = all(isfinite(Xd), 2);
    Xd = Xd(ok, :);
    Y  = Y(ok, :);

    p   = nan(1, nNeu);
    dfe = size(Xd, 1) - size(Xd, 2);
    if dfe < 1 || rank(Xd) < size(Xd, 2), return, end

    XtXi = inv(Xd' * Xd);
    B    = XtXi * (Xd' * Y);
    Rs   = Y - Xd * B;
    sig2 = sum(Rs.^2, 1) / dfe;
    se   = sqrt(sig2 * XtXi(vc, vc));
    t    = B(vc, :) ./ se;
    p    = 2 * tcdf(-abs(t), dfe);
end

function [mu, lo, hi] = sessionSeries(sessM, idx, minN)
    if nargin < 3, minN = 3; end
    nA = size(sessM, 2);  K = numel(idx);
    mu = nan(nA, K);  lo = nan(nA, K);  hi = nan(nA, K);
    for ar = 1:nA
        for k = 1:K
            v = sessM(:, ar, idx(k));
            v = v(~isnan(v));
            if numel(v) < minN || isempty(v), continue, end
            mu(ar, k) = mean(v);
            if numel(v) > 1
                sem = std(v) / sqrt(numel(v));
                lo(ar, k) = mean(v) - sem;
                hi(ar, k) = mean(v) + sem;
            end
        end
    end
end

function plotPolar(mu, lo, hi, lbl, styles, cols, alphas, ttl, legStr, Colors, nRow)
    nA = size(mu, 1);
    if nargin < 11 || isempty(nRow), nRow = 2; end
    nCol = ceil(nA / nRow);

    if iscell(lbl{1}), pos = [100 100 760 480 + 45 * max(0, numel(lbl{1}) - 2)]; else, pos = [100 100 700 350]; end
    if nRow ~= 2, pos(3:4) = [190 * nCol, (pos(4) - 60) / 2 * nRow + 60]; end
    newFigure('Color', 'w', 'Position', pos);
    sgtitle(ttl, 'FontSize', 11)

    for ar = 1:nA
        subplot(nRow, nCol, ar); hold on
        drawPolar(mu(ar, :), lo(ar, :), hi(ar, :), styles, cols, alphas, Colors(ar, :));
        if iscell(lbl{ar})
            text(0.5, -0.08, lbl{ar}, 'FontSize', 8, 'HorizontalAlignment', 'center', 'VerticalAlignment', 'top')
        else
            text(0.5, -0.15, lbl{ar}, 'FontSize', 9, 'HorizontalAlignment', 'center')
        end
    end

    if ~isempty(legStr)
        annotation('textbox', [0.01 0.01 0.70 0.06], 'String', legStr, ...
            'FontSize', 8, 'EdgeColor', 'none', 'HorizontalAlignment', 'left')
    end
end

function drawPolar(mu, lo, hi, styles, cols, alphas, areaColor)
    lineLen = 0.85;

    theta_arc = linspace(0, pi/2, 100);
    plot(cos(theta_arc), sin(theta_arc), 'k-', 'LineWidth', 0.8)
    plot([0 1], [0 0], 'k-', 'LineWidth', 0.8)
    plot([0 0], [0 1], 'k-', 'LineWidth', 0.8)
    for refAngle = [30 60]
        tr = deg2rad(refAngle);
        plot([0 cos(tr)], [0 sin(tr)], ':', 'Color', [0.8 0.8 0.8], 'LineWidth', 0.5)
    end
    text(1.08, 0.00, '0°',  'FontSize', 7, 'HorizontalAlignment', 'left',   'VerticalAlignment', 'middle')
    text(0.00, 1.10, '90°', 'FontSize', 7, 'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom')

    for k = numel(mu):-1:1
        m = mu(k);
        if isnan(m), continue, end
        if ischar(cols{k}), c = areaColor; else, c = cols{k}; end

        if ~isnan(lo(k)) && ~isnan(hi(k))
            th = linspace(deg2rad(max(lo(k), 0)), deg2rad(min(hi(k), 90)), 50);
            fill([0, lineLen * cos(th), 0], [0, lineLen * sin(th), 0], c, ...
                 'FaceAlpha', alphas(k), 'EdgeColor', 'none')
        end
        lw = 2;
        if strcmp(styles{k}, ':'), lw = 2.5; end
        plot([0 lineLen * cos(deg2rad(m))], [0 lineLen * sin(deg2rad(m))], styles{k}, ...
             'Color', c, 'LineWidth', lw)
    end

    axis equal
    axis off
    xlim([-0.15 1.25])
    ylim([-0.25 1.20])
end

function [sInv, sSpec] = jointClasses(DM, S, alpha, winMs, binMs)
    nBins = size(DM, 2);  nNeu = size(DM, 3);
    sInv  = false(nNeu, 1);  sSpec = false(nNeu, 1);

    tE = S.NovelTrialsEye(:);  tA = S.NovelTrialsHand(:);
    X   = [S.X_Eye; S.X_Arm];
    mot = [-ones(numel(tE), 1); ones(numel(tA), 1)];
    dD  = dummy(X(:, 1));
    rD  = dummy(X(:, 3));
    Xd  = [ones(size(X, 1), 1), mot, dD, X(:, 2), rD, X(:, 4), X(:, 5), mot .* X(:, 2), mot .* dD, mot .* rD];
    cV  = 4;  cI = 8;

    Y = reshape(DM([tE; tA], :, :), size(X, 1), nBins * nNeu);
    P = designPvals(Y, Xd, [cV cI]);
    pV = reshape(P(1, :), nBins, nNeu)';
    pI = reshape(P(2, :), nBins, nNeu)';

    t = S.times(:)';
    if numel(t) == nBins
        if max(abs(t)) < 50, t = t * 1000; end
        idxW = find(t >= winMs(1) & t <= winMs(2));
        dt   = median(diff(t));
        step = max(1, round(binMs / dt));
    else
        idxW = 1:nBins;
        step = 1;
    end

    for o = 0:step - 1
        ii = idxW(1 + o:step:end);
        if numel(ii) < 2, continue, end
        sV = pV(:, ii) < alpha;
        sI = pI(:, ii) < alpha;
        sInv  = sInv  | any(sV(:, 1:end-1) & sV(:, 2:end), 2);
        sSpec = sSpec | any(sI(:, 1:end-1) & sI(:, 2:end), 2);
    end
end

function P = designPvals(Y, Xd, cols)
    P  = nan(numel(cols), size(Y, 2));
    ok = all(isfinite(Xd), 2);
    Xd = Xd(ok, :);
    Y  = Y(ok, :);
    dfe = size(Xd, 1) - size(Xd, 2);
    if dfe < 1 || rank(Xd) < size(Xd, 2), return, end
    XtXi = inv(Xd' * Xd);
    B    = XtXi * (Xd' * Y);
    Rs   = Y - Xd * B;
    sig2 = sum(Rs.^2, 1) / dfe;
    for i = 1:numel(cols)
        se = sqrt(sig2 * XtXi(cols(i), cols(i)));
        P(i, :) = 2 * tcdf(-abs(B(cols(i), :) ./ se), dfe);
    end
end

function R = bootPools(Gl, sess, monkey, nBoot, pairs)
    nQ = numel(Gl);  nS = size(Gl{1}, 1);
    w0 = zeros(1, nS);
    w0(sess) = 1;
    R.point = nan(1, nQ);
    for q = 1:nQ, R.point(q) = fullAngle(w0, Gl{q}); end

    boot = nan(nBoot, nQ);
    mk   = unique(monkey(sess));
    for b = 1:nBoot
        w = zeros(1, nS);
        for m = mk(:)'
            pl   = sess(monkey(sess) == m);
            draw = pl(randi(numel(pl), 1, numel(pl)));
            w = w + accumarray(draw(:), 1, [nS 1])';
        end
        for q = 1:nQ, boot(b, q) = fullAngle(w, Gl{q}); end
    end
    R.boot = boot;
    R.sd   = std(boot, 0, 1, 'omitnan');
    R.lo   = prctile(boot, 2.5, 1);
    R.hi   = prctile(boot, 97.5, 1);

    bd  = boot(:, pairs(:, 2)) - boot(:, pairs(:, 1));
    okb = ~isnan(bd);
    R.dPoint = R.point(pairs(:, 2)) - R.point(pairs(:, 1));
    R.dLo    = prctile(bd, 2.5, 1);
    R.dHi    = prctile(bd, 97.5, 1);
    R.dP     = max(2 * min(sum(bd <= 0 & okb, 1) ./ sum(okb, 1), sum(bd >= 0 & okb, 1) ./ sum(okb, 1)), 1 / nBoot);
end

function T = condAnovan(Y, names, monkey, lbl, ttl, quiet)
    T  = [];
    nC = numel(names);
    y = [];  cond = {};  area = {};  sess = {};
    for ar = 1:size(Y, 2)
        for s = 1:size(Y, 1)
            x = squeeze(Y(s, ar, :));
            if any(isnan(x)), continue, end
            label = sprintf('M%d_S%02d', monkey(s), s);
            for c = 1:nC
                y(end+1) = x(c);  cond{end+1} = names{c};  area{end+1} = lbl{ar};  sess{end+1} = label;
            end
        end
    end

    if ~quiet, fprintf('\n=== Session-level ANOVAN | %s ===\n', ttl), end
    if numel(y) < 20 || numel(unique(sess)) < 3
        if ~quiet, fprintf('too few observations (%d)\n', numel(y)), end
        return
    end

    modelMatrix = [1 0 0; 0 1 0; 0 0 1; 1 1 0];
    [~, tbl, stats] = anovan(y', {cond', area', sess'}, 'model', modelMatrix, ...
        'varnames', {'Condition', 'Area', 'Session'}, 'display', 'off');

    nT = size(tbl, 1) - 3;
    T.terms = cell(1, nT);  T.df = nan(1, nT);  T.F = nan(1, nT);  T.p = nan(1, nT);
    T.dfErr = tbl{end-1, 3};
    for i = 1:nT
        T.terms{i} = strtrim(tbl{i + 1, 1});
        T.df(i)    = tbl{i + 1, 3};
        T.F(i)     = tbl{i + 1, 6};
        T.p(i)     = tbl{i + 1, 7};
    end
    T.post = postCond(stats, nC);
    if quiet, return, end

    for i = 1:nT
        if strcmpi(T.terms{i}, 'Session'), continue, end
        fprintf('%-18s F(%d,%d) = %7.3f, p = %.4g\n', T.terms{i}, T.df(i), T.dfErr, T.F(i), T.p(i))
    end
    for c = 1:nC
        v = y(strcmp(cond, names{c}));
        fprintf('  %-16s mean %5.1f +- %4.1f deg   (n = %d session x area observations)\n', ...
            names{c}, mean(v), std(v) / sqrt(numel(v)), numel(v))
    end
    if nC > 2
        printPost(T.post)
    else
        fprintf('  %s - %s: %.1f deg\n', names{2}, names{1}, mean(y(strcmp(cond, names{2}))) - mean(y(strcmp(cond, names{1}))))
    end
    printAreaPost(stats, T.p(strcmpi(T.terms, 'Area')))
end

function R = bootAreas(angFun, valid, monkey, nBoot, nC, minS)
    R = [];
    [nS, ~] = size(valid);
    useAr = find(sum(valid, 1) >= minS);
    if numel(useAr) < 2, return, end
    pool = find(any(valid(:, useAr), 2));
    mk   = unique(monkey(pool));

    pa = nan(numel(useAr), nC);
    for i = 1:numel(useAr)
        ar = useAr(i);
        pa(i, :) = angFun(double(valid(:, ar))', ar);
    end
    R.pointArea = pa;
    R.point     = mean(pa, 1, 'omitnan');
    R.areas     = useAr;

    boot = nan(nBoot, nC);
    for b = 1:nBoot
        w = zeros(1, nS);
        for m = mk(:)'
            pl   = pool(monkey(pool) == m);
            draw = pl(randi(numel(pl), 1, numel(pl)));
            w = w + accumarray(draw(:), 1, [nS 1])';
        end
        a = nan(numel(useAr), nC);
        for i = 1:numel(useAr)
            ar = useAr(i);
            wa = w .* double(valid(:, ar))';
            if ~any(wa), continue, end
            a(i, :) = angFun(wa, ar);
        end
        boot(b, :) = mean(a, 1, 'omitnan');
    end
    R.boot  = boot;
    R.nBoot = nBoot;
    R.sd    = std(boot, 0, 1, 'omitnan');
    R.lo    = prctile(boot, 2.5, 1);
    R.hi    = prctile(boot, 97.5, 1);
end

function R = jointContrasts(R, CON, pAdj)
    nCon = size(CON, 1);
    R.cEst = (CON * R.point')';
    bc = R.boot * CON';
    R.cLo = nan(1, nCon);  R.cHi = nan(1, nCon);  R.cP = nan(1, nCon);
    for j = 1:nCon
        x  = bc(~isnan(bc(:, j)), j);
        if isempty(x), continue, end
        R.cLo(j) = prctile(x, 2.5);
        R.cHi(j) = prctile(x, 97.5);
        R.cP(j)  = max(2 * min(mean(x <= 0), mean(x >= 0)), 1 / R.nBoot);
    end
    R.cPadj = adjustP(R.cP, pAdj);
end

function printJoint(R, lbl, condNames, CON, conNames, ttl, pAdj)
    fprintf('\n=== Pseudo-population, joint session bootstrap across areas | %s ===\n', ttl)
    if isempty(R)
        fprintf('too few areas\n')
        return
    end
    R = jointContrasts(R, CON, pAdj);
    fprintf('Mean across the %d areas (%s); sessions resampled jointly across areas, within monkey (%d draws)\n', ...
        numel(R.areas), strjoin(lbl(R.areas), ' '), R.nBoot)
    for c = 1:numel(condNames)
        fprintf('  %-18s %5.1f deg   95%% CI [%5.1f %5.1f]   SD %4.1f\n', condNames{c}, R.point(c), R.lo(c), R.hi(c), R.sd(c))
    end
    fprintf('  %-34s %8s   %-16s %8s %8s\n', 'Contrast', 'estimate', '95% CI', 'p', 'p(adj)')
    for j = 1:size(CON, 1)
        fprintf('  %-34s %8.1f   [%5.1f %5.1f]   %8.4f %8.4f\n', conNames{j}, R.cEst(j), R.cLo(j), R.cHi(j), R.cP(j), R.cPadj(j))
    end
    fprintf('p = two-sided bootstrap, smallest raw p = 1/nBoot; p(adj) = %s across the contrasts listed.\n', pAdj)
end

function areaAnovan(Y, monkey, lbl, ttl, doPost)
    y = [];  area = {};  msess = {};
    for ar = 1:size(Y, 2)
        for s = 1:size(Y, 1)
            if isnan(Y(s, ar)), continue, end
            y(end+1)     = Y(s, ar);
            area{end+1}  = lbl{ar};
            msess{end+1} = sprintf('M%d_S%02d', monkey(s), s);
        end
    end
    fprintf('\n=== ANOVAN | %s | Area + MonkeySession (blocking) ===\n', ttl)
    if numel(y) < 10 || numel(unique(area)) < 2
        fprintf('too few observations (%d)\n', numel(y))
        return
    end
    [~, tbl, stats] = anovan(y', {area', msess'}, 'model', 'linear', ...
        'varnames', {'Area', 'MonkeySession'}, 'display', 'off');
    dfErr = tbl{end-1, 3};
    for row = 2:size(tbl, 1) - 2
        if strcmpi(strtrim(tbl{row, 1}), 'Area')
            fprintf('Area: F(%d,%d) = %.3f, p = %.4g   (%d observations)\n', tbl{row, 3}, dfErr, tbl{row, 6}, tbl{row, 7}, numel(y))
        end
    end
    if doPost
        try
            cc = multcompare(stats, 'Dimension', 1, 'CType', 'bonferroni', 'Display', 'off');
            [~, ord] = sort(cc(:, 6));
            cc = cc(ord, :);
            nShow = nnz(cc(:, 6) < 0.10);
            fprintf('Post-hoc between areas (Bonferroni), pairs with p < 0.10: %d of %d\n', nShow, size(cc, 1))
            for i = 1:nShow
                fprintf('  %-6s - %-6s: %6.1f deg, p = %.4f\n', ...
                    stats.grpnames{1}{cc(i, 1)}, stats.grpnames{1}{cc(i, 2)}, cc(i, 4), cc(i, 6))
            end
        catch ME
            fprintf('post-hoc not available (%s)\n', ME.message)
        end
    end
end

function P = postCond(stats, nC)
    P = [];
    if nC < 3, return, end
    try
        cc = multcompare(stats, 'Dimension', 1, 'CType', 'bonferroni', 'Display', 'off');
    catch
        return
    end
    P.names = stats.grpnames{1};
    P.pair  = cc(:, 1:2);
    P.diff  = cc(:, 4);
    P.lo    = cc(:, 3);
    P.hi    = cc(:, 5);
    P.p     = cc(:, 6);
end

function printPost(P)
    if isempty(P), fprintf('post-hoc between conditions not available\n'), return, end
    fprintf('Post-hoc between conditions (Bonferroni):\n')
    for i = 1:numel(P.p)
        fprintf('  %-16s - %-16s: %6.1f deg [%6.1f %6.1f], p = %.4g\n', ...
            P.names{P.pair(i, 1)}, P.names{P.pair(i, 2)}, P.diff(i), P.lo(i), P.hi(i), P.p(i))
    end
end

function printAreaPost(stats, pArea, dim)
    if nargin < 3, dim = 2; end
    if isempty(pArea) || isnan(pArea) || pArea >= 0.05, return, end
    try
        cc = multcompare(stats, 'Dimension', dim, 'CType', 'bonferroni', 'Display', 'off');
    catch ME
        fprintf('Area post-hoc not available (%s)\n', ME.message)
        return
    end
    sig = find(cc(:, 6) < 0.05)';
    fprintf('Post-hoc between areas (Bonferroni), pairs with p < 0.05:\n')
    if isempty(sig), fprintf('  none\n'), end
    for i = sig
        fprintf('  %-6s - %-6s: %6.1f deg [%6.1f %6.1f], p = %.4g\n', ...
            stats.grpnames{dim}{cc(i, 1)}, stats.grpnames{dim}{cc(i, 2)}, cc(i, 4), cc(i, 3), cc(i, 5), cc(i, 6))
    end
end

function a = poolAngles(w, Gl, qsel)
    a = nan(1, numel(qsel));
    for k = 1:numel(qsel), a(k) = fullAngle(w, Gl{qsel(k)}); end
end

function [gf, dgv, Vf] = splitGrams(DM, S, sets, fixBins, mode)
    tr = {S.NovelTrialsEye(sets.E1),  S.NovelTrialsEye(sets.E2), ...
          S.NovelTrialsHand(sets.A1), S.NovelTrialsHand(sets.A2)};
    Xs = {S.X_Eye(sets.E1, :), S.X_Eye(sets.E2, :), ...
          S.X_Arm(sets.A1, :), S.X_Arm(sets.A2, :)};

    nNeu = size(DM, 3);
    Vf = nan(nNeu, 4);
    dgAll = nan(4, 2);
    for j = 1:4
        [B, dgj] = valueBetas(DM, tr{j}, Xs{j}, mode);
        dgAll(j, :) = dgj;
        Vf(:, j) = B(:, fixBins(j));
    end
    gf  = gramFinite(Vf);
    dgv = mean(dgAll, 1, 'omitnan');
end

function R = bootSeries(angFun, sess, monkey, nBoot, nS)
    w0 = zeros(1, nS);
    w0(sess) = 1;
    R.point = angFun(w0);
    nO   = numel(R.point);
    mk   = unique(monkey(sess));
    W    = zeros(nBoot, nS);
    for b = 1:nBoot
        for m = mk(:)'
            pl   = sess(monkey(sess) == m);
            draw = pl(randi(numel(pl), 1, numel(pl)));
            W(b, :) = W(b, :) + accumarray(draw(:), 1, [nS 1])';
        end
    end
    boot = nan(nBoot, nO);
    done = false;
    if isappdata(0, 'SHVA_parBoot') && getappdata(0, 'SHVA_parBoot') && ~isempty(gcp('nocreate'))
        try
            parfor b = 1:nBoot
                boot(b, :) = angFun(W(b, :));
            end
            done = true;
        catch ME
            boot(:) = NaN;
            setappdata(0, 'SHVA_parBoot', false);
            fprintf('Parallel bootstrap failed (%s); bootstraps run serially from now on.\n', ME.message);
        end
    end
    if ~done
        for b = 1:nBoot
            boot(b, :) = angFun(W(b, :));
        end
    end
    R.boot = boot;
    R.sd   = std(boot, 0, 1, 'omitnan');
    R.lo   = prctile(boot, 2.5, 1);
    R.hi   = prctile(boot, 97.5, 1);
end

function MD = modelDesigns(S, modTerms)
    nM  = numel(modTerms);
    eyeT   = {'eyex', 'eyey'};
    MD.eye = cellfun(@(tm) [any(strcmp(tm, 'eyex')), any(strcmp(tm, 'eyey'))], modTerms, 'UniformOutput', false);
    modTerms = cellfun(@(tm) tm(~ismember(tm, eyeT)), modTerms, 'UniformOutput', false);
    Xf  = {S.Xf_Eye, S.Xf_Arm};
    tr  = {S.NovelTrialsEye(:), S.NovelTrialsHand(:)};
    fit = true(nM, 1);
    for m = 1:nM
        c = termCols(modTerms{m});
        for e = 1:2
            fit(m) = fit(m) && all(any(isfinite(Xf{e}(:, c)), 1));
        end
    end
    cU = unique(cell2mat(cellfun(@termCols, modTerms(fit), 'UniformOutput', false)));
    c0 = termCols(modTerms{1});

    MD.Xd  = cell(nM, 2);  MD.tr = cell(1, 2);  MD.vc = nan(nM, 1);  MD.fit = false(nM, 1);
    MD.vif = nan(nM, 2);   MD.nTr = nan(1, 2);  MD.nDrop = nan(1, 2);
    mask = cell(1, 2);
    for e = 1:2
        mask{e}     = all(isfinite(Xf{e}(:, cU)), 2);
        MD.tr{e}    = tr{e}(mask{e});
        MD.nTr(e)   = nnz(mask{e});
        MD.nDrop(e) = nnz(all(isfinite(Xf{e}(:, c0)), 2)) - nnz(mask{e});
    end
    for m = find(fit)'
        ok = true;
        for e = 1:2
            [Xd, vc] = buildModelDesign(Xf{e}(mask{e}, :), modTerms{m});
            if size(Xd, 1) <= size(Xd, 2) || rank(Xd) < size(Xd, 2), ok = false; break, end
            MD.Xd{m, e} = Xd;
            MD.vc(m)    = vc;
            dg = designDiag(Xd, vc);
            MD.vif(m, e) = dg(1);
        end
        if ~ok
            MD.Xd(m, :) = {[]};
            MD.vif(m, :) = NaN;
        end
        MD.fit(m) = ok;
    end
end

function c = termCols(terms)
    map = {'dir', 1; 'value', 2; 'outcome', 3; 'image', 4; 'rt', 5; 'mt', 6; 'block', 7; 'cumrew', 8; 'trial', 9};
    c = zeros(1, numel(terms));
    for i = 1:numel(terms)
        k = find(strcmp(map(:, 1), terms{i}));
        if isempty(k), error('Unknown model term ''%s''.', terms{i}), end
        c(i) = map{k, 2};
    end
end

function [Xd, vc] = buildModelDesign(Xf, terms)
    n  = size(Xf, 1);
    Xd = ones(n, 1);
    vc = NaN;
    for i = 1:numel(terms)
        switch terms{i}
            case 'dir',     Xd = [Xd, dummy(Xf(:, 1))];
            case 'value',   Xd = [Xd, Xf(:, 2)];  vc = size(Xd, 2);
            case 'outcome', Xd = [Xd, dummy(Xf(:, 3))];
            case 'image',   Xd = [Xd, Xf(:, 4)];
            case 'rt',      Xd = [Xd, Xf(:, 5)];
            case 'mt',      Xd = [Xd, Xf(:, 6)];
            case 'block'
                [~, ~, g] = unique(Xf(:, 7));
                D  = full(sparse((1:n)', g, 1, n, max(g)));
                Xd = [Xd, D(:, 2:end)];
            case 'cumrew',  Xd = [Xd, Xf(:, 8)];
            case 'trial',   Xd = [Xd, Xf(:, 9)];
            otherwise, error('Unknown model term ''%s''.', terms{i})
        end
    end
    if isnan(vc), error('Every model must contain ''value''.'), end
end

function B = designBetas(DM, trialIdx, Xd, col)
    [~, nBins, nNeu] = size(DM);
    nT = numel(trialIdx);
    Y  = reshape(DM(trialIdx, :, :), nT, nBins * nNeu);
    b  = nan(1, nBins * nNeu);
    bad = any(isnan(Y), 1);
    P   = pinv(Xd);
    b(~bad) = P(col, :) * Y(:, ~bad);
    for c = find(bad)
        r = ~isnan(Y(:, c));
        if nnz(r) > size(Xd, 2) && rank(Xd(r, :)) == size(Xd, 2)
            Pc = pinv(Xd(r, :));
            b(c) = Pc(col, :) * Y(r, c);
        end
    end
    B = reshape(b, nBins, nNeu)';
end

function [b, nDrop, vif] = eyeModelBetas(DMb, tr, Xd, vc, EY, useXY, bin)
    E  = [EY.X(tr, bin), EY.Y(tr, bin)];
    E  = E(:, useXY);
    ok = all(isfinite(E), 2);
    nDrop = nnz(~ok);
    X  = [Xd(ok, :), E(ok, :)];
    b  = nan(size(DMb, 3), 1);  vif = NaN;
    if size(X, 1) <= size(X, 2) || rank(X) < size(X, 2), return, end
    b   = designBetas(DMb, tr(ok), X, vc);
    dg  = designDiag(X, vc);
    vif = dg(1);
end

function [EY, msg] = loadEyeBins(S, Folder, winMs)
    EY = [];  msg = '';
    fn = [S.date '_stimulus_Eye.mat'];
    cand = {fullfile(S.folder, fn)};
    if ~isempty(S.monkeyDir), cand{end+1} = fullfile(Folder, S.monkeyDir, S.date, fn); end
    k = find(cellfun(@(f) exist(f, 'file') == 2, cand), 1);
    if isempty(k)
        msg = sprintf('eye file not found (%s): eye models of FIGURE 1E skipped.', strjoin(cand, ' ; '));
        return
    end
    L = load(cand{k}, 'A');
    A = L.A;
    te = double(A.time_vector_s(:))' * 1000;
    tb = double(S.times(:))';
    if max(abs(tb)) < 50, tb = tb * 1000; end
    used = unique([S.NovelTrialsEye(:); S.NovelTrialsHand(:)]);
    if size(A.X_raw, 1) < max(used) || size(A.Y_raw, 1) < max(used)
        msg = sprintf('eye file %s has %d trials, fewer than the session (%d): eye models skipped.', cand{k}, ...
            size(A.X_raw, 1), max(used));
        return
    end
    dt = median(diff(te));
    raw = {double(A.X_raw), double(A.Y_raw)};
    out = cell(1, 2);
    for c = 1:2
        B = nan(size(raw{c}, 1), numel(tb));
        for j = 1:numel(tb)
            lo = tb(j) - winMs / 2;  hi = tb(j) + winMs / 2;
            if lo < te(1) - dt / 2 || hi > te(end) + dt / 2, continue, end
            idx = te >= lo & te < hi;
            B(:, j) = mean(raw{c}(:, idx), 2);
        end
        v  = B(used, :);
        v  = v(isfinite(v));
        out{c} = (B - mean(v)) / std(v);
    end
    EY = struct('X', out{1}, 'Y', out{2});
end

function plotModelSessByVar(dS, pT, lbl, cmpNames, Colors, ttl)
    [nA, nC] = size(dS);
    capSz = 7;
    nCol = 4;  nRow = ceil(nC / nCol);
    dx = 9588.94;  xA = dx * (1:nA);
    newFigure('Color', 'w', 'Position', [100 100 2377 300 * nRow]);
    sgtitle(ttl, 'FontSize', 10)
    for j = 1:nC
        subplot(nRow, nCol, j); hold on
        plot([xA(1) - 5396.758, xA(end) + 2167.85], [0 0], 'k:')
        yTop = -Inf;  yBot = Inf;  hM = gobjects(0);  xM = [];
        for ar = 1:nA
            d = dS{ar, j};
            if isempty(d), continue, end
            plot(xA(ar) + 983.0 + 2358.72 * (rand(numel(d), 1) - 0.5), d, '.', 'Color', [0.7 0.7 0.7], 'MarkerSize', 5)
            if numel(d) > 1
                errorbar(xA(ar) - 2930.118, mean(d), std(d) / sqrt(numel(d)), 'Color', Colors(ar, :), 'LineStyle', 'none', ...
                    'Marker', 'none', 'CapSize', capSz, 'LineWidth', 1.2)
                hM(end + 1) = plot(xA(ar) - 2930.118 + [-0.15 0.15], mean(d) * [1 1], '-', 'Color', Colors(ar, :), 'LineWidth', 2);
                xM(end + 1) = xA(ar) - 2930.118;
            end
            yTop = max(yTop, max(d));
            yBot = min(yBot, min(d));
        end
        if isfinite(yTop)
            pad = 0.08 * max(yTop - yBot, 1);
            for ar = 1:nA
                st = pStars(pT(ar, j));
                if isempty(st) || isempty(dS{ar, j}), continue, end
                text(xA(ar), max(dS{ar, j}) + pad, st, 'HorizontalAlignment', 'center', 'FontSize', 8);
            end
            ylim([yBot - pad, yTop + 3 * pad])
        end
        xlim([xA(1) - 5396.758, xA(end) + 2167.85]); xticks([])
        if mod(j - 1, nCol) == 0, ylabel('\Delta angle vs paper model (°)'), end
        set(gca, 'TickDir', 'out', 'FontSize', 7); box off
        title(cmpNames{j}, 'FontSize', 9, 'FontWeight', 'normal')
        drawnow
        ax = gca;  uA = ax.Units;  ax.Units = 'points';  wPt = ax.Position(3);  ax.Units = uA;
        hw = 0.5 * capSz * diff(ax.XLim) / wPt;
        for q = 1:numel(hM), hM(q).XData = xM(q) + [-hw hw]; end
    end
end

function s = pStars(p)
    if ~(p < 0.05), s = '';
    elseif p < 0.001, s = '***';
    elseif p < 0.01, s = '**';
    else, s = '*';
    end
end

function v = signedPool(w, Gl)
    G = w * Gl;
    c = min(max(G(3) / sqrt(G(1) * G(4)), -1), 1);
    v = [c, acosd(c), foldAngle(c)];
end

function idx = bootIdx(blk, nB, unit)
    n   = numel(blk);
    idx = cell(1, nB);
    switch unit
        case 'trial'
            for b = 1:nB, idx{b} = randi(n, n, 1); end
        case 'block'
            [~, ~, ic] = unique(blk(:));
            nb  = max(ic);
            pos = accumarray(ic, (1:n)', [nb 1], @(x) {x});
            for b = 1:nB
                d = randi(nb, nb, 1);
                idx{b} = vertcat(pos{d});
            end
        otherwise
            error('bootUnit must be ''trial'' or ''block''.')
    end
end

function plotNeuSign(neuAr, alpha, lbl, Colors, pClass, pPair, pFlip, pFlipPair, ttl)
    col5 = {[0.80 0.80 0.80], [0.85 0.45 0.10], [0.20 0.45 0.75], [0 0 0], [0.40 0.40 0.40]};
    nA   = numel(neuAr);
    cnt  = zeros(nA, 5);
    newFigure('Color', 'w', 'Position', [50 50 1700 820]);
    sgtitle(ttl, 'FontSize', 10)
    for ar = 1:nA
        rw = ceil(ar / 4);  cl = mod(ar - 1, 4);
        axes('Position', [0.30 + cl * 0.175, 0.53 - (rw - 1) * 0.44, 0.14, 0.34]); hold on
        Mn = neuAr{ar};
        title(lbl{ar}, 'FontSize', 9, 'FontWeight', 'normal')
        if isempty(Mn), continue, end
        sE = Mn(:, 3) < alpha;
        sA = Mn(:, 4) < alpha;
        k  = ones(size(Mn, 1), 1);
        k(sE & ~sA) = 2;
        k(~sE & sA) = 3;
        k(sE & sA & sign(Mn(:, 1)) == sign(Mn(:, 2))) = 4;
        k(sE & sA & sign(Mn(:, 1)) ~= sign(Mn(:, 2))) = 5;
        for c = 1:5, cnt(ar, c) = nnz(k == c); end
        q = prctile(abs([Mn(:, 1); Mn(:, 2)]), 99);
        if ~(q > 0), q = max(abs([Mn(:, 1); Mn(:, 2)])) + eps; end
        plot([-q q], [0 0], 'k:');  plot([0 0], [-q q], 'k:');
        for c = 1:5
            sz = 2;  if c == 1, sz = 1.5; end
            if c == 5, sz = 2.5; end
            xy = Mn(k == c, 1:2);
            if isempty(xy), continue, end
            plot(xy(:, 1), xy(:, 2), 'o', 'Color', col5{c}, 'MarkerFaceColor', col5{c}, 'MarkerSize', sz);
        end
        axis([-q q -q q]); axis square
        xlabel('\beta value, saccade'); ylabel('\beta value, reach')
        set(gca, 'TickDir', 'out', 'FontSize', 7); box off
        title(sprintf('%s (n = %d)', lbl{ar}, size(Mn, 1)), 'FontSize', 9, 'FontWeight', 'normal')
    end

    N      = sum(cnt, 2);
    cls    = [3 2 4 5];
    clsLbl = {'reach only', 'saccade only', 'both, same sign', 'both, opposite signs'};
    for i = 1:5
        axes('Position', [0.06, 0.80 - (i - 1) * 0.17, 0.1275, 0.115]); hold on
        if i <= 4
            v = 100 * cnt(:, cls(i)) ./ max(N, 1);
            v(N == 0) = NaN;
            pC = pClass(i);  pP = pPair(:, :, i);  fcol = col5{cls(i)};  yl = {clsLbl{i}, '% neurons'};
        else
            nb2 = cnt(:, 4) + cnt(:, 5);
            v = 100 * cnt(:, 5) ./ max(nb2, 1);
            v(nb2 == 0) = NaN;
            pC = pFlip;  pP = pFlipPair;  fcol = col5{5};  yl = {'flip rate', '% of both'};
        end
        bar(1:nA, v, 0.8, 'FaceColor', fcol, 'EdgeColor', 'none');
        yTop = max(v, [], 'omitnan');
        if ~(yTop > 0), yTop = 1; end
        st = pStars(pC);
        if ~isempty(st), text(nA + 0.55, yTop, st, 'HorizontalAlignment', 'left', 'VerticalAlignment', 'top', 'FontSize', 10); end
        yLim = yTop * 1.1;
        if pC < 0.05
            yLim = max(yLim, drawBrackets(1:nA, yTop, pP, 0.14 * yTop));
        end
        xlim([0.4 nA + 0.9]); ylim([0 yLim]); xticks(1:nA)
        if i == 5, xticklabels(lbl); xtickangle(45); else, xticklabels({}); end
        ylabel(yl, 'FontSize', 7)
        set(gca, 'TickDir', 'out', 'FontSize', 7); box off
    end
end

function [X2, df, p, minE] = chi2Counts(O)
    O = O(sum(O, 2) > 0, :);
    O = O(:, sum(O, 1) > 0);
    if size(O, 1) < 2 || size(O, 2) < 2, X2 = NaN; df = NaN; p = NaN; minE = NaN; return, end
    E    = sum(O, 2) * sum(O, 1) / sum(O(:));
    X2   = sum((O(:) - E(:)).^2 ./ E(:));
    df   = (size(O, 1) - 1) * (size(O, 2) - 1);
    p    = gammainc(X2 / 2, df / 2, 'upper');
    minE = min(E(:));
end

function yEnd = drawBrackets(x, yBase, pPair, h)
    n  = numel(x);
    Pf = pPair;  Pf(isnan(Pf)) = 1;  Pf = min(Pf, Pf');
    S  = Pf < 0.05;  S(1:n + 1:end) = false;
    yEnd = yBase;
    if ~any(S(:)), return, end
    R = [];  T = {};  pW = [];
    while any(S(:))
        [~, r] = max(sum(S, 2));
        tg = find(S(r, :));
        for sd = [-1 1]
            ts = tg(sign(tg - r) == sd);
            if isempty(ts), continue, end
            R(end + 1) = r;  T{end + 1} = ts;  pW(end + 1) = max(Pf(r, ts));
        end
        S(r, :) = false;  S(:, r) = false;
    end
    lo = cellfun(@(ts, r) min([ts r]), T, num2cell(R));
    hi = cellfun(@(ts, r) max([ts r]), T, num2cell(R));
    [~, o] = sort(hi - lo);
    lev = zeros(1, numel(R));
    for k = 1:numel(o)
        i = o(k);  L = 0;
        prev = o(1:k - 1);
        while any(lev(prev) == L & ~(hi(prev) < lo(i) | lo(prev) > hi(i)))
            L = L + 1;
        end
        lev(i) = L;
    end
    c = [0.3 0.3 0.3];
    for i = 1:numel(R)
        y  = yBase + h * (0.8 + lev(i));
        xr = x(R(i));  xt = x(T{i});
        if numel(xt) == 1
            x1 = min(xr, xt) + 0.05;  x2 = max(xr, xt) - 0.05;
            plot([x1 x1 x2 x2], [y - 0.25 * h, y, y, y - 0.25 * h], '-', 'Color', c, 'LineWidth', 0.5);
            xm = (x1 + x2) / 2;
        else
            xs = (min(xt) + max(xt)) / 2;
            y2 = y - 0.35 * h;
            plot([xr xr xs xs], [y - 0.25 * h, y, y, y2], '-', 'Color', c, 'LineWidth', 0.5);
            plot([min(xt) max(xt)], [y2 y2], '-', 'Color', c, 'LineWidth', 0.5);
            for xx = xt(:)', plot([xx xx], [y2, y2 - 0.2 * h], '-', 'Color', c, 'LineWidth', 0.5); end
            xm = (xr + xs) / 2;
        end
        text(xm, y, pStars(pW(i)), 'HorizontalAlignment', 'center', 'VerticalAlignment', 'baseline', 'FontSize', 7);
    end
    yEnd = yBase + h * (1.6 + max(lev));
end

function k = neuClass(Mn, alpha)
    sE = Mn(:, 3) < alpha;
    sA = Mn(:, 4) < alpha;
    k  = ones(size(Mn, 1), 1);
    k(sE & ~sA) = 2;
    k(~sE & sA) = 3;
    k(sE & sA & sign(Mn(:, 1)) == sign(Mn(:, 2))) = 4;
    k(sE & sA & sign(Mn(:, 1)) ~= sign(Mn(:, 2))) = 5;
end

function R = glmmAreas(y, aV, sV, lbl)
    nA = numel(lbl);
    R  = struct('F', NaN, 'df1', NaN, 'df2', NaN, 'p', NaN, 'pPair', nan(nA), 'msg', '');
    ar = unique(aV(:))';
    try
        T  = table(y(:), categorical(aV(:), ar, lbl(ar)), categorical(sV(:)), 'VariableNames', {'y', 'area', 'session'});
        g  = fitglme(T, 'y ~ area + (1|session)', 'Distribution', 'binomial');
        A  = anova(g);
        r  = strcmp(A.Term, 'area');
        R.F = A.FStat(r);  R.df1 = A.DF1(r);  R.df2 = A.DF2(r);  R.p = A.pValue(r);
        cn = g.CoefficientNames;
        for i = 1:numel(ar)
            for j = i + 1:numel(ar)
                H  = zeros(1, numel(cn));
                ci = strcmp(cn, ['area_' lbl{ar(i)}]);
                cj = strcmp(cn, ['area_' lbl{ar(j)}]);
                H(ci) = 1;  H(cj) = -1;
                R.pPair(ar(i), ar(j)) = coefTest(g, H);
            end
        end
    catch ME
        R.msg = ME.message;
    end
end

function [C, Gm] = splitCurveCos(G)
    [nG, nK, ~] = size(G);
    Gm = nan(nG, 16);
    for g = 1:nG
        f  = reshape(G(g, :, :), nK, 16);
        ok = all(isfinite(f), 2);
        if nnz(ok) >= nK / 2, Gm(g, :) = mean(f(ok, :), 1); end
    end
    C = cosFromSplitGram(Gm);
end

function C = cosFromSplitGram(Gm)
    C = [Gm(:, 5) ./ sqrt(Gm(:, 1) .* Gm(:, 6)), Gm(:, 15) ./ sqrt(Gm(:, 11) .* Gm(:, 16)), ...
         (Gm(:, 9) + Gm(:, 14)) / 2 ./ sqrt((Gm(:, 1) + Gm(:, 6)) / 2 .* (Gm(:, 11) + Gm(:, 16)) / 2)];
end

function [c, Gm] = srCurveCos(G)
    [nH, nK, ~] = size(G);
    Gm = nan(nH, 4);
    for h = 1:nH
        f  = reshape(G(h, :, :), nK, 4);
        ok = all(isfinite(f), 2);
        if nnz(ok) >= nK / 2, Gm(h, :) = mean(f(ok, :), 1); end
    end
    c = cosFromSRGram(Gm);
end

function c = cosFromSRGram(Gm)
    c = Gm(:, 3) ./ sqrt(Gm(:, 1) .* Gm(:, 4));
end

function [lam, r2] = fitNoiseWithin(n, c, k)
    if nargin < 3, k = 0; end
    n = n(:) - k;  c = c(:);
    o = isfinite(c);
    lam = NaN;  r2 = NaN;
    if nnz(o) < 2, return, end
    n = n(o);  c = c(o);
    mdl = nlFit(n, c, @(p, m) 1 ./ (1 + exp(p(1)) ./ m), log(lamStart(n, c)));
    if isempty(mdl), return, end
    lam = exp(mdl.Coefficients.Estimate(1));
    r2  = mdl.Rsquared.Ordinary;
end

function [par, r2] = fitNoiseSR(n, c, k)
    if nargin < 3, k = 0; end
    n = n(:) - k;  c = c(:);
    o = isfinite(c);
    par = nan(1, 2);  r2 = NaN;
    if nnz(o) < 2, return, end
    n = n(o);  c = c(o);
    q = c > 0.02;
    l0 = 100;
    if nnz(q) >= 2
        b = polyfit(1 ./ n(q), 1 ./ c(q), 1);
        if b(2) > 0 && b(1) / b(2) > 0, l0 = b(1) / b(2); end
    end
    [~, i] = max(n);
    lS  = [l0, 1, 10, 100, 1000];
    P0  = [log(lS(:)), atanh(max(min(c(i) * (1 + lS(:) / n(i)), 0.99), -0.99))];
    mdl = [];
    for j = 1:size(P0, 1)
        mj = nlFit(n, c, @(p, m) tanh(p(2)) ./ (1 + exp(p(1)) ./ m), P0(j, :));
        if ~isempty(mj) && (isempty(mdl) || mj.SSE < mdl.SSE), mdl = mj; end
    end
    if isempty(mdl), return, end
    p   = mdl.Coefficients.Estimate;
    par = [exp(p(1)), tanh(p(2))];
    r2  = mdl.Rsquared.Ordinary;
end

function mdl = nlFit(x, y, fun, p0)
    ws = warning('off', 'all');  cln = onCleanup(@() warning(ws));
    try
        mdl = fitnlm(x(:), y(:), fun, p0(:)', 'Options', statset('MaxIter', 5000, 'TolFun', 1e-12, 'TolX', 1e-10));
        if any(~isfinite(mdl.Coefficients.Estimate)), mdl = []; end
    catch
        mdl = [];
    end
end

function l = lamStart(n, c)
    k = c > 0.02;
    l = median(n(k) .* (1 ./ c(k) - 1));
    if ~(l > 0) || ~isfinite(l), l = 100; end
end

function plotModelGray(G, m, nPredMax, lbl, Colors, ttl, figSz, tail, mk, opt)
    if nargin < 7 || isempty(figSz), figSz = [1300 680]; end
    if nargin < 8, tail = []; end
    if nargin < 9 || isempty(mk), mk = 1; end
    if nargin < 10 || isempty(opt), opt = struct(); end
    noFloor = isfield(opt, 'noFloor') && opt.noFloor;
    Gt = cell(size(G));
    dark = [30 30 30] / 255;  gray = [120 120 120] / 255;  band = [0.82 0.82 0.82];
    if isfield(opt, 'ssrrCol') && ~isempty(opt.ssrrCol)
        q = opt.ssrrCol;
        mS = {{'o', 'Color', q(1, :), 'MarkerFaceColor', q(1, :)}, {'o', 'Color', q(2, :), 'MarkerFaceColor', q(2, :)}};
        cS = mS;  iS = mS;
    else
        mS = {{'^', 'Color', dark}, {'s', 'Color', dark}};
        cS = {{'^', 'Color', gray, 'MarkerFaceColor', 'w'}, {'s', 'Color', gray, 'MarkerFaceColor', 'w'}};
        iS = {{'^', 'Color', gray, 'MarkerFaceColor', gray}, {'s', 'Color', gray, 'MarkerFaceColor', gray}};
    end
    newFigure('Color', 'w', 'Position', [100 100 figSz(1) figSz(2)]);
    sgtitle(ttl, 'FontSize', 10)
    axH = gobjects(1, numel(G));
    for ar = 1:numel(G)
        axH(ar) = axes('Position', [0.05 + mod(ar - 1, 4) * 0.24, 0.56 - floor((ar - 1) / 4) * 0.47, 0.19, 0.34]); hold on
        title(lbl{ar}, 'FontSize', 9, 'FontWeight', 'normal')
        g = G{ar};
        if isempty(g), continue, end
        if ~isempty(tail), Gt{ar} = g;  g = truncGray(g, m, nPredMax); end
        c = Colors(ar, :);
        xW = g.xW(:);  xX = g.xX(:);
        for j = 1:2
            lo = g.W{m}(:, j) - g.We{m}(:, j);  hi = g.W{m}(:, j) + g.We{m}(:, j);  ok = isfinite(lo) & isfinite(hi);
            fill([xW(ok); flipud(xW(ok))], [lo(ok); flipud(hi(ok))], band, 'EdgeColor', 'none', 'FaceAlpha', 0.6);
        end
        lo = g.X{m} - g.Xe{m};  hi = g.X{m} + g.Xe{m};  ok = isfinite(lo) & isfinite(hi);
        fill([xX(ok); flipud(xX(ok))], [lo(ok); flipud(hi(ok))], band, 'EdgeColor', 'none', 'FaceAlpha', 0.6);
        plot(xW, g.W{m}(:, 1), '--', 'Color', gray, 'LineWidth', 1);
        plot(xW, g.W{m}(:, 2), ':',  'Color', gray, 'LineWidth', 1.2);
        plot(xX, g.X{m}, '-', 'Color', gray, 'LineWidth', 1);
        errorbar(g.nS, g.mW(:, 1), g.eW(:, 1), mS{1}{:}, 'MarkerSize', 4 * mk, 'CapSize', 2, 'LineStyle', 'none');
        errorbar(g.nS, g.mW(:, 2), g.eW(:, 2), mS{2}{:}, 'MarkerSize', 4 * mk, 'CapSize', 2, 'LineStyle', 'none');
        errorbar(g.nX(:), g.mX(:), g.eX(:), 'o', 'Color', c, 'MarkerFaceColor', c, 'MarkerSize', 4 * mk, 'CapSize', 2, 'LineStyle', 'none');
        errorbar(g.xComp(1), g.comp{m}(1, 1), g.comp{m}(1, 2), cS{1}{:}, 'MarkerSize', 6 * mk, 'CapSize', 3);
        errorbar(g.xComp(2), g.comp{m}(2, 1), g.comp{m}(2, 2), cS{2}{:}, 'MarkerSize', 6 * mk, 'CapSize', 3);
        if ~noFloor
            errorbar(g.xPaper, g.floor{m}(1), g.floor{m}(2), 'd', 'Color', gray, 'MarkerFaceColor', gray, 'MarkerSize', 6 * mk, 'CapSize', 3);
        end
        errorbar(g.xPaper, g.model{m}(1), g.model{m}(2), 'o', 'Color', gray, 'MarkerFaceColor', 'w', 'MarkerSize', 6 * mk, 'CapSize', 3);
        errorbar(g.xPaper, g.paper(1), g.paper(2), 'o', 'Color', c, 'MarkerFaceColor', c, 'MarkerSize', 6 * mk, 'CapSize', 3);
        xMax = max([nPredMax; xW; xX; g.xPaper]);
        xticks(unique([g.nS(1), 250:250:xMax]))
        xlim([0 xMax + 25]);  setAngleY()
        xlabel('Trials per vector');  ylabel('Angle (°)')
        set(gca, 'TickDir', 'out', 'FontSize', 7); box off
    end
    pos = cell(1, numel(G));
    for ar = 1:numel(G)
        p = get(axH(ar), 'Position');
        pos{ar} = [p(1), 0.1 + 0.9 * p(2), p(3), 0.9 * p(4)];
        set(axH(ar), 'Position', pos{ar})
    end
    c = Colors(1, :);
    sty = {[mS{1}, {'MarkerSize', 6 * mk, 'LineStyle', 'none'}], [mS{2}, {'MarkerSize', 6 * mk, 'LineStyle', 'none'}], ...
        {'o', 'Color', c, 'MarkerFaceColor', c, 'MarkerSize', 6 * mk, 'LineStyle', 'none'}, ...
        {'o', 'Color', c, 'MarkerFaceColor', c, 'MarkerSize', 6 * mk, 'LineStyle', 'none'}, ...
        {'--', 'Color', gray}, {':', 'Color', gray, 'LineWidth', 1.2}, {'-', 'Color', gray}, ...
        {'s', 'Color', band, 'MarkerFaceColor', band, 'MarkerSize', 8 * mk, 'LineStyle', 'none'}, ...
        [cS{1}, {'MarkerSize', 6 * mk, 'LineStyle', 'none'}], ...
        [cS{2}, {'MarkerSize', 6 * mk, 'LineStyle', 'none'}], ...
        {'d', 'Color', gray, 'MarkerFaceColor', gray, 'MarkerSize', 6 * mk, 'LineStyle', 'none'}, ...
        {'o', 'Color', gray, 'MarkerFaceColor', 'w', 'MarkerSize', 6 * mk, 'LineStyle', 'none'}};
    names = {'Sacc-Sacc', 'Reach-Reach', 'Sacc-Reach', 'paper angle (FIGURE 1)', ...
        'model: Sacc-Sacc', 'model: Reach-Reach', 'model: Sacc-Reach', 'model \pm SEM across sessions', ...
        'model: Sacc-Sacc at the paper''s trials', 'model: Reach-Reach at the paper''s trials', 'noise-only angle', ...
        'model-predicted paper angle'};
    if noFloor, sty(11) = [];  names(11) = []; end
    hp = gobjects(1, numel(sty));
    for i = 1:numel(sty), hp(i) = plot(axH(1), NaN, NaN, sty{i}{:}); end
    lg = legend(axH(1), hp, names, 'Orientation', 'horizontal', 'NumColumns', 6, 'Box', 'off', 'FontSize', 7);
    set(lg, 'Units', 'normalized', 'Position', [0.08 0.005 0.84 0.07])
    for ar = 1:numel(G), set(axH(ar), 'Position', pos{ar}), end
    wMain = 0.82;  if ~isempty(tail), wMain = 0.60; end
    for ar = 1:numel(G)
        g = G{ar};
        if isempty(g) || ~isfield(g, 'inf'), continue, end
        p = pos{ar};
        set(axH(ar), 'Position', [p(1), p(2), wMain * p(3), p(4)])
        ax = axes('Position', [p(1) + 0.86 * p(3), p(2), 0.14 * p(3), p(4)]);  hold(ax, 'on')
        v = g.inf{m};  c = Colors(ar, :);
        errorbar(ax, 0.35, v(1, 1), v(1, 2), iS{1}{:}, 'MarkerSize', 6 * mk, 'CapSize', 3);
        errorbar(ax, 0.65, v(2, 1), v(2, 2), iS{2}{:}, 'MarkerSize', 6 * mk, 'CapSize', 3);
        errorbar(ax, 0.5,  v(3, 1), v(3, 2), 'o', 'Color', c, 'MarkerFaceColor', c, 'MarkerSize', 6 * mk, 'CapSize', 3);
        xlim(ax, [0 1]);  ylim(ax, ylim(axH(ar)))
        set(ax, 'XTick', 0.5, 'XTickLabel', {'\infty'}, 'YColor', 'none', 'TickDir', 'out', 'FontSize', 7);  box(ax, 'off')
        xlabel(ax, 'Trials')
    end
    if isempty(tail), return, end
    for ar = 1:numel(G)
        g = Gt{ar};
        if isempty(g), continue, end
        p = pos{ar};
        wT = wMain * p(3) * diff(tail) / diff(xlim(axH(ar)));
        if wT > 0.17 * p(3)
            warning('plotModelGray: tail panel %g-%g too long for the same x scale; drawn narrower.', tail(1), tail(2))
            wT = 0.17 * p(3);
        end
        ax = axes('Position', [p(1) + 0.68 * p(3), p(2), wT, p(4)]);  hold(ax, 'on')
        xW = g.xW(:);  xX = g.xX(:);  iW = xW >= tail(1) & xW <= tail(2);  iX = xX >= tail(1) & xX <= tail(2);
        for j = 1:2
            lo = g.W{m}(iW, j) - g.We{m}(iW, j);  hi = g.W{m}(iW, j) + g.We{m}(iW, j);  x = xW(iW);  ok = isfinite(lo) & isfinite(hi);
            fill(ax, [x(ok); flipud(x(ok))], [lo(ok); flipud(hi(ok))], band, 'EdgeColor', 'none', 'FaceAlpha', 0.6);
        end
        lo = g.X{m}(iX) - g.Xe{m}(iX);  hi = g.X{m}(iX) + g.Xe{m}(iX);  x = xX(iX);  ok = isfinite(lo) & isfinite(hi);
        fill(ax, [x(ok); flipud(x(ok))], [lo(ok); flipud(hi(ok))], band, 'EdgeColor', 'none', 'FaceAlpha', 0.6);
        plot(ax, xW(iW), g.W{m}(iW, 1), '--', 'Color', gray, 'LineWidth', 1);
        plot(ax, xW(iW), g.W{m}(iW, 2), ':',  'Color', gray, 'LineWidth', 1.2);
        plot(ax, xX(iX), g.X{m}(iX), '-', 'Color', gray, 'LineWidth', 1);
        xlim(ax, tail);  ylim(ax, ylim(axH(ar)))
        set(ax, 'XTick', tail, 'YColor', 'none', 'TickDir', 'out', 'FontSize', 7);  box(ax, 'off')
        text(ax, 0, 0, '//', 'Units', 'normalized', 'HorizontalAlignment', 'center', 'VerticalAlignment', 'middle', 'FontSize', 8)
    end
end
function g = truncGray(g, m, xMax)
    iW = g.xW <= xMax;  iX = g.xX <= xMax;
    g.xW = g.xW(iW);  g.W{m} = g.W{m}(iW, :);  g.We{m} = g.We{m}(iW, :);
    g.xX = g.xX(iX);  g.X{m} = g.X{m}(iX);  g.Xe{m} = g.Xe{m}(iX);
end

function figTag(tag)
    setappdata(0, 'SHVA_figTag', tag);
    setappdata(0, 'SHVA_figCount', 0);
end

function h = newFigure(varargin)
    h = figure(varargin{:});
    tag = 'figure';  k = 1;
    if isappdata(0, 'SHVA_figTag'), tag = getappdata(0, 'SHVA_figTag'); end
    if isappdata(0, 'SHVA_figCount'), k = getappdata(0, 'SHVA_figCount') + 1; end
    setappdata(0, 'SHVA_figCount', k);
    set(h, 'Name', sprintf('%s (%d)', tag, k), 'NumberTitle', 'off');
end

function [G, n] = earlyLateGrams(s, Sessions, Folder, Test, Year, mtField, va, bf, mode, nD, minT, minB)
    nA = numel(va);
    G  = nan(nA, nD, 2, 4);  n = NaN;
    if ~any(va), return, end
    rng(30000 + s)
    S  = loadSession(s, Sessions, Folder, Test, Year, false, mtField);
    hE = halvesByTime(S.blkEye, minB);
    hA = halvesByTime(S.blkArm, minB);
    if isempty(hE) || isempty(hA), return, end
    n = min(cellfun(@numel, [hE, hA]));
    if n < minT, n = NaN; return, end
    for d = 1:nD
        tE = cellfun(@(h) subsampleStrat(h, S.strataEye, n), hE, 'UniformOutput', false);
        tA = cellfun(@(h) subsampleStrat(h, S.strataArm, n), hA, 'UniformOutput', false);
        for ar = find(va(:)')
            if any(isnan(bf(ar, :))), continue, end
            DM = S.data_Obj{ar};
            for h = 1:2
                BE = valueBetas(DM(:, bf(ar, 1), :), S.NovelTrialsEye(tE{h}), S.X_Eye(tE{h}, :), mode);
                BA = valueBetas(DM(:, bf(ar, 2), :), S.NovelTrialsHand(tA{h}), S.X_Arm(tA{h}, :), mode);
                G(ar, d, h, :) = reshape(gramFinite([BE(:, 1), BA(:, 1)]), 1, 1, 1, 4);
            end
        end
    end
end

function h = halvesByTime(blk, minB)
    h = {};
    [u, ~, ic] = unique(blk);
    nb = numel(u);
    if nb < minB, return, end
    firstPos = accumarray(ic, (1:numel(blk))', [nb 1], @min);
    [~, order] = sort(firstPos);
    early = order(1:floor(nb / 2));
    h = {find(ismember(ic, early)), find(~ismember(ic, early))};
end

function lam = fitNoiseWithinAng(n, ang, k, l0)
    n = n(:) - k;  ang = ang(:);  o = isfinite(ang);
    lam = NaN;
    if nnz(o) < 2 || ~(l0 > 0), return, end
    mdl = nlFit(n(o), ang(o), @(p, m) acosd(1 ./ (1 + exp(p(1)) ./ m)), log(l0));
    if ~isempty(mdl), lam = exp(mdl.Coefficients.Estimate(1)); end
end

function par = fitNoiseSRPaper(n, c, k, NE, NA, cP)
    par = nan(1, 2);
    n = n(:);  c = c(:);  o = isfinite(c);
    if nnz(o) < 2 || ~isfinite(cP), return, end
    x = [n(o) - k; -1];  y = [c(o); cP];
    mE = @(x) x .* (x > 0) + (NE - k) .* (x < 0);
    mA = @(x) x .* (x > 0) + (NA - k) .* (x < 0);
    fun = @(p, x) tanh(p(2)) ./ sqrt((1 + exp(p(1)) ./ mE(x)) .* (1 + exp(p(1)) ./ mA(x)));
    p0 = fitNoiseSR(n(o), c(o), k);
    c0 = 0.5;  if all(isfinite(p0)), c0 = max(min(p0(2), 0.99), -0.99); end
    l0 = 100;  if all(isfinite(p0)), l0 = max(p0(1), 1e-3); end
    P0 = [log([l0; 10; 100; 1000]), atanh(c0) * ones(4, 1)];
    mdl = [];
    for j = 1:size(P0, 1)
        mj = nlFit(x, y, fun, P0(j, :));
        if ~isempty(mj) && (isempty(mdl) || mj.SSE < mdl.SSE), mdl = mj; end
    end
    if isempty(mdl), return, end
    p = mdl.Coefficients.Estimate;
    par = [exp(p(1)), tanh(p(2))];
end

function par = fitNoiseSRPaperAng(n, ang, k, NE, NA, aP)
    par = nan(1, 2);
    n = n(:);  ang = ang(:);  o = isfinite(ang);
    if nnz(o) < 2 || ~isfinite(aP), return, end
    x = [n(o) - k; -1];  y = [ang(o); aP];
    mE = @(x) x .* (x > 0) + (NE - k) .* (x < 0);
    mA = @(x) x .* (x > 0) + (NA - k) .* (x < 0);
    fun = @(p, x) vecAngle(tanh(p(2)) ./ sqrt((1 + exp(p(1)) ./ mE(x)) .* (1 + exp(p(1)) ./ mA(x))));
    p0 = fitNoiseSRPaper(n(o), cosd(ang(o)), k, NE, NA, cosd(aP));
    c0 = 0.5;  if all(isfinite(p0)), c0 = max(min(p0(2), 0.99), -0.99); end
    l0 = 100;  if all(isfinite(p0)), l0 = max(p0(1), 1e-3); end
    P0 = [log([l0; 10; 100; 1000]), atanh(c0) * ones(4, 1)];
    mdl = [];
    for j = 1:size(P0, 1)
        mj = nlFit(x, y, fun, P0(j, :));
        if ~isempty(mj) && (isempty(mdl) || mj.SSE < mdl.SSE), mdl = mj; end
    end
    if isempty(mdl), return, end
    p = mdl.Coefficients.Estimate;
    par = [exp(p(1)), tanh(p(2))];
end

function [gm, T] = meanCurveJack(nS, cSS, nX, cSR, nTr, cP, nPl, k, useAng, srMode)
    if nargin < 9 || isempty(useAng), useAng = false; end
    if nargin < 10 || isempty(srMode), srMode = '1'; end
    gm = [];  T = nan(1, 11);
    nSess = size(cSS, 1);
    if nSess < 3, return, end
    est = meanCurveJackFit(1:nSess, nS, cSS, nX, cSR, nTr, cP, nPl, k, useAng, srMode);
    if isempty(est), return, end
    J = cell(nSess, 1);
    for i = 1:nSess, J{i} = meanCurveJackFit(setdiff(1:nSess, i), nS, cSS, nX, cSR, nTr, cP, nPl, k, useAng, srMode); end
    ok = ~cellfun(@isempty, J);  J = J(ok);  nJ = numel(J);
    if nJ < 3, return, end
    jse = @(f) jackSE(cell2mat(cellfun(f, J, 'UniformOutput', false)));
    flat = @(v) v(:)';
    eW  = reshape(jse(@(e) flat(e.mW)), size(est.mW));   eX  = reshape(jse(@(e) flat(e.mX)), size(est.mX));
    eWl = reshape(jse(@(e) flat(e.W)), size(est.W));     eXl = reshape(jse(@(e) flat(e.X)), size(est.X));
    eS  = jse(@(e) [e.paper, e.model, e.floor, e.comp(:)', e.inf, e.paper - e.floor]);
    nH  = est.nH;
    gm = struct('nS', nS, 'mW', est.mW, 'eW', eW, 'nX', nX, 'mX', est.mX, 'eX', eX, 'paper', [est.paper, eS(1)], ...
        'xPaper', nH, 'xW', nPl, 'xX', nPl, 'W', {{est.W}}, 'We', {{eWl}}, 'X', {{est.X}}, 'Xe', {{eXl}}, ...
        'floor', {{[est.floor, eS(3)]}}, 'model', {{[est.model, eS(2)]}}, 'comp', {{[est.comp(:), eS(4:5)']}}, ...
        'xComp', [nH, nH], 'inf', {{[0 0; 0 0; est.inf, eS(6)]}});
    T = [nSess, est.inf, eS(6), est.model, eS(2), est.floor, eS(3), est.paper, eS(1), est.paper - est.floor, eS(7)];
end

function se = jackSE(M)
    n  = sum(isfinite(M), 1);
    Dv = M - mean(M, 1, 'omitnan');  Dv(~isfinite(Dv)) = 0;
    se = sqrt((n - 1) ./ n .* sum(Dv .^ 2, 1));
end

function e = meanCurveJackFit(idx, nS, cSS, nX, cSR, nTr, cP, nPl, k, useAng, srMode)
    if nargin < 11 || isempty(srMode), srMode = '1'; end
    e = [];
    NE = 1 / mean(1 ./ nTr(idx, 1));  NA = 1 / mean(1 ./ nTr(idx, 2));  nH = 2 / (1 / NE + 1 / NA);
    if useAng
        aW = reshape(mean(vecAngle(cSS(idx, :, :)), 1, 'omitnan'), [], 2);  aR = mean(vecAngle(cSR(idx, :)), 1, 'omitnan')';
        ap = mean(vecAngle(cP(idx)), 'omitnan');
        l0 = [fitNoiseWithin(nS, cosd(aW(:, 1)), k), fitNoiseWithin(nS, cosd(aW(:, 2)), k)];
        l0(~(l0 > 0)) = 100;
        lE = fitNoiseWithinAng(nS, aW(:, 1), k, l0(1));  lA = fitNoiseWithinAng(nS, aW(:, 2), k, l0(2));
        pX = fitNoiseSRPaperAng(nX, aR, k, NE, NA, ap);
        e.mW = aW;  e.mX = aR;  e.paper = ap;
    else
        cW = reshape(mean(cSS(idx, :, :), 1, 'omitnan'), [], 2);  cR = mean(cSR(idx, :), 1, 'omitnan')';
        pc = mean(cP(idx), 'omitnan');
        lE = fitNoiseWithin(nS, cW(:, 1), k);  lA = fitNoiseWithin(nS, cW(:, 2), k);
        if strcmp(srMode, 'D')
            pX = fitSRPaperFixedB(nX, cR, k, NE, NA, pc, (lE + lA) / 2);
        elseif strcmp(srMode, 'C')
            pX = [NaN, fitSRPaperFixedBC(nX, cR, k, NE, NA, pc, lE, lA)];
            if isfinite(pX(2)), pX(1) = 0; end
        else
            pX = fitNoiseSRPaper(nX, cR, k, NE, NA, pc);
        end
        e.mW = vecAngle(cW);  e.mX = vecAngle(cR);  e.paper = vecAngle(pc);
    end
    if ~isfinite(lE) || ~isfinite(lA) || any(~isfinite(pX)), e = []; return, end
    m = nPl(:) - k;
    e.nH = nH;
    e.W  = acosd([1 ./ (1 + lE ./ m), 1 ./ (1 + lA ./ m)]);
    if strcmp(srMode, 'C')
        e.X  = vecAngle(pX(2) ./ sqrt((1 + lE ./ m) .* (1 + lA ./ m)));
        e.model = vecAngle(pX(2) / sqrt((1 + lE / (NE - k)) * (1 + lA / (NA - k))));
    else
        e.X  = vecAngle(pX(2) ./ (1 + pX(1) ./ m));
        e.model = vecAngle(pX(2) / sqrt((1 + pX(1) / (NE - k)) * (1 + pX(1) / (NA - k))));
    end
    e.floor = acosd(1 / sqrt((1 + lE / (NE - k)) * (1 + lA / (NA - k))));
    e.comp  = acosd([1 / (1 + lE / (nH - k)); 1 / (1 + lA / (nH - k))]);
    e.inf   = vecAngle(pX(2));
end
function a = fitSRPaperFixedBC(n, c, k, NE, NA, cP, bS, bR)
    a = NaN;
    n = n(:);  c = c(:);  o = isfinite(c);
    if nnz(o) < 1 || ~isfinite(cP) || ~isfinite(bS) || ~isfinite(bR) || bS <= 0 || bR <= 0, return, end
    g = [1 ./ sqrt((1 + bS ./ (n(o) - k)) .* (1 + bR ./ (n(o) - k))); 1 / sqrt((1 + bS / (NE - k)) * (1 + bR / (NA - k)))];
    y = [c(o); cP];
    a = min(max(sum(g .* y) / sum(g .^ 2), -1), 1);
end
function par = fitSRPaperFixedB(n, c, k, NE, NA, cP, b)
    par = nan(1, 2);
    n = n(:);  c = c(:);  o = isfinite(c);
    if nnz(o) < 1 || ~isfinite(cP) || ~isfinite(b) || b <= 0, return, end
    g = [1 ./ (1 + b ./ (n(o) - k)); 1 / sqrt((1 + b / (NE - k)) * (1 + b / (NA - k)))];
    y = [c(o); cP];
    par = [b, min(max(sum(g .* y) / sum(g .^ 2), -1), 1)];
end

function printMeanCurveJack(T, lbl, ttl, useAng)
    if nargin < 4, useAng = false; end
    fprintf('\n=== %s ===\n', ttl)
    fprintf('%-6s %5s | %-15s | %-15s | %-15s | %-15s | %-15s\n', 'Area', 'nSess', 'SR at inf', 'model paper', ...
        'noise-only', 'paper', 'paper - noise')
    for ar = 1:numel(lbl)
        v = T(ar, :);
        if isnan(v(1)), continue, end
        fprintf('%-6s %5d | %5.1f +- %5.1f | %5.1f +- %5.1f | %5.1f +- %5.1f | %5.1f +- %5.1f | %5.1f +- %5.1f\n', lbl{ar}, v)
    end
    if useAng
        fprintf(['estimate +- jackknife SE over sessions (leave one session out); every value from model 1 fitted in degrees ' ...
            'to the mean curve of the ANGLES (angles averaged across the sessions; SR fitted with the mean paper angle); ' ...
            'paper = mean of the paper angles (as FIGURE 1, these sessions); noise-only = SS at N_E with RR at N_A ' ...
            '(harmonic means); 95%% CI ~ +- 2 SE.\n'])
        return
    end
    fprintf(['estimate +- jackknife SE over sessions (leave one session out); every value from model 1 fits to the mean ' ...
        'curve (cosines averaged across the sessions; SR fitted with the mean paper point); paper = angle of the mean ' ...
        'cosine of the paper angles; noise-only = SS at N_E with RR at N_A (harmonic means); 95%% CI ~ +- 2 SE.\n'])
end
function [vAll, vI] = jackInfluence(nS, cSS, nX, cSR, nTr, cP, nPl, k, srMode)
    if nargin < 9 || isempty(srMode), srMode = '1'; end
    nSess = size(cSS, 1);  vAll = NaN;  vI = nan(nSess, 1);
    e = meanCurveJackFit(1:nSess, nS, cSS, nX, cSR, nTr, cP, nPl, k, false, srMode);
    if ~isempty(e), vAll = e.inf; end
    for i = 1:nSess
        e = meanCurveJackFit(setdiff(1:nSess, i), nS, cSS, nX, cSR, nTr, cP, nPl, k, false, srMode);
        if ~isempty(e), vI(i) = e.inf; end
    end
end
function [vAll, vI, nH] = jackPoints(nS, cSS, nX, cSR, nTr, cP, nPl, k)
    nSess = size(cSS, 1);  vAll = nan(1, 4);  vI = nan(nSess, 4);  nH = NaN;
    pts = @(e) [e.paper, e.comp(1), e.comp(2), e.inf];
    e = meanCurveJackFit(1:nSess, nS, cSS, nX, cSR, nTr, cP, nPl, k, false);
    if ~isempty(e), vAll = pts(e);  nH = e.nH; end
    for i = 1:nSess
        e = meanCurveJackFit(setdiff(1:nSess, i), nS, cSS, nX, cSR, nTr, cP, nPl, k, false);
        if ~isempty(e), vI(i, :) = pts(e); end
    end
end

function [t, p, run] = jPostArea(P, A, c, lbl, ttl, nCmp)
    if nargin < 6 || isempty(nCmp), nCmp = 1; end
    nA = size(P, 2);  t = nan(nA, 1);  p = nan(nA, 1);  run = false;
    pI = NaN;
    if ~isempty(A)
        q = A.p(contains(A.terms, 'Condition') & contains(A.terms, 'Area'));
        if ~isempty(q), pI = q; end
    end
    if ~(pI < 0.05)
        fprintf('%s: Condition x Area interaction n.s. (p = %.4g): per-area post-hoc not run.\n', ttl, pI)
        return
    end
    run = true;
    fprintf('\nPost-hoc per area, %s (Condition x Area p = %.4g): paired t test, Bonferroni x %d\n', ttl, pI, nA * nCmp)
    fprintf('%-6s %4s | %8s %5s | %10s\n', 'Area', 'n', 't', 'df', 'p(Bonf)')
    for ar = 1:nA
        x = P(:, ar, c(1));  y = P(:, ar, c(2));  ok = isfinite(x) & isfinite(y);
        if nnz(ok) < 3, continue, end
        [~, pp, ~, st] = ttest(x(ok), y(ok));
        t(ar) = st.tstat;  p(ar) = min(1, pp * nA * nCmp);
        fprintf('%-6s %4d | %8.3f %5d | %10.4g %s\n', lbl{ar}, nnz(ok), t(ar), st.df, p(ar), pStars(p(ar)))
    end
end

function behavAnovan(Y, simSess, monkey, lbl, ttl)
    y = [];  area = {};  behav = {};  monk = {};
    for ar = 1:size(Y, 2)
        for s = 1:size(Y, 1)
            if isnan(Y(s, ar)), continue, end
            y(end+1)    = Y(s, ar);
            area{end+1} = lbl{ar};
            if monkey(s) == 1, monk{end+1} = 'M1'; else, monk{end+1} = 'M2'; end
            if ismember(s, simSess), behav{end+1} = 'Similar'; else, behav{end+1} = 'Different'; end
        end
    end
    isS = strcmp(behav, 'Similar');

    fprintf('\n=== ANOVAN with behavioral similarity | %s ===\n', ttl)
    fprintf('observations: %d (Similar %d, Different %d; M1 %d, M2 %d)\n', numel(y), nnz(isS), nnz(~isS), ...
        nnz(strcmp(monk, 'M1')), nnz(strcmp(monk, 'M2')))
    if numel(y) < 20 || ~any(isS) || all(isS)
        fprintf('too few observations\n')
        return
    end

    modelMatrix = [1 0 0; 0 1 0; 0 0 1; 1 1 0];
    [~, tbl, stats] = anovan(y', {behav', area', monk'}, 'model', modelMatrix, ...
        'varnames', {'BehavSimilarity', 'Area', 'Monkey'}, 'display', 'off');
    dfErr = tbl{end-1, 3};
    pArea = NaN;
    for row = 2:size(tbl, 1) - 2
        fprintf('%-26s F(%d,%d) = %7.3f, p = %.4g\n', strtrim(tbl{row, 1}), tbl{row, 3}, dfErr, tbl{row, 6}, tbl{row, 7})
        if strcmpi(strtrim(tbl{row, 1}), 'Area'), pArea = tbl{row, 7}; end
    end

    ms = @(v) sprintf('%.2f +- %.2f (n=%d)', mean(v), std(v) / sqrt(numel(v)), numel(v));
    fprintf('Mean: Similar %s | Different %s\n', ms(y(isS)), ms(y(~isS)))
    fprintf('%-8s %26s %26s\n', 'Area', 'Similar', 'Different')
    for ar = 1:numel(lbl)
        a  = strcmp(area, lbl{ar});
        yS = y(a & isS);
        yD = y(a & ~isS);
        if isempty(yS), sS = 'N/A'; else, sS = ms(yS); end
        if isempty(yD), sD = 'N/A'; else, sD = ms(yD); end
        fprintf('%-8s %26s %26s\n', lbl{ar}, sS, sD)
    end
    printAreaPost(stats, pArea, 2)
end

function plotPolar180(mu, lo, hi, lbl, ttl, Colors)
    nA = size(mu, 1);
    nRow = 2;  nCol = ceil(nA / nRow);
    newFigure('Color', 'w', 'Position', [100 100 1100 520]);
    sgtitle(ttl, 'FontSize', 11)
    for ar = 1:nA
        subplot(nRow, nCol, ar); hold on
        drawPolar180(mu(ar), lo(ar), hi(ar), Colors(ar, :));
        text(0, -0.08, lbl{ar}, 'FontSize', 8, 'HorizontalAlignment', 'center', 'VerticalAlignment', 'top')
    end
end

function drawPolar180(m, lo, hi, c)
    lineLen = 0.85;
    th = linspace(0, pi, 200);
    plot(cos(th), sin(th), 'k-', 'LineWidth', 0.8)
    plot([-1 1], [0 0], 'k-', 'LineWidth', 0.8)
    for refAngle = [30 60 90 120 150]
        tr = deg2rad(refAngle);
        plot([0 cos(tr)], [0 sin(tr)], ':', 'Color', [0.8 0.8 0.8], 'LineWidth', 0.5)
    end
    text(1.06, 0, '0°', 'FontSize', 7, 'HorizontalAlignment', 'left', 'VerticalAlignment', 'middle')
    text(0, 1.06, '90°', 'FontSize', 7, 'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom')
    text(-1.06, 0, '180°', 'FontSize', 7, 'HorizontalAlignment', 'right', 'VerticalAlignment', 'middle')
    if ~isnan(m)
        if ~isnan(lo) && ~isnan(hi)
            tw = linspace(deg2rad(max(lo, 0)), deg2rad(min(hi, 180)), 100);
            fill([0, lineLen * cos(tw), 0], [0, lineLen * sin(tw), 0], c, 'FaceAlpha', 0.25, 'EdgeColor', 'none')
        end
        plot([0 lineLen * cos(deg2rad(m))], [0 lineLen * sin(deg2rad(m))], '-', 'Color', c, 'LineWidth', 2)
    end
    axis equal
    axis off
    xlim([-1.35 1.35])
    ylim([-0.30 1.20])
end