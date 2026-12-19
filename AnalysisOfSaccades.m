clearvars; clc; close all;

NeuralRoot = 'C:\Users\giarroccof2\OneDrive - National Institutes of Health\Franco\NeuralData';
PumpyBhvDir = 'C:\Users\giarroccof2\OneDrive - National Institutes of Health\Franco\Behavioral sessions and Codes\Pumpy\StocasticTaskSessions';
LupeDataDir = fullfile(NeuralRoot,'Lupe');
Test = 'TestPumpy2_';
LupeYear = '2025';

sessionIndices = [1:50];

useParallel = false;
requestedWorkers = 3;
applyBaselineCorrection = true;
baselineWindow_s = [-0.8 -0.6];
fixationWindow_s = [-.9 -.55];
choicePostWindow_s = [0.02 0.12];
minBaselineValidFraction = 0.80;
minFixationValidFraction = 0.80;
minEndpointValidFraction = 0.90;
smoothLupeFixation = false;
lupeFixationSmooth_ms = 20;

endpointMethod = 'offset';
smoothWindow_ms = 10;
velocityThreshold_degps = 30;
minPeakVelocity_degps = 50;
minSaccadeDuration_ms = 8;
maxSaccadeDuration_ms = 150;
maxPlausibleVelocity_degps = 1500;
minPrimaryAmplitude_deg = 2;
minCorrectiveAmplitude_deg = 0.5;
minSaccadeLatency_ms = 70;
searchAfterChoice_ms = 100;
preOnsetWindow_ms = [-20 0];
postOffsetWindow_ms = [20 50];
lupeFlipDirectionCheck = true;
controlForStartPosition = true;

makeQCFigure = true;
qcSessionIndex = [];
nQCTrials = 16;
qcSpeedSmoothBins = 3;

minTrialsPerDirection = 10;
minTrialsPerPhaseDirection = 5;
minTrialsForFixation = 10;

lupeBlockPositionMode = 'completed';

makeFigures = true;
makeCombinedSummaryFigure = true;
saveResults = true;
outputFolder = fullfile(NeuralRoot,'EyeVariabilityLearning_CombinedDirections');
showGrid = false;
endpointYLimits_deg = [];
amplitudeCVYLimits = [];
fixationYLimits_deg = [];
yAxisFromZero = false;
summaryStyle = 'meanSEM';

combinedPanels = ["EarlyLateEndpoint","EarlyLateAmplitudeMean","EarlyLateAmplitudeCV", ...
    "EarlyLatePeakVelCV","EarlyLatePeakVelResidualSD","EarlyLateLatencyCV", ...
    "SaccadeReachFixationVariability"];
combinedFontSize = 6;
combinedDotDiameter_mm = 0.7;
combinedShowPairLines = false;
combinedJitter = 0.18;
combinedSummarySide = 'left';
combinedSummaryOffset = 0.32;
combinedMeanWidthEqualsCap = true;
combinedSummaryWidthScale = 2.1;
combinedAxisAspect = 0.55;
combinedXPad = [0.5 0.2];
combinedDotColor = [0.6 0.6 0.6];
combinedColorSummary = true;
combinedFigureSize_cm = [18 9];
verbose = true;

assert(all(all(diff([baselineWindow_s(:),fixationWindow_s(:),choicePostWindow_s(:)],1,1)>0)), ...
    'Every window must be [start end], with end > start.');
assert(ismember(lower(lupeBlockPositionMode),{'completed','attempted'}), ...
    'lupeBlockPositionMode must be completed or attempted.');
assert(all([minBaselineValidFraction,minFixationValidFraction,minEndpointValidFraction]>0) && ...
       all([minBaselineValidFraction,minFixationValidFraction,minEndpointValidFraction]<=1), ...
    'All valid-sample fractions must be in (0,1].');
assert(minTrialsPerDirection>=2 && minTrialsPerPhaseDirection>=2 && minTrialsForFixation>=2, ...
    'Minimum trials for variance/CV must be at least two.');
assert(ismember(lower(endpointMethod),{'offset','window'}), ...
    'endpointMethod must be offset or window.');
assert(postOffsetWindow_ms(2)>postOffsetWindow_ms(1) && postOffsetWindow_ms(1)>=0, ...
    'postOffsetWindow_ms must be [start end] with 0 <= start < end.');
assert(preOnsetWindow_ms(2)>preOnsetWindow_ms(1) && preOnsetWindow_ms(2)<=0, ...
    'preOnsetWindow_ms must be [start end] with start < end <= 0.');
assert(minPeakVelocity_degps>=velocityThreshold_degps, ...
    'minPeakVelocity_degps must be >= velocityThreshold_degps.');
assert(maxSaccadeDuration_ms>minSaccadeDuration_ms && smoothWindow_ms>0, ...
    'Invalid saccade duration limits or smoothing window.');

if max(baselineWindow_s(1),fixationWindow_s(1)) < ...
        min(baselineWindow_s(2),fixationWindow_s(2))
    warning(['Baseline and fixation windows overlap. The baseline-corrected ' ...
        'across-trial fixation dispersion can be artificially reduced; ' ...
        'within-trial fixation RMS jitter is baseline-invariant.']);
end

baseGrid_s = makeGrid(baselineWindow_s);
fixGrid_s  = makeGrid(fixationWindow_s);
postGrid_s = makeGrid(choicePostWindow_s);

P = struct('smoothWindow_ms',smoothWindow_ms, ...
    'velocityThreshold_degps',velocityThreshold_degps, ...
    'minPeakVelocity_degps',minPeakVelocity_degps, ...
    'minSaccadeDuration_ms',minSaccadeDuration_ms, ...
    'maxSaccadeDuration_ms',maxSaccadeDuration_ms, ...
    'maxPlausibleVelocity_degps',maxPlausibleVelocity_degps, ...
    'minPrimaryAmplitude_deg',minPrimaryAmplitude_deg, ...
    'minCorrectiveAmplitude_deg',minCorrectiveAmplitude_deg, ...
    'minSaccadeLatency_ms',minSaccadeLatency_ms, ...
    'searchAfterChoice_ms',searchAfterChoice_ms, ...
    'preOnsetWindow_ms',preOnsetWindow_ms, ...
    'postOffsetWindow_ms',postOffsetWindow_ms, ...
    'minWindowValidFraction',minEndpointValidFraction);
useOffset = strcmpi(endpointMethod,'offset');

sessionListFile = fullfile(NeuralRoot,'RecordingSessionsM1M2_Final.txt');
Sessions = importdata(sessionListFile);
if isstruct(Sessions) && isfield(Sessions,'data'), Sessions = Sessions.data; end
if isnumeric(Sessions) || iscell(Sessions) || isstring(Sessions)
    nTotal = numel(Sessions);
elseif ischar(Sessions)
    nTotal = size(Sessions,1);
else
    error('Unexpected session list format.');
end
if isempty(sessionIndices), sessionIndices = 1:nTotal; end
assert(all(sessionIndices>=1 & sessionIndices<=nTotal & sessionIndices==fix(sessionIndices)), ...
    'Invalid sessionIndices.');
if isempty(qcSessionIndex), qcSessionIndex = sessionIndices(1); end

if showGrid, gridMode='on'; else, gridMode='off'; end
if applyBaselineCorrection
    modeName='Baseline-corrected'; modeSuffix='Corrected';
else
    modeName='Uncorrected'; modeSuffix='Raw';
end

nJobs = numel(sessionIndices);
trialParts    = cell(nJobs,1);
sessionParts  = cell(nJobs,1);
phaseParts    = cell(nJobs,1);
fixationParts = cell(nJobs,1);
blockParts    = cell(nJobs,1);
failureParts  = cell(nJobs,1);
statusParts   = cell(nJobs,1);
qcTraces      = struct([]);

fprintf('Using serial session processing.\n');

fprintf(['Analyzing %d sessions. Dispersion mode: %s. Lupe phase definition: %s. ' ...
    'Endpoint method: %s.\n'], nJobs, modeName, lupeBlockPositionMode, endpointMethod);

for js=1:nJobs
    iSession=sessionIndices(js)
    trialOut=struct([]);
    sessionOut=struct([]);
    phaseOut=struct([]);
    fixationOut=struct([]);
    blockOut=struct([]);
    failureOut=struct([]);
    statusOut='';
    sessionTimer=tic;
    mlreadSeconds=NaN;
    try
        token=getSessionToken(Sessions,iSession);
        [monkey,sessionDate,sessionFolder,alignedFile,mlFile,lupeCodeFile,lupeCodeVar] = ...
            findSessionFiles(iSession,token,NeuralRoot,PumpyBhvDir,LupeDataDir,Test,LupeYear);
        SS=load(alignedFile,'A'); A=SS.A; clear SS
        if isfield(A,'TrialsMarkers')
            TM=A.TrialsMarkers;
        elseif isfield(A,'criteria')
            TM=A.criteria;
        else
            error('Missing A.TrialsMarkers / A.criteria.');
        end
        assert(isfield(A,'X_raw'),'A.X_raw missing.');
        nExpected=size(A.X_raw,1);
        assert(nExpected>0,'Empty retained trial file.');

        mlTimer=tic;
        [data,MLConfig,TrialRecord,filename]=mlread(mlFile);
        mlreadSeconds=toc(mlTimer);
        if iSession<33
            if isfield(A,'original_ML_trial_numbers')
                mlIdx=double(A.original_ML_trial_numbers(:));
            elseif isfield(TM,'CompletedTrials')
                mlIdx=double(TM.CompletedTrials(:));
            else
                error('Pumpy has no ML trial index mapping.');
            end
        else
            assert(isfield(TM,'BlockCode') && isfield(TM,'TrialWithinBlock'), ...
                'Lupe missing BlockCode / TrialWithinBlock for mapping verification.');
            mlIdx=reconstructLupeMLIndices(data,lupeCodeFile,lupeCodeVar,TM,nExpected);
        end
        assert(numel(mlIdx)==nExpected && ...
            all(isfinite(mlIdx) & mlIdx>=1 & mlIdx<=numel(data) & mlIdx==fix(mlIdx)) && ...
            numel(unique(mlIdx))==nExpected, 'Invalid ML trial mapping.');
        if isfield(TM,'BlockCode') && isfield(TM,'TrialWithinBlock')
            actBlock=double([data(mlIdx).Block])';
            actWithin=double([data(mlIdx).TrialWithinBlock])';
            assert(isequal(actBlock,double(TM.BlockCode(:))) && ...
                   isequal(actWithin,double(TM.TrialWithinBlock(:))), ...
                   'ML Block/TrialWithinBlock does not match saved markers.');
        end

        needed={'NovelBlocksEye','NovelBlocksHand','HighRewProbStim_Left', ...
            'HighRewProbStim_Right','HighRewProbStimSelected','LowRewProbStimSelected'};
        for k=1:numel(needed)
            assert(isfield(TM,needed{k}) && numel(TM.(needed{k}))==nExpected, ...
                'Missing/mismatched TM.%s',needed{k});
        end
        highLeft=TM.HighRewProbStim_Left(:)==1;
        highRight=TM.HighRewProbStim_Right(:)==1;
        choseHigh=TM.HighRewProbStimSelected(:)==1;
        choseLow=TM.LowRewProbStimSelected(:)==1;
        validChoice=xor(highLeft,highRight) & xor(choseHigh,choseLow);
        chooseLeft=(highLeft & choseHigh) | (highRight & choseLow);
        chooseRight=(highRight & choseHigh) | (highLeft & choseLow);
        isSacc=TM.NovelBlocksEye(:)==1;
        isReach=TM.NovelBlocksHand(:)==1;
        assert(~any(isSacc & isReach),'Overlapping novel reach and saccade markers.');
        selected=(isSacc | isReach) & validChoice;
        nSelected=nnz(selected);

        mlBlockCount=double([data.BlockCount])';
        mlTrialError=double([data.TrialError])';
        mlTrialWithin=double([data.TrialWithinBlock])';
        completedRank=completedTrialsByBlock(mlBlockCount,mlTrialError);

        trialBase=struct('SessionIndex',iSession,'Monkey',string(monkey), ...
            'SessionDate',string(sessionDate), 'RetainedRow',NaN, ...
            'MLTrialNumber',NaN, 'BlockCount',NaN,'BlockType',NaN, ...
            'TrialWithinBlockAttempt',NaN,'CompletedRankWithinBlock',NaN, ...
            'LearningPosition',NaN,'LearningPhase',"Outside1to30", ...
            'MotorSystem',"",'Direction',"",'ChoiceCode',NaN, ...
            'ValidBaseline',false,'ValidFixation',false,'ValidEndpoint',false, ...
            'FixRawX_deg',NaN,'FixRawY_deg',NaN, ...
            'FixCorrectedX_deg',NaN,'FixCorrectedY_deg',NaN, ...
            'FixJitterRMS_deg',NaN, ...
            'FixRawNoSmoothX_deg',NaN,'FixRawNoSmoothY_deg',NaN, ...
            'FixCorrectedNoSmoothX_deg',NaN,'FixCorrectedNoSmoothY_deg',NaN, ...
            'EndpointRawX_deg',NaN,'EndpointRawY_deg',NaN, ...
            'EndpointCorrectedX_deg',NaN,'EndpointCorrectedY_deg',NaN, ...
            'Amplitude_deg',NaN,'ChoiceLatency_ms',NaN, ...
            'SaccadeStatus',"",'NSaccStimToChoice',NaN,'PrimaryIsAcquisition',false, ...
            'SaccStartX_deg',NaN,'SaccStartY_deg',NaN, ...
            'SaccLatency_ms',NaN,'SaccDuration_ms',NaN,'SaccPeakVel_degps',NaN, ...
            'PeakVelResidual_degps',NaN,'DurationResidual_ms',NaN, ...
            'SaccStartCorrectedX_deg',NaN,'SaccStartCorrectedY_deg',NaN, ...
            'AmplitudeStartAdj_deg',NaN, ...
            'EndResidX_deg',NaN,'EndResidY_deg',NaN);
        trialLocal=repmat(trialBase,nSelected,1);
        iRetained=find(selected);
        for kk=1:nSelected
            i=iRetained(kk);
            tr=mlIdx(i);
            rr=trialBase;
            rr.RetainedRow=i;
            rr.MLTrialNumber=tr;
            rr.BlockCount=mlBlockCount(tr);
            rr.BlockType=double(data(tr).Block);
            rr.TrialWithinBlockAttempt=mlTrialWithin(tr);
            rr.CompletedRankWithinBlock=completedRank(tr);
            if iSession<33
                pos=mlTrialWithin(tr);
            elseif strcmpi(lupeBlockPositionMode,'attempted')
                pos=mlTrialWithin(tr);
            else
                pos=completedRank(tr);
            end
            rr.LearningPosition=pos;
            if pos>=1 && pos<=15
                rr.LearningPhase="Early";
            elseif pos>=16 && pos<=30
                rr.LearningPhase="Late";
            end
            if isSacc(i)
                rr.MotorSystem="Saccade";
                if chooseLeft(i), rr.Direction="Left"; else, rr.Direction="Right"; end
                stimCode=35; choiceCodes=[100 200];
            else
                rr.MotorSystem="Reach";
                if chooseLeft(i), rr.Direction="Left"; else, rr.Direction="Right"; end
                stimCode=85; choiceCodes=[300 400];
            end

            eye=double(data(tr).AnalogData.Eye);
            if isempty(eye) || size(eye,2)<2, trialLocal(kk)=rr; continue; end
            dt_ms=double(data(tr).AnalogData.SampleInterval);
            if ~isscalar(dt_ms) || ~isfinite(dt_ms) || dt_ms<=0
                trialLocal(kk)=rr; continue
            end
            t_ms=(0:size(eye,1)-1)' * dt_ms;
            codes=double(data(tr).BehavioralCodes.CodeNumbers(:));
            times=double(data(tr).BehavioralCodes.CodeTimes(:));
            if numel(codes)~=numel(times)
                trialLocal(kk)=rr; continue
            end
            stimIdx=find(codes==stimCode,1,'first');
            choiceIdx=find(ismember(codes,choiceCodes),1,'first');
            if isempty(stimIdx)
                trialLocal(kk)=rr; continue
            end
            stim_ms=times(stimIdx);
            if isempty(choiceIdx), choice_ms=NaN;
            else
                choice_ms=times(choiceIdx);
                rr.ChoiceCode=codes(choiceIdx);
                rr.ChoiceLatency_ms=choice_ms-stim_ms;
            end
            if ~isfinite(stim_ms)
                trialLocal(kk)=rr; continue
            end

            qBase=stim_ms+1000*baseGrid_s(:);
            xyBase=interp1(t_ms,eye(:,1:2),qBase,'linear',NaN);
            validB=isfinite(xyBase(:,1)) & isfinite(xyBase(:,2));
            baseXY=[NaN NaN];
            if nnz(validB)>=ceil(minBaselineValidFraction*numel(baseGrid_s))
                baseXY=mean(xyBase(validB,:),1);
                rr.ValidBaseline=all(isfinite(baseXY));
            end

            eyeFixSig=eye(:,1:2);
            baseFixXY=baseXY;
            doFixSmooth=smoothLupeFixation && iSession>=33;
            if doFixSmooth
                nWin=max(1,round(lupeFixationSmooth_ms/dt_ms));
                eyeFixSig=smoothdata(eye(:,1:2),1,'gaussian',nWin);
                eyeFixSig(~isfinite(eye(:,1:2)))=NaN;
                xyBaseS=interp1(t_ms,eyeFixSig,qBase,'linear',NaN);
                vBS=isfinite(xyBaseS(:,1)) & isfinite(xyBaseS(:,2));
                baseFixXY=[NaN NaN];
                if rr.ValidBaseline && nnz(vBS)>=ceil(minBaselineValidFraction*numel(baseGrid_s))
                    baseFixXY=mean(xyBaseS(vBS,:),1);
                end
            end
            qFix=stim_ms+1000*fixGrid_s(:);
            xyFix=interp1(t_ms,eyeFixSig,qFix,'linear',NaN);
            validF=isfinite(xyFix(:,1)) & isfinite(xyFix(:,2));
            if nnz(validF)>=ceil(minFixationValidFraction*numel(fixGrid_s))
                xyF=xyFix(validF,:);
                fixXY=mean(xyF,1);
                rr.ValidFixation=true;
                rr.FixRawX_deg=fixXY(1); rr.FixRawY_deg=fixXY(2);
                if rr.ValidBaseline && all(isfinite(baseFixXY))
                    fixCorr=fixXY-baseFixXY;
                    rr.FixCorrectedX_deg=fixCorr(1);
                    rr.FixCorrectedY_deg=fixCorr(2);
                end
                if doFixSmooth
                    xyF0=interp1(t_ms,eye(:,1:2),qFix,'linear',NaN);
                    v0=isfinite(xyF0(:,1)) & isfinite(xyF0(:,2));
                    fix0=mean(xyF0(v0,:),1);
                else
                    fix0=fixXY;
                end
                rr.FixRawNoSmoothX_deg=fix0(1); rr.FixRawNoSmoothY_deg=fix0(2);
                if rr.ValidBaseline
                    rr.FixCorrectedNoSmoothX_deg=fix0(1)-baseXY(1);
                    rr.FixCorrectedNoSmoothY_deg=fix0(2)-baseXY(2);
                end
                rr.FixJitterRMS_deg=sqrt(mean(sum((xyF-fixXY).^2,2)));
            end

            if isSacc(i) && isfinite(choice_ms) && ~useOffset
                qPost=choice_ms+1000*postGrid_s(:);
                xyPost=interp1(t_ms,eye(:,1:2),qPost,'linear',NaN);
                validP=isfinite(xyPost(:,1)) & isfinite(xyPost(:,2));
                if nnz(validP)>=ceil(minEndpointValidFraction*numel(postGrid_s))
                    postXY=mean(xyPost(validP,:),1);
                    rr.ValidEndpoint=true;
                    rr.EndpointRawX_deg=postXY(1);
                    rr.EndpointRawY_deg=postXY(2);
                    if rr.ValidBaseline
                        postCorr=postXY-baseXY;
                        rr.EndpointCorrectedX_deg=postCorr(1);
                        rr.EndpointCorrectedY_deg=postCorr(2);
                    end
                    if rr.ValidFixation
                        rr.Amplitude_deg=hypot(postXY(1)-rr.FixRawX_deg, ...
                                              postXY(2)-rr.FixRawY_deg);
                    end
                end
            elseif isSacc(i) && useOffset
                if ~isfinite(choice_ms)
                    rr.SaccadeStatus="NoChoiceCode";
                else
                    checkDirection=rr.Direction;
                    if iSession>=33 && lupeFlipDirectionCheck
                        if checkDirection=="Left"
                            checkDirection="Right";
                        else
                            checkDirection="Left";
                        end
                    end
                    [SD,speedTrace]=detectChoiceSaccade(eye(:,1:2),t_ms,dt_ms, ...
                        stim_ms,choice_ms,checkDirection,P);
                    rr.SaccadeStatus=SD.Status;
                    rr.NSaccStimToChoice=SD.NSaccades;
                    rr.PrimaryIsAcquisition=SD.PrimaryIsAcquisition;
                    if SD.Status=="OK"
                        rr.ValidEndpoint=true;
                        rr.EndpointRawX_deg=SD.EndX_deg;
                        rr.EndpointRawY_deg=SD.EndY_deg;
                        if rr.ValidBaseline
                            rr.EndpointCorrectedX_deg=SD.EndX_deg-baseXY(1);
                            rr.EndpointCorrectedY_deg=SD.EndY_deg-baseXY(2);
                        end
                        rr.SaccStartX_deg=SD.StartX_deg;
                        rr.SaccStartY_deg=SD.StartY_deg;
                        if rr.ValidBaseline
                            rr.SaccStartCorrectedX_deg=SD.StartX_deg-baseXY(1);
                            rr.SaccStartCorrectedY_deg=SD.StartY_deg-baseXY(2);
                        end
                        rr.Amplitude_deg=hypot(SD.EndX_deg-SD.StartX_deg, ...
                                              SD.EndY_deg-SD.StartY_deg);
                        rr.SaccLatency_ms=SD.Onset_ms-stim_ms;
                        rr.SaccDuration_ms=SD.Duration_ms;
                        rr.SaccPeakVel_degps=SD.PeakVelocity_degps;
                    end
                    if makeQCFigure && iSession==qcSessionIndex && numel(qcTraces)<nQCTrials
                        qcTraces=appendStruct(qcTraces, ...
                            makeQCTrace(t_ms,speedTrace,eye(:,1:2),choice_ms,SD,P,rr));
                    end
                end
            end
            trialLocal(kk)=rr;
        end
        trialLocal=addMainSequenceResiduals(trialLocal,minTrialsPerDirection);
        trialLocal=addStartControls(trialLocal,minTrialsPerDirection, ...
            applyBaselineCorrection);
        trialOut=trialLocal;

        inSacc=([trialLocal.MotorSystem]=="Saccade")';
        SR=makeSaccadeGroupRecordCombined(trialLocal(inSacc), ...
            minTrialsPerDirection,iSession,monkey,sessionDate,"All");
        sessionOut=SR;
        for phaseIndex=1:2
            if phaseIndex==1
                phaseName="Early";
            else
                phaseName="Late";
            end
            phaseMask=inSacc & ([trialLocal.LearningPhase]==phaseName)';
            PR=makeSaccadeGroupRecordCombined(trialLocal(phaseMask), ...
                minTrialsPerPhaseDirection,iSession,monkey,sessionDate,phaseName);
            phaseOut=appendStruct(phaseOut,PR);
        end

        for motorIndex=1:2
            if motorIndex==1
                motorName="Saccade";
            else
                motorName="Reach";
            end
            hasMotor=([trialLocal.MotorSystem]==motorName)';
            FR=makeFixationGroupRecord(trialLocal(hasMotor),minTrialsForFixation, ...
                iSession,monkey,sessionDate,motorName);
            fixationOut=appendStruct(fixationOut,FR);
        end

        blockValues=unique([trialLocal.BlockCount]);
        for b=blockValues
            inBlock=[trialLocal.BlockCount]==b;
            if ~any(inBlock), continue; end
            for blockPhaseIndex=1:2
                if blockPhaseIndex==1
                    blockPhaseName="Early";
                else
                    blockPhaseName="Late";
                end
                inPhase=inBlock & ([trialLocal.LearningPhase]==blockPhaseName);
                btr=trialLocal(inPhase);
                if isempty(btr)
                    nSacL=0; nSacR=0; nReach=0;
                else
                    nSacL=nnz(([btr.MotorSystem]=="Saccade") & ([btr.Direction]=="Left"));
                    nSacR=nnz(([btr.MotorSystem]=="Saccade") & ([btr.Direction]=="Right"));
                    nReach=nnz([btr.MotorSystem]=="Reach");
                end
                firstRow=find(inBlock,1,'first');
                BR=struct('SessionIndex',iSession,'Monkey',string(monkey), ...
                    'SessionDate',string(sessionDate),'BlockCount',b, ...
                    'BlockType',trialLocal(firstRow).BlockType, ...
                    'Phase',blockPhaseName,'NRetained',numel(btr), ...
                    'NSaccLeft',nSacL,'NSaccRight',nSacR,'NReach',nReach);
                blockOut=appendStruct(blockOut,BR);
            end
        end

        if verbose
            nSacc=nnz([trialLocal.MotorSystem]=="Saccade");
            nReach=nnz([trialLocal.MotorSystem]=="Reach");
            nEarly=nnz([trialLocal.LearningPhase]=="Early");
            nLate=nnz([trialLocal.LearningPhase]=="Late");
            nOut=nnz([trialLocal.LearningPhase]=="Outside1to30");
            statusOut=sprintf(['[%2d/%2d] %s %s | novel sac/reach %3d/%3d | ' ...
                'early/late/out %3d/%3d/%3d | mlread %.1fs, total %.1fs'], ...
                js,nJobs,monkey,sessionDate,nSacc,nReach,nEarly,nLate,nOut, ...
                mlreadSeconds,toc(sessionTimer));
        end
    catch ME
        trialOut=struct([]);
        sessionOut=struct([]);
        phaseOut=struct([]);
        fixationOut=struct([]);
        blockOut=struct([]);
        failureOut=struct('SessionIndex',iSession,'Reason',string(ME.message));
        statusOut=sprintf('[%2d/%2d] FAILED session %d after %.1fs: %s', ...
            js,nJobs,iSession,toc(sessionTimer),ME.message);
    end
    trialParts{js}=trialOut;
    sessionParts{js}=sessionOut;
    phaseParts{js}=phaseOut;
    fixationParts{js}=fixationOut;
    blockParts{js}=blockOut;
    failureParts{js}=failureOut;
    statusParts{js}=statusOut;
end

TrialRecords=struct([]);
SessionRecords=struct([]);
PhaseRecords=struct([]);
FixationRecords=struct([]);
BlockRecords=struct([]);
failed=struct('SessionIndex',{},'Reason',{});
for js=1:nJobs
    if ~isempty(statusParts{js}), fprintf('%s\n',statusParts{js}); end
    if ~isempty(failureParts{js})
        failed(end+1,1)=failureParts{js};
        continue
    end
    if ~isempty(trialParts{js})
        if isempty(TrialRecords), TrialRecords=trialParts{js};
        else, TrialRecords=[TrialRecords;trialParts{js}]; end
    end
    if ~isempty(sessionParts{js})
        SessionRecords=appendStruct(SessionRecords,sessionParts{js});
    end
    if ~isempty(phaseParts{js})
        if isempty(PhaseRecords), PhaseRecords=phaseParts{js};
        else, PhaseRecords=[PhaseRecords;phaseParts{js}]; end
    end
    if ~isempty(fixationParts{js})
        if isempty(FixationRecords), FixationRecords=fixationParts{js};
        else, FixationRecords=[FixationRecords;fixationParts{js}]; end
    end
    if ~isempty(blockParts{js})
        if isempty(BlockRecords), BlockRecords=blockParts{js};
        else, BlockRecords=[BlockRecords;blockParts{js}]; end
    end
end

assert(~isempty(SessionRecords),'No sessions processed. Inspect failures above.');
TrialResults=struct2table(TrialRecords);
SessionResults=struct2table(SessionRecords);
PhaseResults=struct2table(PhaseRecords);
FixationResults=struct2table(FixationRecords);
BlockResults=struct2table(BlockRecords);
TrialResults=sortrows(TrialResults,{'SessionIndex','MLTrialNumber'});
SessionResults=sortrows(SessionResults,{'SessionIndex'});
PhaseResults=sortrows(PhaseResults,{'SessionIndex','Phase'});
FixationResults=sortrows(FixationResults,{'SessionIndex','MotorSystem'});

fprintf('\n========== EXTRACTION SUMMARY ==========\n');
ss=SessionResults;
pp=PhaseResults;
fprintf('%d processed sessions, %d with an overall endpoint estimate; ', ...
    height(ss),nnz(isfinite(ss.SigmaEndpointCorrected_deg)));
fprintf('%d/%d valid early/late phase estimates.\n', ...
    nnz(isfinite(pp.SigmaEndpointCorrected_deg)),height(pp));
if useOffset
    st=TrialResults.SaccadeStatus(TrialResults.MotorSystem=="Saccade");
    st(st=="")="NoEyeOrStimData";
    if ~isempty(st)
        [u,~,ic]=unique(st);
        cnt=accumarray(ic,1);
        fprintf('   Saccade detection (%d novel saccade trials):',numel(st));
        for k=1:numel(u)
            fprintf(' %s=%d (%.1f%%)',u(k),cnt(k),100*cnt(k)/numel(st));
        end
        fprintf('\n');
    end
end
if ~isempty(failed)
    fprintf('Skipped %d sessions:\n',numel(failed));
    for k=1:numel(failed)
        fprintf('  %d: %s\n',failed(k).SessionIndex,failed(k).Reason);
    end
end
if smoothLupeFixation
    colS=sprintf('FixSigma%s_deg',modeSuffix);
    col0=sprintf('FixSigma%sNoSmooth_deg',modeSuffix);
    fprintf('Fixation variability (%s), mean over sessions [smoothed | unsmoothed] (deg):\n',modeName);
    for ms=["Saccade","Reach"]
        fr=FixationResults(FixationResults.MotorSystem==ms,:);
        vS=fr.(colS); v0=fr.(col0);
        fprintf('   %-7s: %.4f | %.4f\n',ms,mean(vS,'omitnan'),mean(v0,'omitnan'));
    end
end
fprintf(['Per-direction sample variances are divided by (n-1); ', ...
         'session metric is NOT divided by trial count.\n']);
fprintf(['Both directions must meet the minimum N to report a combined metric. ', ...
         'See N...Left / N...Right in the CSVs.\n']);

groupNames="Pooled";
useStartControl = controlForStartPosition && useOffset;
if controlForStartPosition && ~useOffset
    warning('controlForStartPosition needs endpointMethod = ''offset''; using uncontrolled metrics.');
end
if useStartControl
    endpointCol="SigmaEndpointStartResid_deg";
    ampMeanCol="AmplitudeStartAdjMean_deg";
    ampCVCol="AmplitudeStartAdjCV";
    startTag=" (start-controlled)";
else
    endpointCol=string(sprintf('SigmaEndpoint%s_deg',modeSuffix));
    ampMeanCol="AmplitudeMean_deg";
    ampCVCol="AmplitudeCV";
    startTag="";
end

analysisNames=["EarlyLateEndpoint","EarlyLateAmplitudeMean","EarlyLateAmplitudeCV", ...
    "EarlyLatePeakVelResidualSD","EarlyLatePeakVelCV","EarlyLateDurationCV", ...
    "EarlyLateLatencyMean","EarlyLateLatencyCV","SaccadeReachFixationVariability"];
sourceTables={PhaseResults,PhaseResults,PhaseResults, ...
    PhaseResults,PhaseResults,PhaseResults, ...
    PhaseResults,PhaseResults,FixationResults};
groupColumns={"Phase","Phase","Phase", ...
    "Phase","Phase","Phase", ...
    "Phase","Phase","MotorSystem"};
levelAs=["Early","Early","Early", ...
    "Early","Early","Early", ...
    "Early","Early","Saccade"];
levelBs=["Late","Late","Late", ...
    "Late","Late","Late", ...
    "Late","Late","Reach"];
metricColumns=[endpointCol,ampMeanCol,ampCVCol, ...
    "PeakVelResidualSD_degps","PeakVelCV","DurationCV", ...
    "LatencyMean_ms","LatencyCV",string(sprintf('FixSigma%s_deg',modeSuffix))];

StatsRecords=struct([]);
for cc=1:numel(analysisNames)
    for gg=1:numel(groupNames)
        [a,b,pairedIds] = matchedPairs(sourceTables{cc},groupNames(gg), ...
            groupColumns{cc},levelAs(cc),levelBs(cc),metricColumns(cc));
        SR = pairedTRecord(a,b,pairedIds,groupNames(gg),analysisNames(cc), ...
            levelAs(cc),levelBs(cc),metricColumns(cc));
        StatsRecords=appendStruct(StatsRecords,SR);
    end
end
StatsResults=struct2table(StatsRecords);

DescRecords=struct([]);
descNames=["EndpointDispersion","AmplitudeMean","AmplitudeCV","PeakVelResidualSD", ...
    "PeakVelCV","DurationCV","LatencyMean","LatencyCV"];
descColumns=[endpointCol,ampMeanCol, ...
    ampCVCol,"PeakVelResidualSD_degps","PeakVelCV","DurationCV", ...
    "LatencyMean_ms","LatencyCV"];
for dd=1:numel(descNames)
    for gg=1:numel(groupNames)
        vals=SessionResults.(char(descColumns(dd)));
        vals=vals(isfinite(vals));
        n=numel(vals); meanVal=NaN; sdVal=NaN; semVal=NaN;
        if n>=1, meanVal=mean(vals); end
        if n>=2, sdVal=std(vals,0); semVal=sdVal/sqrt(n); end
        DR=struct('Analysis',descNames(dd),'Group',groupNames(gg), ...
            'Metric',descColumns(dd),'N',n, ...
            'Mean',meanVal,'SD',sdVal,'SEM',semVal);
        DescRecords=appendStruct(DescRecords,DR);
    end
end
DescriptiveResults=struct2table(DescRecords);

fprintf('\n============= PAIRED T-TESTS (session-level) =============\n');
disp(StatsResults(:,{'Analysis','Group','N','MeanA','SEMA','MeanB','SEMB', ...
    'MeanDifference','SEMDifference','T','DF','P'}));
fprintf(['POOLED tests treat sessions as replicates, not animals; ' ...
    'these p-values are exploratory.\n']);

if makeFigures
    orange=[0.85 0.33 0.10];
    blue=[0.30 0.75 0.93];

    yLabels={'Endpoint variability (deg)', ...
             'Amplitude (deg)', ...
             'Amplitude CV', ...
             'Peak-velocity residual SD (deg/s)', ...
             'Peak-velocity CV', ...
             'Duration CV', ...
             'Latency (ms)', ...
             'Latency CV', ...
             'Fixation variability (deg)'};
    if useOffset && makeQCFigure && ~isempty(qcTraces)
        plotSaccadeQC(qcTraces,P,qcSessionIndex,qcSpeedSmoothBins);
    end

    if makeCombinedSummaryFigure
        allShortTitles={'Endpoint variability','Mean amplitude','Amplitude CV', ...
            'Peak-velocity residual SD','Peak-velocity CV','Duration CV', ...
            'Mean latency','Latency CV','Fixation variability'};
        [okPanel,panelIdx]=ismember(combinedPanels,analysisNames);
        assert(all(okPanel),'combinedPanels contains unknown analysis names.');
        nPanels=numel(panelIdx);
        style14=struct('fontSize',combinedFontSize, ...
            'dotDiameter_mm',combinedDotDiameter_mm, ...
            'pairLineWidth',0.5,'summaryLineWidth',0.75,'summary',summaryStyle, ...
            'summaryOffset',combinedSummaryOffset,'summarySide',combinedSummarySide, ...
            'showPairLines',combinedShowPairLines,'jitter',combinedJitter, ...
            'meanWidthEqualsCap',combinedMeanWidthEqualsCap, ...
            'dotColor',combinedDotColor,'colorSummary',combinedColorSummary, ...
            'summaryWidthScale',combinedSummaryWidthScale, ...
            'axisAspect',combinedAxisAspect,'xPad',combinedXPad);
        fig14=figure('Color','w','Units','centimeters', ...
            'Position',[2 2 combinedFigureSize_cm], ...
            'Name','14 - Summary, both monkeys combined');
        tl=tiledlayout(2,ceil(nPanels/2),'Padding','compact','TileSpacing','compact');
        fprintf('\n===== FIGURE 14: both monkeys combined (pooled paired t-tests, exploratory) =====\n');
        for pp=1:nPanels
            printPooledStatsLine(StatsResults,analysisNames,panelIdx(pp), ...
                char('A'+pp-1),allShortTitles,levelAs,levelBs);
        end
        notShown=setdiff(1:numel(analysisNames),panelIdx,'stable');
        if ~isempty(notShown)
            fprintf('--- Not plotted in Figure 14 (report in the text) ---\n');
            for cc=notShown
                printPooledStatsLine(StatsResults,analysisNames,cc,'-', ...
                    allShortTitles,levelAs,levelBs);
            end
        end

        for pp=1:nPanels
            cc=panelIdx(pp);
            ax=nexttile(tl);
            isFixAnalysis=groupColumns{cc}=="MotorSystem";
            [a,b]=matchedPairs(sourceTables{cc},"Pooled", ...
                groupColumns{cc},levelAs(cc),levelBs(cc),metricColumns(cc));
            if isFixAnalysis, colorB=blue; else, colorB=orange; end
            pairedPlotWithStats(ax,a,b, ...
                {char(levelAs(cc)),char(levelBs(cc))},orange,colorB,gridMode, ...
                StatsResults(StatsResults.Analysis==analysisNames(cc) & ...
                             StatsResults.Group=="Pooled",:), ...
                yAxisFromZero,style14);
            title(ax,sprintf('%c   %s',char('A'+pp-1),allShortTitles{cc}));
            ylabel(ax,yLabels{cc});
            if metricColumns(cc)==endpointCol && ~isempty(endpointYLimits_deg)
                setYLimNice(ax,endpointYLimits_deg);
            elseif metricColumns(cc)==ampCVCol && ~isempty(amplitudeCVYLimits)
                setYLimNice(ax,amplitudeCVYLimits);
            elseif isFixAnalysis && ~isempty(fixationYLimits_deg)
                setYLimNice(ax,fixationYLimits_deg);
            end
        end
    end
end

if saveResults
    if ~exist(outputFolder,'dir'), mkdir(outputFolder); end
    stem=fullfile(outputFolder,'EyeVariability_CombinedDirections_AllSessions');
    save([stem '.mat'],'TrialResults','SessionResults','PhaseResults', ...
        'FixationResults','BlockResults','StatsResults','DescriptiveResults', ...
        'failed','sessionIndices', ...
        'applyBaselineCorrection','baselineWindow_s','fixationWindow_s', ...
        'choicePostWindow_s','minBaselineValidFraction','minFixationValidFraction', ...
        'minEndpointValidFraction','minTrialsPerDirection','minTrialsPerPhaseDirection', ...
        'minTrialsForFixation','lupeBlockPositionMode','endpointMethod','P', ...
        'lupeFlipDirectionCheck','controlForStartPosition', ...
        'smoothLupeFixation','lupeFixationSmooth_ms','-v7.3');
    writetable(TrialResults,[stem '_Trials.csv']);
    writetable(SessionResults,[stem '_Sessions.csv']);
    writetable(PhaseResults,[stem '_EarlyLate.csv']);
    writetable(FixationResults,[stem '_Fixation.csv']);
    writetable(BlockResults,[stem '_BlockCounts.csv']);
    writetable(StatsResults,[stem '_PairedTTests.csv']);
    writetable(DescriptiveResults,[stem '_Descriptives.csv']);
    fprintf('\nSaved .mat and 7 .csv tables in: %s\n',outputFolder);
end

function g=makeGrid(window)
    g=linspace(window(1),window(2),round(diff(window)*1000)+1);
end

function ranks=completedTrialsByBlock(blockCounts,errors)
    ranks=nan(size(blockCounts));
    blocks=unique(blockCounts(isfinite(blockCounts)));
    for k=1:numel(blocks)
        tr=find(blockCounts==blocks(k) & errors==0);
        ranks(tr)=1:numel(tr);
    end
end

function [speed,xs,ys]=eyeSpeed(eyeXY,dt_ms,smooth_ms)
    x=eyeXY(:,1); y=eyeXY(:,2);
    n=max(1,round(smooth_ms/dt_ms));
    xs=movmean(x,n,'omitnan'); ys=movmean(y,n,'omitnan');
    bad=~isfinite(x) | ~isfinite(y);
    xs(bad)=NaN; ys(bad)=NaN;
    if numel(x)<2
        speed=nan(size(x)); return
    end
    speed=1000*hypot(gradient(xs,dt_ms),gradient(ys,dt_ms));
end

function [S,speed]=detectChoiceSaccade(eyeXY,t_ms,dt_ms,stim_ms,choice_ms,direction,P)
    S=struct('Status',"NotRun",'Onset_ms',NaN,'Offset_ms',NaN, ...
        'Duration_ms',NaN,'PeakVelocity_degps',NaN, ...
        'StartX_deg',NaN,'StartY_deg',NaN,'EndX_deg',NaN,'EndY_deg',NaN, ...
        'NSaccades',NaN,'PrimaryIsAcquisition',false);
    [speed,xs,ys]=eyeSpeed(eyeXY,dt_ms,P.smoothWindow_ms);
    x=eyeXY(:,1); y=eyeXY(:,2);

    inSearch=t_ms>=stim_ms & t_ms<=choice_ms+P.searchAfterChoice_ms;
    if nnz(inSearch)<3, S.Status="NoSamples"; return; end
    if any(~isfinite(speed(inSearch))), S.Status="MissingSamples"; return; end
    if any(speed(inSearch)>P.maxPlausibleVelocity_degps)
        S.Status="Artefact"; return
    end

    above=speed>P.velocityThreshold_degps;
    d=diff([false; above(:); false]);
    onI=find(d==1); offI=find(d==-1)-1;
    if isempty(onI), S.Status="NoSaccade"; return; end
    onT=t_ms(onI); offT=t_ms(offI);
    dur=offT-onT;
    pk=zeros(numel(onI),1);
    for k=1:numel(onI), pk(k)=max(speed(onI(k):offI(k))); end
    dx=xs(offI)-xs(onI); dy=ys(offI)-ys(onI);
    amp=hypot(dx,dy);
    isSac=pk>=P.minPeakVelocity_degps & dur>=P.minSaccadeDuration_ms & ...
          dur<=P.maxSaccadeDuration_ms & isfinite(amp);

    earliest=stim_ms+P.minSaccadeLatency_ms;
    if any(isSac & amp>=P.minPrimaryAmplitude_deg & onT>=stim_ms & onT<earliest)
        S.Status="Anticipatory"; return
    end
    inTask=isSac & onT>=earliest & onT<=choice_ms;
    S.NSaccades=nnz(inTask);
    iPrim=find(inTask & amp>=P.minPrimaryAmplitude_deg,1,'first');
    iAcq=find(inTask,1,'last');
    if isempty(iPrim), S.Status="NoPrimarySaccade"; return; end
    S.PrimaryIsAcquisition=(iPrim==iAcq);
    if direction=="Left"
        rightWay=dx(iPrim)<0;
    else
        rightWay=dx(iPrim)>0;
    end
    if ~rightWay, S.Status="PrimaryWrongDirection"; return; end

    S.Onset_ms=onT(iPrim); S.Offset_ms=offT(iPrim);
    S.Duration_ms=dur(iPrim); S.PeakVelocity_degps=pk(iPrim);

    pre=P.preOnsetWindow_ms;
    inStart=t_ms>=onT(iPrim)+pre(1) & t_ms<onT(iPrim)+pre(2) & ...
        isfinite(x) & isfinite(y);
    nReqStart=max(1,round(diff(pre)/dt_ms));
    if nnz(inStart)<ceil(P.minWindowValidFraction*nReqStart)
        S.Status="StartWindowInvalid"; return
    end

    nextI=find(onI>offI(iPrim) & pk>=P.minPeakVelocity_degps & ...
        dur>=P.minSaccadeDuration_ms & amp>=P.minCorrectiveAmplitude_deg,1,'first');
    if isempty(nextI), nextT=Inf; else, nextT=onT(nextI); end
    post=P.postOffsetWindow_ms;
    inEnd=t_ms>=offT(iPrim)+post(1) & t_ms<=offT(iPrim)+post(2) & ...
        t_ms<nextT & isfinite(x) & isfinite(y);
    nReqEnd=round(diff(post)/dt_ms)+1;
    if nnz(inEnd)<ceil(P.minWindowValidFraction*nReqEnd)
        S.Status="EndWindowInvalid"; return
    end

    S.StartX_deg=mean(x(inStart)); S.StartY_deg=mean(y(inStart));
    S.EndX_deg=mean(x(inEnd));     S.EndY_deg=mean(y(inEnd));
    S.Status="OK";
end

function rows=addMainSequenceResiduals(rows,minN)
    if isempty(rows), return; end
    isS=[rows.MotorSystem]=="Saccade";
    dirs=[rows.Direction];
    for d=["Left","Right"]
        idx=find(isS & dirs==d);
        if isempty(idx), continue; end
        amp=[rows(idx).Amplitude_deg]';
        pv=[rows(idx).SaccPeakVel_degps]';
        du=[rows(idx).SaccDuration_ms]';
        ok=isfinite(amp) & isfinite(pv) & isfinite(du);
        if nnz(ok)<max(3,minN), continue; end
        pPV=polyfit(amp(ok),pv(ok),1);
        pDU=polyfit(amp(ok),du(ok),1);
        rPV=pv(ok)-polyval(pPV,amp(ok));
        rDU=du(ok)-polyval(pDU,amp(ok));
        k=idx(ok);
        for j=1:numel(k)
            rows(k(j)).PeakVelResidual_degps=rPV(j);
            rows(k(j)).DurationResidual_ms=rDU(j);
        end
    end
end

function rows=addStartControls(rows,minN,useCorrected)
    if isempty(rows), return; end
    isS=[rows.MotorSystem]=="Saccade";
    dirs=[rows.Direction];
    for d=["Left","Right"]
        idx=find(isS & dirs==d);
        if isempty(idx), continue; end
        if useCorrected
            st=[[rows(idx).SaccStartCorrectedX_deg]' [rows(idx).SaccStartCorrectedY_deg]'];
            en=[[rows(idx).EndpointCorrectedX_deg]' [rows(idx).EndpointCorrectedY_deg]'];
        else
            st=[[rows(idx).SaccStartX_deg]' [rows(idx).SaccStartY_deg]'];
            en=[[rows(idx).EndpointRawX_deg]' [rows(idx).EndpointRawY_deg]'];
        end
        amp=[rows(idx).Amplitude_deg]';
        ok=all(isfinite(st),2) & all(isfinite(en),2) & isfinite(amp);
        if nnz(ok)<max(5,minN), continue; end
        stOk=st(ok,:);
        Xd=[ones(nnz(ok),1) stOk];
        B=Xd\en(ok,:);
        res=en(ok,:)-Xd*B;
        bA=Xd\amp(ok);
        ampAdj=amp(ok)-(stOk-mean(stOk,1))*bA(2:3);
        k=idx(ok);
        for j=1:numel(k)
            rows(k(j)).EndResidX_deg=res(j,1);
            rows(k(j)).EndResidY_deg=res(j,2);
            rows(k(j)).AmplitudeStartAdj_deg=ampAdj(j);
        end
    end
end

function Q=makeQCTrace(t_ms,speed,eyeXY,choice_ms,SD,P,rr)
    rel=t_ms-choice_ms;
    keep=rel>=-400 & rel<=300;
    Q=struct('MLTrialNumber',rr.MLTrialNumber,'Direction',rr.Direction, ...
        'Status',SD.Status,'t_ms',rel(keep),'Speed',speed(keep), ...
        'X',eyeXY(keep,1),'Y',eyeXY(keep,2), ...
        'Onset_ms',SD.Onset_ms-choice_ms,'Offset_ms',SD.Offset_ms-choice_ms, ...
        'EndWin_ms',SD.Offset_ms-choice_ms+P.postOffsetWindow_ms);
end

function plotSaccadeQC(Q,P,sessionIndex,speedSmoothBins)
    if nargin<4 || isempty(speedSmoothBins), speedSmoothBins=1; end
    posColor=[0.85 0.33 0.10];
    qcXLim_ms=[-150 150];
    figure('Color','w','Position',[60 60 1500 900], ...
        'Name',sprintf('12 - QC saccade detection, session %d',sessionIndex));
    tiledlayout('flow','Padding','compact','TileSpacing','compact');
    for k=1:numel(Q)
        ax=nexttile; hold(ax,'on');

        yyaxis(ax,'left');
        if speedSmoothBins>1
            spd=smoothdata(Q(k).Speed,'gaussian',speedSmoothBins);
        else
            spd=Q(k).Speed;
        end
        plot(ax,Q(k).t_ms,spd,'-','Color','k');
        yline(ax,P.velocityThreshold_degps,'r:');
        ylabel(ax,'Speed (deg/s)');

        yyaxis(ax,'right');
        plot(ax,Q(k).t_ms,Q(k).X,'-','Color',posColor);
        plot(ax,Q(k).t_ms,Q(k).Y,'-','Color',posColor);
        ylabel(ax,'Position (deg)');

        xline(ax,0,'k--');
        if isfinite(Q(k).Onset_ms)
            xline(ax,Q(k).Onset_ms,'-','Color',[0 0.7 0],'LineWidth',1.2);
            xline(ax,Q(k).Offset_ms,'-','Color','m','LineWidth',1.2);
            xline(ax,Q(k).EndWin_ms(1),':','Color','m','LineWidth',1.0);
            xline(ax,Q(k).EndWin_ms(2),':','Color','m','LineWidth',1.0);
        end

        xlim(ax,qcXLim_ms);
        ax.XColor='k';
        ax.YAxis(1).Color='k';
        ax.YAxis(2).Color=posColor;
        title(ax,sprintf('ML %d %s: %s',Q(k).MLTrialNumber,Q(k).Direction, ...
            Q(k).Status),'FontSize',8,'Interpreter','none');
        xlabel(ax,'Time from choice code (ms)');
        set(ax,'FontSize',8,'TickDir','out'); box(ax,'off');
    end
end

function G=makeSaccadeGroupRecordCombined(rows,minN,session,monkey,date,phase)
    G=struct('SessionIndex',session,'Monkey',string(monkey), ...
        'SessionDate',string(date),'Phase',string(phase), ...
        'NSelected',numel(rows),'NSelectedLeft',0,'NSelectedRight',0, ...
        'NEndpointRaw',0,'NEndpointCorrected',0, ...
        'NEndpointRawLeft',0,'NEndpointRawRight',0, ...
        'NEndpointCorrectedLeft',0,'NEndpointCorrectedRight',0, ...
        'SigmaEndpointRaw_deg',NaN,'SigmaEndpointCorrected_deg',NaN, ...
        'NAmplitude',0,'NAmplitudeLeft',0,'NAmplitudeRight',0, ...
        'AmplitudeMean_deg',NaN,'AmplitudeSD_deg',NaN, ...
        'AmplitudeCV',NaN, ...
        'NSaccadeOK',0,'NKinematicLeft',0,'NKinematicRight',0, ...
        'PeakVelMean_degps',NaN,'PeakVelCV',NaN, ...
        'DurationMean_ms',NaN,'DurationCV',NaN, ...
        'PeakVelResidualSD_degps',NaN,'DurationResidualSD_ms',NaN, ...
        'LatencyMean_ms',NaN,'LatencyCV',NaN, ...
        'FractionPrimaryNotAcquiring',NaN, ...
        'NStartResidLeft',0,'NStartResidRight',0, ...
        'SigmaEndpointStartResid_deg',NaN, ...
        'AmplitudeStartAdjMean_deg',NaN,'AmplitudeStartAdjCV',NaN);
    if isempty(rows),return;end
    directions=[rows.Direction];
    isL=directions=="Left"; isR=directions=="Right";
    G.NSelectedLeft=nnz(isL);G.NSelectedRight=nnz(isR);

    rawL=[[rows(isL).EndpointRawX_deg]' [rows(isL).EndpointRawY_deg]'];
    rawR=[[rows(isR).EndpointRawX_deg]' [rows(isR).EndpointRawY_deg]'];
    corrL=[[rows(isL).EndpointCorrectedX_deg]' [rows(isL).EndpointCorrectedY_deg]'];
    corrR=[[rows(isR).EndpointCorrectedX_deg]' [rows(isR).EndpointCorrectedY_deg]'];
    [sigRaw,nRL,nRR]=combinedDirectionDispersion(rawL,rawR,minN);
    [sigCorr,nCL,nCR]=combinedDirectionDispersion(corrL,corrR,minN);
    G.NEndpointRawLeft=nRL;G.NEndpointRawRight=nRR;
    G.NEndpointCorrectedLeft=nCL;G.NEndpointCorrectedRight=nCR;
    G.NEndpointRaw=nRL+nRR;G.NEndpointCorrected=nCL+nCR;
    G.SigmaEndpointRaw_deg=sigRaw;
    G.SigmaEndpointCorrected_deg=sigCorr;

    ampL=[rows(isL).Amplitude_deg]'; ampR=[rows(isR).Amplitude_deg]';
    ampL=ampL(isfinite(ampL) & ampL>=0);
    ampR=ampR(isfinite(ampR) & ampR>=0);
    nAL=numel(ampL);nAR=numel(ampR);
    G.NAmplitudeLeft=nAL;G.NAmplitudeRight=nAR;
    G.NAmplitude=nAL+nAR;
    if nAL>=minN && nAR>=minN && mean(ampL)>0 && mean(ampR)>0
        CV_L=std(ampL,0)/mean(ampL);
        CV_R=std(ampR,0)/mean(ampR);
        G.AmplitudeCV=sqrt(0.5*(CV_L^2+CV_R^2));
        G.AmplitudeMean_deg=0.5*(mean(ampL)+mean(ampR));
        G.AmplitudeSD_deg=sqrt(0.5*(var(ampL,0)+var(ampR,0)));
    end

    pvL=finiteCol([rows(isL).SaccPeakVel_degps]);
    pvR=finiteCol([rows(isR).SaccPeakVel_degps]);
    duL=finiteCol([rows(isL).SaccDuration_ms]);
    duR=finiteCol([rows(isR).SaccDuration_ms]);
    rpL=finiteCol([rows(isL).PeakVelResidual_degps]);
    rpR=finiteCol([rows(isR).PeakVelResidual_degps]);
    rdL=finiteCol([rows(isL).DurationResidual_ms]);
    rdR=finiteCol([rows(isR).DurationResidual_ms]);
    laL=finiteCol([rows(isL).SaccLatency_ms]);
    laR=finiteCol([rows(isR).SaccLatency_ms]);
    G.NKinematicLeft=numel(pvL); G.NKinematicRight=numel(pvR);
    G.PeakVelMean_degps=combinedMean(pvL,pvR,minN);
    G.PeakVelCV=combinedCV(pvL,pvR,minN);
    G.DurationMean_ms=combinedMean(duL,duR,minN);
    G.DurationCV=combinedCV(duL,duR,minN);
    G.PeakVelResidualSD_degps=combinedSD(rpL,rpR,minN);
    G.DurationResidualSD_ms=combinedSD(rdL,rdR,minN);
    G.LatencyMean_ms=combinedMean(laL,laR,minN);
    G.LatencyCV=combinedCV(laL,laR,minN);
    okRows=[rows.SaccadeStatus]=="OK";
    G.NSaccadeOK=nnz(okRows);
    if G.NSaccadeOK>=2*minN
        G.FractionPrimaryNotAcquiring=mean(~[rows(okRows).PrimaryIsAcquisition]);
    end

    aaL=finiteCol([rows(isL).AmplitudeStartAdj_deg]);
    aaR=finiteCol([rows(isR).AmplitudeStartAdj_deg]);
    G.AmplitudeStartAdjMean_deg=combinedMean(aaL,aaR,minN);
    G.AmplitudeStartAdjCV=combinedCV(aaL,aaR,minN);
    resL=[[rows(isL).EndResidX_deg]' [rows(isL).EndResidY_deg]'];
    resR=[[rows(isR).EndResidX_deg]' [rows(isR).EndResidY_deg]'];
    [G.SigmaEndpointStartResid_deg,G.NStartResidLeft,G.NStartResidRight]= ...
        combinedDirectionDispersion(resL,resR,minN);
end

function v=finiteCol(v)
    v=double(v(:)); v=v(isfinite(v));
end

function m=combinedMean(L,R,minN)
    m=NaN;
    if numel(L)>=minN && numel(R)>=minN, m=0.5*(mean(L)+mean(R)); end
end

function cv=combinedCV(L,R,minN)
    cv=NaN;
    if numel(L)>=minN && numel(R)>=minN && mean(L)>0 && mean(R)>0
        cv=sqrt(0.5*((std(L,0)/mean(L))^2+(std(R,0)/mean(R))^2));
    end
end

function s=combinedSD(L,R,minN)
    s=NaN;
    if numel(L)>=minN && numel(R)>=minN, s=sqrt(0.5*(var(L,0)+var(R,0))); end
end

function [sigma,nL,nR]=combinedDirectionDispersion(leftXY,rightXY,minN)
    leftXY=leftXY(all(isfinite(leftXY),2),:);
    rightXY=rightXY(all(isfinite(rightXY),2),:);
    nL=size(leftXY,1);nR=size(rightXY,1);
    sigma=NaN;
    if nL<minN || nR<minN,return;end
    totalL=var(leftXY(:,1),0)+var(leftXY(:,2),0);
    totalR=var(rightXY(:,1),0)+var(rightXY(:,2),0);
    sigma=sqrt(0.5*(totalL+totalR));
end

function G=makeFixationGroupRecord(rows,minN,session,monkey,date,motor)
    G=struct('SessionIndex',session,'Monkey',string(monkey), ...
        'SessionDate',string(date),'MotorSystem',string(motor), ...
        'NSelected',numel(rows),'NFixRaw',0,'NFixCorrected',0, ...
        'FixSigmaRaw_deg',NaN,'FixSigmaCorrected_deg',NaN, ...
        'NFixJitter',0,'FixJitterMeanRMS_deg',NaN, ...
        'FixJitterSD_deg',NaN, ...
        'FixSigmaRawNoSmooth_deg',NaN,'FixSigmaCorrectedNoSmooth_deg',NaN);
    if isempty(rows), return; end
    rawXY=[[rows.FixRawX_deg]' [rows.FixRawY_deg]'];
    corrXY=[[rows.FixCorrectedX_deg]' [rows.FixCorrectedY_deg]'];
    R=dispersionMetric(rawXY,minN); C=dispersionMetric(corrXY,minN);
    G.NFixRaw=R.N; G.NFixCorrected=C.N;
    G.FixSigmaRaw_deg=R.Sigma; G.FixSigmaCorrected_deg=C.Sigma;
    raw0=[[rows.FixRawNoSmoothX_deg]' [rows.FixRawNoSmoothY_deg]'];
    corr0=[[rows.FixCorrectedNoSmoothX_deg]' [rows.FixCorrectedNoSmoothY_deg]'];
    R0=dispersionMetric(raw0,minN); C0=dispersionMetric(corr0,minN);
    G.FixSigmaRawNoSmooth_deg=R0.Sigma; G.FixSigmaCorrectedNoSmooth_deg=C0.Sigma;
    j=[rows.FixJitterRMS_deg]'; j=j(isfinite(j));
    G.NFixJitter=numel(j);
    if numel(j)>=minN
        G.FixJitterMeanRMS_deg=mean(j);
        G.FixJitterSD_deg=std(j,0);
    end
end

function M=dispersionMetric(xy,minN)
    xy=xy(all(isfinite(xy),2),:);
    M.N=size(xy,1); M.Sigma=NaN;
    if M.N>=minN
        M.Sigma=hypot(std(xy(:,1),0),std(xy(:,2),0));
    end
end

function arr=appendStruct(arr,item)
    if isempty(arr), arr=item; else, arr(end+1,1)=item; end
end

function [a,b,ids,monkeys]=matchedPairs(T,scope,groupColumn,nameA,nameB,valueColumn)
    if scope=="Pooled"
        keep=true(height(T),1);
    else
        keep=T.Monkey==scope;
    end
    A=T(keep & T.(char(groupColumn))==nameA,:);
    B=T(keep & T.(char(groupColumn))==nameB,:);
    [ids,ia,ib]=intersect(A.SessionIndex,B.SessionIndex);
    field=char(valueColumn);
    av=A.(field); bv=B.(field);
    a=av(ia); b=bv(ib);
    monkeys=A.Monkey(ia);
    assert(all(monkeys==B.Monkey(ib)), 'Monkey mismatch in paired session IDs.');
end

function S=pairedTRecord(a,b,ids,scope,analysisName,levelA,levelB,metric)
    pairMask=isfinite(a)&isfinite(b);
    a=a(pairMask); b=b(pairMask);
    ids=ids(pairMask);
    n=numel(a);
    S=struct('Analysis',string(analysisName), 'Group',string(scope), ...
       'LevelA',string(levelA),'LevelB',string(levelB),'Metric',string(metric), ...
       'N',n,'MeanA',NaN,'SEMA',NaN,'MeanB',NaN,'SEMB',NaN,'MeanDifference',NaN, ...
       'SDDifference',NaN,'SEMDifference',NaN, ...
       'T',NaN,'DF',NaN,'P',NaN,'H',false, ...
       'CI95Lower',NaN,'CI95Upper',NaN, ...
       'SessionIndices',string(''));
    if n==0, return; end
    S.MeanA=mean(a); S.MeanB=mean(b);
    S.MeanDifference=mean(a-b);
    S.SessionIndices=join(string(ids(:)'),",");
    if n<2, return; end
    S.SEMA=std(a,0)/sqrt(n); S.SEMB=std(b,0)/sqrt(n);
    S.SDDifference=std(a-b,0);
    S.SEMDifference=S.SDDifference/sqrt(n);
    if all(a==b)
        S.T=0; S.DF=n-1; S.P=1; S.H=false;
        S.CI95Lower=0; S.CI95Upper=0;
    else
        [h,p,ci,st]=ttest(a,b,'Alpha',0.05,'Tail','both');
        S.H=logical(h); S.P=p; S.T=st.tstat; S.DF=st.df;
        S.CI95Lower=ci(1); S.CI95Upper=ci(2);
    end
end

function pairedPlotWithStats(ax,a,b,names,colA,colB,gridMode,statRow,yAxisFromZero,style)
    def=struct('fontSize',11,'dotDiameter_mm',1.3, ...
        'pairLineWidth',0.75,'summaryLineWidth',1.0,'summary','meanSEM', ...
        'summaryOffset',0,'summarySide','outer', ...
        'showPairLines',true,'jitter',0,'meanWidthEqualsCap',false, ...
        'dotColor',[],'colorSummary',false,'summaryWidthScale',1, ...
        'axisAspect',[],'xPad',[]);
    fn=fieldnames(def);
    for i=1:numel(fn)
        if ~isfield(style,fn{i}), style.(fn{i})=def.(fn{i}); end
    end
    dotDiam_pt=style.dotDiameter_mm/25.4*72;
    dotSize=dotDiam_pt^2;

    hold(ax,'on');
    both=isfinite(a)&isfinite(b);
    a=a(both); b=b(both);
    lineGray=[0.45 0.45 0.45];
    dx=0.95; sumOff=style.summaryOffset;
    rs=RandStream('mt19937ar','Seed',1);
    jA=style.jitter*(2*rand(rs,numel(a),1)-1);
    jB=style.jitter*(2*rand(rs,numel(b),1)-1);
    if strcmpi(style.summarySide,'left'), sideB=-1; else, sideB=1; end

    allVals=[a(:);b(:)];
    if isempty(allVals)
        yLow=0; yHigh=1;
    else
        rng=max(allVals)-min(allVals);
        if rng==0, rng=max(abs(allVals))+eps; end
        if yAxisFromZero
            yLow=min(0,min(allVals));
        else
            yLow=min(allVals)-0.08*rng;
        end
        yHigh=max(allVals)+0.18*rng;
    end

    if isempty(a)
        xlim(ax,[0.5 2.5]);
    else
        xA=1; xB=xA+dx;
        if style.showPairLines
            plot(ax,[xA+jA';xB+jB'],[a';b'],'-','Color',lineGray, ...
                'LineWidth',style.pairLineWidth,'HandleVisibility','off');
        end
        if isempty(style.dotColor), dotA=colA; dotB=colB;
        else, dotA=style.dotColor; dotB=style.dotColor; end
        if style.colorSummary, sumA=colA; sumB=colB;
        else, sumA=[0 0 0]; sumB=[0 0 0]; end
        scatter(ax,xA+jA,a,dotSize,dotA,'filled');
        scatter(ax,xB+jB,b,dotSize,dotB,'filled','HandleVisibility','off');
        drawSummary(ax,xA-sumOff,a,style,sumA);
        drawSummary(ax,xB+sideB*sumOff,b,style,sumB);
        if ~isempty(statRow) && isfinite(statRow.P(1))
            text(ax,(xA+xB)/2,max([a;b])+0.05*(yHigh-yLow), ...
                pStars(statRow.P(1)),'HorizontalAlignment','center', ...
                'VerticalAlignment','bottom','FontSize',style.fontSize);
        end
        if isempty(style.xPad)
            xlim(ax,[0.4, 1+dx+0.6]);
        else
            xlim(ax,[1-style.xPad(1), 1+dx+style.xPad(2)]);
        end
        xticks(ax,[xA xB]); xticklabels(ax,names);
    end

    ylim(ax,[yLow yHigh]);
    yt=yticks(ax);
    if numel(yt)>=2
        step=yt(2)-yt(1);
        top=yt(end);
        if top<yHigh-1e-9*step, top=top+step; end
        bottom=yt(1);
        if bottom>yLow+1e-9*step, bottom=bottom-step; end
        nStep=round((top-bottom)/step);
        ylim(ax,[bottom top]);
        yticks(ax,bottom+step*(0:nStep));
    end
    noLeadingZeroYTicks(ax);
    tidyAx(ax,gridMode);
    if ~isempty(style.axisAspect)
        pbaspect(ax,[style.axisAspect 1 1]);
    end
    set(ax,'FontSize',style.fontSize,'TitleFontSizeMultiplier',1, ...
        'LabelFontSizeMultiplier',1);
end

function drawSummary(ax,x,v,style,col)
    if nargin<5 || isempty(col), col=[0 0 0]; end
    v=v(isfinite(v));
    if isempty(v), return; end
    lw=style.summaryLineWidth;
    if style.summaryOffset==0
        wMean=0.15; wCap=0.07; wBox=0.12;
    else
        wMean=0.10; wCap=0.05; wBox=0.10;
    end
    if isfield(style,'meanWidthEqualsCap') && style.meanWidthEqualsCap
        wMean=wCap;
    end
    if isfield(style,'summaryWidthScale')
        k=style.summaryWidthScale;
        wMean=k*wMean; wCap=k*wCap; wBox=k*wBox;
    end
    if strcmpi(style.summary,'box')
        q=quantile(v,[0.25 0.5 0.75]);
        iqrV=q(3)-q(1);
        lo=min(v(v>=q(1)-1.5*iqrV)); hi=max(v(v<=q(3)+1.5*iqrV));
        patch(ax,[x-wBox x+wBox x+wBox x-wBox],[q(1) q(1) q(3) q(3)],'w','FaceColor','none', ...
            'EdgeColor',col,'LineWidth',lw,'HandleVisibility','off');
        plot(ax,[x-wBox x+wBox],[q(2) q(2)],'-','Color',col,'LineWidth',lw*1.5,'HandleVisibility','off');
        plot(ax,[x x],[q(3) hi],'-','Color',col,'LineWidth',lw,'HandleVisibility','off');
        plot(ax,[x x],[lo q(1)],'-','Color',col,'LineWidth',lw,'HandleVisibility','off');
    else
        m=mean(v);
        if numel(v)>=2, se=std(v,0)/sqrt(numel(v)); else, se=0; end
        plot(ax,[x x],[m-se m+se],'-','Color',col,'LineWidth',lw,'HandleVisibility','off');
        plot(ax,[x-wCap x+wCap],[m-se m-se],'-','Color',col,'LineWidth',lw,'HandleVisibility','off');
        plot(ax,[x-wCap x+wCap],[m+se m+se],'-','Color',col,'LineWidth',lw,'HandleVisibility','off');
        plot(ax,[x-wMean x+wMean],[m m],'-','Color',col,'LineWidth',lw*1.5,'HandleVisibility','off');
    end
end

function noLeadingZeroYTicks(ax)
    yt=yticks(ax);
    lab=regexprep(compose('%g',yt(:)),'^(-?)0\.','$1.');
    yticklabels(ax,lab);
end

function setYLimNice(ax,lims)
    ylim(ax,lims);
    yticks(ax,'auto');
    noLeadingZeroYTicks(ax);
end

function printPooledStatsLine(StatsResults,analysisNames,cc,letter,titles,levelAs,levelBs)
    sr=StatsResults(StatsResults.Analysis==analysisNames(cc) & ...
                    StatsResults.Group=="Pooled",:);
    if isempty(sr) || isnan(sr.P(1))
        if isempty(sr), nn=0; else, nn=sr.N(1); end
        fprintf('%c  %-26s N = %d, p = N/A\n',letter,titles{cc},nn);
    else
        fprintf(['%c  %-26s %s = %.4g ± %.2g, %s = %.4g ± %.2g (mean ± SEM), ' ...
            'difference = %.4g ± %.2g, N = %d, t(%d) = %.2f, ' ...
            'p = %.3g, 95%% CI of difference = [%.4g, %.4g]\n'], ...
            letter,titles{cc},levelAs(cc),sr.MeanA(1),sr.SEMA(1), ...
            levelBs(cc),sr.MeanB(1),sr.SEMB(1),sr.MeanDifference(1), ...
            sr.SEMDifference(1),sr.N(1),sr.DF(1),sr.T(1),sr.P(1), ...
            sr.CI95Lower(1),sr.CI95Upper(1));
    end
end

function s=pStars(p)
    if p<1e-4, s='****';
    elseif p<1e-3, s='***';
    elseif p<0.01, s='**';
    elseif p<0.05, s='*';
    else, s='n.s.';
    end
end

function tidyAx(ax,mode)
    grid(ax,mode); box(ax,'off'); set(ax,'TickDir','out','FontSize',11);
end

function token=getSessionToken(Sessions,index)
    if isnumeric(Sessions)
        token=sprintf('%.0f',Sessions(index));
    elseif iscell(Sessions)
        token=strtrim(char(Sessions{index}));
    elseif isstring(Sessions)
        token=char(strtrim(Sessions(index)));
    elseif ischar(Sessions)
        token=strtrim(Sessions(index,:));
    else
        error('Unexpected session token type.');
    end
    assert(~isempty(token) && all(isstrprop(token,'digit')), ...
        'Invalid session token at index %d: %s',index,token);
    if index<33
        token=sprintf('%06.0f',str2double(token));
        assert(numel(token)==6,'Pumpy date not YYMMDD: %s',token);
    else
        token=sprintf('%08.0f',str2double(token));
        assert(numel(token)==8,'Lupe date not MMDDYYYY: %s',token);
    end
end

function [monkey,sessionDate,sessionFolder,alignedFile,mlFile,codeFile,codeVar]= ...
    findSessionFiles(iSession,token,NeuralRoot,PumpyBhvDir,LupeDataDir,Test,LupeYear)
    codeFile=''; codeVar='';
    if iSession<33
        monkey='Pumpy';
        yy=token(1:2); mm=token(3:4); dd=token(5:6);
        sessionDate=[mm dd '20' yy];
        sessionFolder=fullfile(NeuralRoot,[Test sessionDate]);
        d=dir(fullfile(PumpyBhvDir,[token '*.bhv2']));
        assert(numel(d)==1,'Expected 1 Pumpy bhv2 matching %s, found %d.',token,numel(d));
        mlFile=fullfile(PumpyBhvDir,d(1).name);
    else
        monkey='Lupe';
        mm=token(1:2); dd=token(3:4);
        sessionDate=[mm dd LupeYear];
        sessionFolder=fullfile(LupeDataDir,sessionDate);
        mlDate=[LupeYear(3:4) mm dd];
        mlFile=firstExisting({fullfile(LupeDataDir,[mlDate '.bhv2']), ...
            fullfile(sessionFolder,[mlDate '.bhv2'])});
        assert(~isempty(mlFile),'No Lupe bhv2 %s.bhv2.',mlDate);
        codeVar=['S' sessionDate];
        codeFile=firstExisting({fullfile(LupeDataDir,[codeVar '.mat']), ...
            fullfile(sessionFolder,[codeVar '.mat'])});
        assert(~isempty(codeFile),'Missing Lupe Ripple codes %s.mat.',codeVar);
    end
    alignedFile=fullfile(sessionFolder,[sessionDate '_stimulus_Eye.mat']);
    assert(exist(alignedFile,'file')==2,'Missing aligned eye file: %s',alignedFile);
end

function path=firstExisting(candidates)
    path='';
    for i=1:numel(candidates)
        if exist(candidates{i},'file')==2
            path=candidates{i}; return
        end
    end
end

function idx=reconstructLupeMLIndices(data,codeFile,codeVar,TM,nExpected)
    raw=load(codeFile,codeVar);
    assert(isfield(raw,codeVar),'Missing %s variable in %s.',codeVar,codeFile);
    eventStruct=raw.(codeVar);
    assert(iscell(eventStruct) && numel(eventStruct)>=2, ...
        'Expected %s to be a cell of Ripple event times/codes.',codeVar);
    codes=eventStruct{1,2};
    nStart=nnz(codes==9); nEnd=nnz(codes==18);
    assert(nStart==nEnd || nStart==nEnd+1, ...
        'Lupe Ripple trial-start/end mismatch: %d starts, %d ends.',nStart,nEnd);
    nRipple=nEnd;
    assert(numel(data)>=nRipple, ...
        'Lupe has %d ML trials but %d completed Ripple event trials.',numel(data),nRipple);
    b=double([data(1:nRipple).Block]);
    bc=double([data(1:nRipple).BlockCount]);
    te=double([data(1:nRipple).TrialError]);
    idx=(1:nRipple)';
    uniqCount=unique(bc);
    uniqBlock=unique(b);
    repeatedCounts=[];
    if numel(uniqCount)>numel(uniqBlock)
        seen=[];
        for k=1:numel(uniqCount)
            blockTypes=unique(b(bc==uniqCount(k)));
            assert(numel(blockTypes)==1, ...
                'Several block types in Lupe BlockCount %d.',uniqCount(k));
            if any(ismember(seen,blockTypes))
                repeatedCounts(end+1)=uniqCount(k);
            end
            seen(end+1)=blockTypes;
        end
    end
    if ~isempty(repeatedCounts)
        idx(ismember(bc(idx),repeatedCounts))=[];
    end
    idx(te(idx)~=0)=[];
    if numel(idx)~=nExpected
        error(['Lupe mapping mismatch: reconstructed %d original ML trials, ' ...
            'A has %d retained rows. Cannot safely process.'],numel(idx),nExpected);
    end
    markerBlocks=double(TM.BlockCode(:));
    markerWithin=double(TM.TrialWithinBlock(:));
    assert(numel(markerBlocks)==nExpected && numel(markerWithin)==nExpected, ...
        'Lupe block/trial marker size mismatch.');
    actualBlocks=double([data(idx).Block])';
    actualWithin=double([data(idx).TrialWithinBlock])';
    assert(isequal(markerBlocks,actualBlocks) && isequal(markerWithin,actualWithin), ...
        'Lupe ML order != Ripple marker order: refusing an incorrect analysis.');
end