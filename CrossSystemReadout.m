clearvars, clc
close all

%% 0. SETTINGS
RUN_SESSION_LOOP = true;
SAVE_PROJ        = false;
EXPORT_FIGS      = false;
projFile         = 'WithinAndCrossSystemReadout_Proj.mat';

SEARCH_BINS   = 5:60;
BIN_EXT       = 3;
var_angle     = 2;
Sim_behavSess = [11 15 34 35 37 45 49 50];

FixHold   = 13;
CueON     = 25;
TRAJ_BINS = 13:50;

cd('C:\Users\giarroccof2\OneDrive - National Institutes of Health\Franco\NeuralData\') ;
Sessions = importdata('RecordingSessionsM1M2_Final.txt');
Folder=cd('C:\Users\giarroccof2\OneDrive - National Institutes of Health\Franco\NeuralData\') ;

Test='TestPumpy2_';
Year='2022';

%% 1. SESSION LOOP
if RUN_SESSION_LOOP

    Sessions2Anal=1:length(Sessions);

    Ortgn  =  nan(length(Sessions),2,8);

    All_Dim          =  nan (100, 4, 8,length(Sessions));
    All_Vectors      =  nan (100, 4, 8,length(Sessions));
    Significant_Neuron     =  nan (100, 4, 8,length(Sessions));

    Shared_Neuron     =  nan (100, 4, 8,length(Sessions));

    for nSession= Sessions2Anal

        nSession
        Session=[];
        Session=Sessions(nSession);
        subpath = fullfile(Folder);

        if nSession>32
            namefolder=strcat('0',num2str(Session));
            cd(strcat(subpath,'\',namefolder));
            load SessionSARSAValues.mat
            Sarsa = SessionSARSAValues;
            load TrialsMarkers.mat

            TrialsMarkers = TrialsMarkers;
        end
        if nSession<33
            StrSess=num2str(Session);
            subpath = fullfile(Folder, strcat(Test,StrSess(3:6),Year));
            cd(subpath)
            load SARSASessionValues.mat
            Sarsa = SARSASessionValues;
            load TrialsMarkers_StimOn_100_50.mat
            TrialsMarkers=TrialsMarkers_StimOn_100_50;

        end
        SessionData=[];
        load SessionData_StimOn_250_50.mat;
        SessionData = SessionData_StimOn_250_50;

        load SessionStimValues.mat

        TrialsMarkers = TrialsMarkers;

        Value = SessionStimValues;

        Directions=[];
        Directions= FindDirection(TrialsMarkers);
        N_Block=TrialsMarkers.BlockCode;
        Reward=TrialsMarkers.Reward_Output;
        StimulusRew=TrialsMarkers.HighRewProbStimSelected ;
        Block=TrialsMarkers.HandBlocks;
        NovelTrialsHand=find(TrialsMarkers.NovelBlocksHand  ==1);
        NovelTrialsEye=find(TrialsMarkers.NovelBlocksEye ==1);

        NovelTrialsOnly=union(NovelTrialsHand,NovelTrialsEye);

        N_Block_Eye=N_Block(NovelTrialsEye);
        Bs=unique(N_Block,"stable");
        allBls=zeros(size(N_Block));

        for nb = 1: size(Bs,2)
            hg=[]; hg=find(N_Block==Bs(nb));
            allBls(hg)=nb;

        end

        Eye_Bs=unique(N_Block_Eye,"stable");
        all_Eye_tr=zeros(size(N_Block_Eye));

        for Eye_nb = 1: size(Eye_Bs,2)
            hg_eye=[]; hg_eye=find(N_Block_Eye==Eye_Bs(Eye_nb));
            all_Eye_tr(hg_eye)=Eye_nb;

        end

        N_Block_Hand=N_Block(NovelTrialsHand);
        Hand_Bs=unique(N_Block_Hand,"stable");
        all_Hand_tr=zeros(size(N_Block_Hand));

        for Hand_nb = 1: size(Hand_Bs,2)
            hg_Hand=[]; hg_Hand=find(N_Block_Hand==Hand_Bs(Hand_nb));
            all_Hand_tr(hg_Hand)=Hand_nb;

        end

        Novel_Trials=min([size(NovelTrialsEye,2) size(NovelTrialsHand,2) ]);
        Alltrials=1:length(Reward);
        Familiar_Hand=find(TrialsMarkers.NovelBlocksHand  ==0);
        Familiar_Eye=find(TrialsMarkers.NovelBlocksEye  ==0);

        Novel_vs_Familiar= []; Novel_vs_Familiar=zeros(length(Reward),1); Novel_vs_Familiar=Novel_vs_Familiar-1; Novel_vs_Familiar(NovelTrialsHand)=1; Novel_vs_Familiar(NovelTrialsEye)=1;
        nTrials=zeros(size(N_Block,2),1);

        Left  = find ( Directions== 1 );
        Right = find ( Directions== 0 );

        RTs=TrialsMarkers.RTs;

        HandTrials=find(Block==1); HandTrials_left=intersect(NovelTrialsHand,Left); HandTrials_right=intersect(NovelTrialsHand,Right);
        EyeTrials=find(Block==0);  EyeTrials_left=intersect(NovelTrialsEye,Left); EyeTrials_right=intersect(NovelTrialsEye,Right);
        TrialsToAnalize=   [];

        ImageIDs= DefineIDs (N_Block,StimulusRew);

        BlockCount=N_Block-min(N_Block);
        All_Trials_WithinBlock=TrialsMarkers.TrialWithinBlock;
        uniqueTrials = unique(TrialsMarkers.TrialWithinBlock, 'stable');
        blockVector = zeros(size(TrialsMarkers.TrialWithinBlock));
        currentBlock = 1;

        for i = 1:length(TrialsMarkers.TrialWithinBlock)
            if TrialsMarkers.TrialWithinBlock(i) == uniqueTrials(1) && i > 1
                currentBlock = currentBlock + 1;
            end
            blockVector(i) = currentBlock;
        end

        n_bin=SessionData.Times;
        TimeUsed=SessionData.Times;
        TimeIdx=ismember(SessionData.Times,n_bin);
        TimeStamp=find(TimeIdx==1);

        [ PMd,   PFC,   dCd, dPut ,VS_Cd, VS_Put, GPi, Amy, numberofsess ]=GetElectrodesLocation_BothMonkeys(nSession );

        Alltrials=1:length(Reward);

        TrialsToAnalize=Alltrials;

        [DecData_PMd ]=CreateDataRegression_2(SessionData, TrialsToAnalize, TimeStamp, PMd);
        [DecData_PFC ]=CreateDataRegression_2(SessionData, TrialsToAnalize, TimeStamp, PFC);
        [DecData_dPut ]=CreateDataRegression_2(SessionData, TrialsToAnalize,  TimeStamp, dPut);
        [DecData_dCd ]=CreateDataRegression_2(SessionData, TrialsToAnalize, TimeStamp, dCd);
        [DecData_Vs_Put ]=CreateDataRegression_2(SessionData, TrialsToAnalize, TimeStamp, VS_Put);
        [DecData_Vs_Cd ]=CreateDataRegression_2(SessionData, TrialsToAnalize, TimeStamp, VS_Cd);
        [DecData_GPi ]=CreateDataRegression_2(SessionData, TrialsToAnalize, TimeStamp, GPi);
        [DecData_Amy]=CreateDataRegression_2(SessionData, TrialsToAnalize, TimeStamp, Amy);
        data={};
        data={ DecData_PMd, DecData_PFC, DecData_dPut, DecData_dCd, DecData_Vs_Put, DecData_Vs_Cd, DecData_GPi, DecData_Amy};

        zero_dir=find(Directions==0);
        Directions(zero_dir)=-1;

        if nSession <33

            X_nested_e = [Directions(NovelTrialsEye)' , Value(NovelTrialsEye),Reward(NovelTrialsEye)',ImageIDs(NovelTrialsEye)', TrialsMarkers.RTs(NovelTrialsEye)'];
            X_nested_a = [Directions(NovelTrialsHand)' , Value(NovelTrialsHand),Reward(NovelTrialsHand)',ImageIDs(NovelTrialsHand)',TrialsMarkers.RTs(NovelTrialsHand)'];

            St_V_Eye   =   Value(NovelTrialsEye)  ;

            St_V_Arm   =   Value(NovelTrialsHand)  ;

        elseif nSession >32

            X_nested_e = [Directions(NovelTrialsEye)' , Value(NovelTrialsEye)',Reward(NovelTrialsEye)',ImageIDs(NovelTrialsEye)', TrialsMarkers.RTs(NovelTrialsEye)'];
            X_nested_a = [Directions(NovelTrialsHand)' , Value(NovelTrialsHand)',Reward(NovelTrialsHand)',ImageIDs(NovelTrialsHand)',TrialsMarkers.RTs(NovelTrialsHand)'];
            St_V_Eye   =   Value(NovelTrialsEye)'   ;

            St_V_Arm   =   Value(NovelTrialsHand)'  ;

        end

        SV_Eye_index = ones(size(St_V_Eye,1),1)*2;

        SV_Arm_index = ones(size(St_V_Arm,1),1)*2;

        stim_p33_Eye = prctile(St_V_Eye, 33);
        stim_p66_Eye = prctile(St_V_Eye, 66);

        Eye_StimLow  = find(St_V_Eye <= stim_p33_Eye);
        Eye_StimHigh = find(St_V_Eye >= stim_p66_Eye);

        stim_p33_Arm = prctile(St_V_Arm, 33);
        stim_p66_Arm = prctile(St_V_Arm, 66);

        Arm_StimLow  = find(St_V_Arm <= stim_p33_Arm);
        Arm_StimHigh = find(St_V_Arm >= stim_p66_Arm);

        SV_Eye_index (Eye_StimLow)=1;     SV_Eye_index (Eye_StimHigh)=3;

        SV_Arm_index (Arm_StimLow)=1;     SV_Arm_index (Arm_StimHigh)=3;

        Eyelabels{1,nSession}= [  Directions(NovelTrialsEye)'  SV_Eye_index    All_Trials_WithinBlock(NovelTrialsEye)'                ]  ;
        Armlabels{1,nSession}= [  Directions(NovelTrialsHand)' SV_Arm_index   All_Trials_WithinBlock(NovelTrialsHand)'               ]  ;

        Proj_B_AV_Arm=nan(length(NovelTrialsHand), length(TimeStamp), 8 );
        Proj_B_SV_Arm =nan(length(NovelTrialsHand), length(TimeStamp), 8 );
        Proj_B_Dir_Arm =nan(length(NovelTrialsHand), length(TimeStamp), 8 );

        Proj_B_AV_Eye=nan(length(NovelTrialsEye), length(TimeStamp), 8 );
        Proj_B_SV_Eye =nan(length(NovelTrialsEye), length(TimeStamp), 8 );
        Proj_B_Dir_Eye =nan(length(NovelTrialsEye), length(TimeStamp), 8 );

        Proj_2_B_AV_Arm=nan(length(NovelTrialsHand), length(TimeStamp), 8 );
        Proj_2_B_SV_Arm =nan(length(NovelTrialsHand), length(TimeStamp), 8 );
        Proj_2_B_Dir_Arm =nan(length(NovelTrialsHand), length(TimeStamp), 8 );

        Proj_2_B_AV_Eye=nan(length(NovelTrialsEye), length(TimeStamp), 8 );
        Proj_2_B_SV_Eye =nan(length(NovelTrialsEye), length(TimeStamp), 8 );
        Proj_2_B_Dir_Eye =nan(length(NovelTrialsEye), length(TimeStamp), 8 );

        for REG =  1:size(data,2)

            DataMat=data{1,REG};

            if isempty(DataMat)
                nneurons(nSession,REG)=0;
            elseif ~isempty(DataMat)
                nneurons(nSession,REG)=size(DataMat,3);

                BetaDir_Eye=[]; BetaSV_Eye=[]; BetaAV_Eye=[];  Beta_NF_Eye=[]; Beta_Tr_Eye=[];
                BetaDir_Arm=[]; BetaSV_Arm=[]; BetaAV_Arm=[];  Beta_NF_Arm=[]; Beta_Tr_Arm=[];

                pDir_Eye=[]; pSV_Eye=[]; pAV_Eye=[];
                pDir_Arm=[]; pSV_Arm=[]; pAV_Arm=[];

                for   neu=1:size(DataMat,3)
                    parfor bin=1:size(DataMat,2)

                        Bdir=[];  Bdir=[]; Bsarsa=[];

                        B_Eye = fitlm(X_nested_e,DataMat(NovelTrialsEye,bin,neu),'linear' ,"CategoricalVars", [1 3 ]);
                        B_Arm = fitlm(X_nested_a,DataMat(NovelTrialsHand,bin,neu),'linear' ,"CategoricalVars", [1 3 ]);

                        BetaDir_Eye(neu,bin)=B_Eye.Coefficients{2,1};
                        BetaSV_Eye(neu,bin)=B_Eye.Coefficients{3,1};
                        BetaAV_Eye(neu,bin)=B_Eye.Coefficients{4,1};

                        pDir_Eye(neu,bin)=B_Eye.Coefficients{2,4};
                        pSV_Eye(neu,bin)=B_Eye.Coefficients{3,4};
                        pAV_Eye(neu,bin)=B_Eye.Coefficients{4,4};

                        BetaDir_Arm(neu,bin)=B_Arm.Coefficients{2,1};
                        BetaSV_Arm(neu,bin)=B_Arm.Coefficients{3,1};
                        BetaAV_Arm(neu,bin)=B_Arm.Coefficients{4,1};

                        pDir_Arm(neu,bin)=B_Arm.Coefficients{2,4};
                        pSV_Arm(neu,bin)=B_Arm.Coefficients{3,4};
                        pAV_Arm(neu,bin)=B_Arm.Coefficients{4,4};

                    end
                end

                Norm_Dir_Eye=vecnorm(BetaDir_Eye);
                bin_BetaDir_Eye=find(Norm_Dir_Eye==max(Norm_Dir_Eye));
                Beta_VectorDir_Eye=BetaDir_Eye(:,bin_BetaDir_Eye(1));

                Norm_SV_Eye=vecnorm(BetaSV_Eye);
                bin_BetaSV_Eye=find(Norm_SV_Eye==max(Norm_SV_Eye));
                Beta_VectorSV_Eye=BetaSV_Eye(:,bin_BetaSV_Eye(1));

                Norm_AV_Eye=vecnorm(BetaAV_Eye);
                bin_BetaAV_Eye=find(Norm_AV_Eye==max(Norm_AV_Eye));
                Beta_VectorAV_Eye=BetaAV_Eye(:,bin_BetaAV_Eye(1));

                Norm_Dir_Arm=vecnorm(BetaDir_Arm);
                bin_BetaDir_Arm=find(Norm_Dir_Arm==max(Norm_Dir_Arm));
                Beta_VectorDir_Arm=BetaDir_Arm(:,bin_BetaDir_Arm(1));

                Norm_SV_Arm=vecnorm(BetaSV_Arm);
                bin_BetaSV_Arm=find(Norm_SV_Arm==max(Norm_SV_Arm));
                Beta_VectorSV_Arm=BetaSV_Arm(:,bin_BetaSV_Arm(1));

                Norm_AV_Arm=vecnorm(BetaAV_Arm);
                bin_BetaAV_Arm=find(Norm_AV_Arm==max(Norm_AV_Arm));
                Beta_VectorAV_Arm=BetaAV_Arm(:,bin_BetaAV_Arm(1));

                All_Vectors(1:size(Beta_VectorDir_Eye,1),1,REG,nSession) = Beta_VectorDir_Eye;
                All_Vectors(1:size(Beta_VectorSV_Eye,1),2,REG,nSession) = Beta_VectorSV_Eye;

                All_Vectors(1:size(Beta_VectorDir_Arm,1),3,REG,nSession) = Beta_VectorDir_Arm;
                All_Vectors(1:size(Beta_VectorSV_Arm,1),4,REG,nSession) = Beta_VectorSV_Arm;

                Beta_VectorDir_Eye=Beta_VectorDir_Eye/norm(Beta_VectorDir_Eye);
                Beta_VectorSV_Eye=Beta_VectorSV_Eye/norm(Beta_VectorSV_Eye);
                Beta_VectorDir_Arm=Beta_VectorDir_Arm/norm(Beta_VectorDir_Arm);
                Beta_VectorSV_Arm=Beta_VectorSV_Arm/norm(Beta_VectorSV_Arm);

                Ortgn(nSession,1,REG)  =  dot(Beta_VectorDir_Arm,Beta_VectorDir_Eye);
                Ortgn(nSession,2,REG)  =  dot(Beta_VectorSV_Arm,Beta_VectorSV_Eye);

                All_Dim(1:size(Beta_VectorDir_Eye,1),1,REG,nSession) = Beta_VectorDir_Eye;
                All_Dim(1:size(Beta_VectorSV_Eye,1),2,REG,nSession) = Beta_VectorSV_Eye;
                All_Dim(1:size(Beta_VectorDir_Arm,1),3,REG,nSession) = Beta_VectorDir_Arm;
                All_Dim(1:size(Beta_VectorSV_Arm,1),4,REG,nSession) = Beta_VectorSV_Arm;

                Significant_Neuron ( find(pDir_Eye(:,bin_BetaDir_Eye(1))<.05), 1, REG,nSession)=1;
                Significant_Neuron ( find(pSV_Eye(:,bin_BetaSV_Eye(1))<.05), 2, REG,nSession)=1;
                Significant_Neuron ( find(pDir_Arm(:,bin_BetaDir_Arm(1))<.05), 3, REG,nSession)=1;
                Significant_Neuron ( find(pSV_Arm(:,bin_BetaSV_Arm(1))<.05), 4, REG,nSession)=1;

                PermData=[]; PermData=permute(DataMat, [3 2 1]);
                for     Trial_Beta=1:length(NovelTrialsEye)
                    for tb=1:size (PermData,2)
                        Proj_B_Dir_Eye(Trial_Beta,tb,REG)=dot(PermData(:,tb,NovelTrialsEye(Trial_Beta)),Beta_VectorDir_Eye);
                    end
                end
                for     Trial_Beta=1:length(NovelTrialsHand)
                    for tb=1:size (PermData,2)
                        Proj_B_Dir_Arm(Trial_Beta,tb,REG)=dot(PermData(:,tb,NovelTrialsHand(Trial_Beta)),Beta_VectorDir_Arm);
                    end
                end

                PermData=[]; PermData=permute(DataMat, [3 2 1]);
                for     Trial_Beta=1:length(NovelTrialsEye)
                    for tb=1:size (PermData,2)
                        Proj_B_SV_Eye(Trial_Beta,tb,REG)=dot(PermData(:,tb,NovelTrialsEye(Trial_Beta)),Beta_VectorSV_Eye);
                    end
                end
                for     Trial_Beta=1:length(NovelTrialsHand)
                    for tb=1:size (PermData,2)
                        Proj_B_SV_Arm(Trial_Beta,tb,REG)=dot(PermData(:,tb,NovelTrialsHand(Trial_Beta)),Beta_VectorSV_Arm);
                    end
                end

                PermData=[]; PermData=permute(DataMat, [3 2 1]);
                for     Trial_Beta=1:length(NovelTrialsEye)
                    for tb=1:size (PermData,2)
                        Proj_2_B_Dir_Eye(Trial_Beta,tb,REG)=dot(PermData(:,tb,NovelTrialsEye(Trial_Beta)),Beta_VectorDir_Arm);
                    end
                end

                for     Trial_Beta=1:length(NovelTrialsHand)
                    for tb=1:size (PermData,2)
                        Proj_2_B_Dir_Arm(Trial_Beta,tb,REG)=dot(PermData(:,tb,NovelTrialsHand(Trial_Beta)),Beta_VectorDir_Eye);
                    end
                end

                PermData=[]; PermData=permute(DataMat, [3 2 1]);
                for     Trial_Beta=1:length(NovelTrialsEye)
                    for tb=1:size (PermData,2)
                        Proj_2_B_SV_Eye(Trial_Beta,tb,REG)=dot(PermData(:,tb,NovelTrialsEye(Trial_Beta)),Beta_VectorSV_Arm);
                    end
                end
                for     Trial_Beta=1:length(NovelTrialsHand)
                    for tb=1:size (PermData,2)
                        Proj_2_B_SV_Arm(Trial_Beta,tb,REG)=dot(PermData(:,tb,NovelTrialsHand(Trial_Beta)),Beta_VectorSV_Eye);
                    end
                end

            end
        end

        Proj_B_SV_Arm_Sess{1,nSession}    =   Proj_B_SV_Arm ;
        Proj_B_Dir_Arm_Sess{1,nSession}   =   Proj_B_Dir_Arm;

        Proj_B_SV_Eye_Sess{1,nSession}    =   Proj_B_SV_Eye ;
        Proj_B_Dir_Eye_Sess{1,nSession}   =   Proj_B_Dir_Eye;

        Proj_2_B_SV_Arm_Sess{1,nSession}    =   Proj_2_B_SV_Arm ;
        Proj_2_B_Dir_Arm_Sess{1,nSession}   =   Proj_2_B_Dir_Arm;

        Proj_2_B_SV_Eye_Sess{1,nSession}    =   Proj_2_B_SV_Eye ;
        Proj_2_B_Dir_Eye_Sess{1,nSession}   =   Proj_2_B_Dir_Eye;

    end

    if SAVE_PROJ
        save(fullfile(Folder, projFile), ...
            'Proj_B_SV_Arm_Sess','Proj_B_Dir_Arm_Sess','Proj_B_SV_Eye_Sess','Proj_B_Dir_Eye_Sess', ...
            'Proj_2_B_SV_Arm_Sess','Proj_2_B_Dir_Arm_Sess','Proj_2_B_SV_Eye_Sess','Proj_2_B_Dir_Eye_Sess', ...
            'Eyelabels','Armlabels','Ortgn','All_Dim','All_Vectors','Significant_Neuron', ...
            'nneurons','-v7.3');
    end

else
    load(fullfile(Folder, projFile));
end

%% 2. NEURON-COUNT TABLE (Supplementary Table 1)
areaLabels = {
    'PMd'
    'vlPFC'
    'Put'
    'Cd'
    'lVS'
    'mVS'
    'GPi'
    'Amy'
    };

nSessions = size(nneurons,1);

sessionLabels = strings(nSessions,1);
for s = 1:nSessions
    if s <= 32
        sessionLabels(s) = sprintf('%d (MP)', s);
    else
        sessionLabels(s) = sprintf('%d (ML)', s);
    end
end

T = array2table(nneurons, 'VariableNames', areaLabels);

for a = 1:numel(areaLabels)
    col = T{:,a};
    strcol = strings(size(col));
    strcol(col > 0) = string(col(col > 0));
    strcol(col == 0) = "";
    T.(areaLabels{a}) = strcol;
end

T.Session = sessionLabels;
T = movevars(T,'Session','Before',1);

%% 3. SINGLE-SESSION CROSS-SYSTEM ANGLES (used only by the correlation figure)
[nSessions, nVars, nAreas] = size(Ortgn);
AllangleFolded = nan(nSessions, nVars, nAreas);
for ar = 1:nAreas
    for v = 1:nVars
        dots  = Ortgn(:, v, ar);
        valid = ~isnan(dots);
        if ~any(valid); continue; end
        theta_raw = acosd(min(max(dots(valid), -1), 1));
        AllangleFolded(valid, v, ar) = min(theta_raw, 180 - theta_raw);
    end
end

%% 4. TRIAL LABELS + CONCATENATION OF PROJECTIONS
ns = length(Eyelabels);

for ss= 1:ns
    Eyelabels{1,ss}(:,5)=ss;
    Armlabels{1,ss}(:,5)=ss;
end

allLabelEye = [];
allLabelArm = [];

for s = 1:ns
    M_Eye = Eyelabels{s};
    if ~isempty(M_Eye)
        allLabelEye = [allLabelEye; M_Eye];
    end

    M_Arm = Armlabels{s};
    if ~isempty(M_Arm)
        allLabelArm = [allLabelArm; M_Arm];
    end
end

Proj_1_B_SV_Arm_All  = concatSess(Proj_B_SV_Arm_Sess);
Proj_1_B_Dir_Arm_All = concatSess(Proj_B_Dir_Arm_Sess);
Proj_1_B_SV_Eye_All  = concatSess(Proj_B_SV_Eye_Sess);
Proj_1_B_Dir_Eye_All = concatSess(Proj_B_Dir_Eye_Sess);

Proj_2_B_SV_Arm_All  = concatSess(Proj_2_B_SV_Arm_Sess);
Proj_2_B_Dir_Arm_All = concatSess(Proj_2_B_Dir_Arm_Sess);
Proj_2_B_SV_Eye_All  = concatSess(Proj_2_B_SV_Eye_Sess);
Proj_2_B_Dir_Eye_All = concatSess(Proj_2_B_Dir_Eye_Sess);

nAreas = size(Proj_1_B_SV_Arm_All,3);

LAB.Arm = allLabelArm;
LAB.Eye = allLabelEye;

P.Arm.Dir1 = Proj_1_B_Dir_Arm_All;   P.Arm.SV1 = Proj_1_B_SV_Arm_All;   P.Arm.SV2 = Proj_2_B_SV_Arm_All;
P.Eye.Dir1 = Proj_1_B_Dir_Eye_All;   P.Eye.SV1 = Proj_1_B_SV_Eye_All;   P.Eye.SV2 = Proj_2_B_SV_Eye_All;

%% 5. STATE-SPACE TRAJECTORIES (stimulus value vs choice direction)
Eye_Color_Low   =  [ 0.976 0.318 0.176];
Eye_Color_High  =  [ 0.506 0.176 0.071];
Arm_Color_Low   =  [ 0.192 0.620 0.980];
Arm_Color_High  =  [ 0.016 0.212 0.396];

areaLabels_traj = {
    'PMd'
    'PFC'
    'dPut'
    'dCd'
    'VS-put'
    'VS-cd'
    'GPi'
    'Amygdala'
    };

CONDS = {'LL','LR','HL','HR'};
effList = {'Arm','Eye'};
for e = 1:numel(effList)
    ef = effList{e};
    G  = getTrialGroups(LAB.(ef));
    idxC.LL = intersect(G.StimLow,  G.Left);
    idxC.LR = intersect(G.StimLow,  G.Right);
    idxC.HL = intersect(G.StimHigh, G.Left);
    idxC.HR = intersect(G.StimHigh, G.Right);
    for c = 1:numel(CONDS)
        cn = CONDS{c};
        TR.(ef).CD1.(cn) = condMeanTraj(P.(ef).Dir1, idxC.(cn));
        TR.(ef).SV1.(cn) = condMeanTraj(P.(ef).SV1,  idxC.(cn));
        TR.(ef).SV2.(cn) = condMeanTraj(P.(ef).SV2,  idxC.(cn));
    end
end

for ar = 1:8
    figure,

    subplot(2,4,3)
    plotTrajPanel(TR.Arm.CD1, TR.Arm.SV1, ar, Arm_Color_Low, Arm_Color_High, FixHold, CueON, TRAJ_BINS);

    subplot(2,4,4)
    plotTrajPanel(TR.Arm.CD1, TR.Arm.SV2, ar, Arm_Color_Low, Arm_Color_High, FixHold, CueON, TRAJ_BINS);

    subplot(2,4,7)
    plotTrajPanel(TR.Eye.CD1, TR.Eye.SV1, ar, Eye_Color_Low, Eye_Color_High, FixHold, CueON, TRAJ_BINS);

    subplot(2,4,8)
    plotTrajPanel(TR.Eye.CD1, TR.Eye.SV2, ar, Eye_Color_Low, Eye_Color_High, FixHold, CueON, TRAJ_BINS);

    sgtitle(areaLabels_traj{ar}, 'FontSize',15,'FontWeight',"Bold");
end

%% 6. SAME vs OTHER READOUT DISTANCE + STATISTICS  (looped over effector)
areaLabels_plot = {
    'PMd'
    'vlPFC'
    'Put'
    'Cd'
    'lVS'
    'mVS'
    'GPi'
    'Amygdala'
    };

Colors = [ [54 140 66]/255;
    [210 212 113]/255;
    [59 127 137]/255;
    [175 149 132]/255;
    [67 170 175]/255;
    [232 174 135]/255;
    [140 140 140]/255;
    [243 168 168]/255 ];

nSessTot = numel(Sessions);

EFF(1).name      = 'Arm';
EFF(1).statName  = 'Arm';
EFF(1).scTicks   = [.2 1 1.6];
EFF(1).scLim     = [.2 1.6];
EFF(1).scTitle   = 'Arm - Stim value';

EFF(2).name      = 'Eye';
EFF(2).statName  = 'Saccade';
EFF(2).scTicks   = 0:.2:2.2;
EFF(2).scLim     = [.2 2.2];
EFF(2).scTitle   = 'Eye - Stim value';

R = struct();

for e = 1:numel(EFF)

    ef = EFF(e).name;

    [D1, D2] = computeSameOtherDist(LAB.(ef), P.(ef).Dir1, P.(ef).SV1, P.(ef).SV2, ...
        nAreas, nSessTot, SEARCH_BINS, BIN_EXT, ef);

    R.(ef).Dist_1 = D1;
    R.(ef).Dist_2 = D2;
    R.(ef).Delta  = D1 - D2;

    R.(ef).sumAll = summarizeSameOther(D1, D2);
    R.(ef).sumSim = summarizeSameOther(D1(Sim_behavSess,:), D2(Sim_behavSess,:));

    opt = struct('ticks', EFF(e).scTicks, 'lim', EFF(e).scLim, 'title', EFF(e).scTitle, ...
        'lineWidth', 1.5, 'markerSize', 8, 'export', EXPORT_FIGS);
    plotSameVsOther(R.(ef).sumAll, Colors, opt);

    opt = struct('ticks', 0:.2:2.2, 'lim', [0 2.2], 'title', [EFF(e).scTitle ' same behav'], ...
        'lineWidth', 1, 'markerSize', 5, 'export', false);
    plotSameVsOther(R.(ef).sumSim, Colors, opt);

    R.(ef).statsAll   = runReadoutStats(D1, D2, 1:size(D1,1), areaLabels_plot, EFF(e).statName, false);
    R.(ef).statsSim   = runReadoutStats(D1, D2, Sim_behavSess,  areaLabels_plot, EFF(e).statName, true);
    R.(ef).statsBehav = runBehavSimilarityStats(D1, D2, Sim_behavSess, areaLabels_plot, EFF(e).statName);

end

COL_EYE = [217  83  25]/255;
COL_ARM = [ 77 190 238]/255;
Rcorr = plotAngleVsDeltaBoth(AllangleFolded, var_angle, R.Eye.Delta, R.Arm.Delta, ...
    areaLabels_plot, COL_EYE, COL_ARM);
R.Eye.corrR = Rcorr.Eye;
R.Arm.corrR = Rcorr.Arm;

fprintf('\nAll analyses done.\n')

%% LOCAL FUNCTIONS

function Out = concatSess(C)
nSess = numel(C);
totalTrials = sum(cellfun(@(x) size(x,1), C));
[~, nTime, nAreas] = size(C{1});

Out = nan(totalTrials, nTime, nAreas);
rowStart = 1;
for s = 1:nSess
    M = C{s};
    t = size(M,1);
    Out(rowStart:rowStart+t-1,:,:) = M;
    rowStart = rowStart + t;
end
end

function G = getTrialGroups(M)
G.Left     = find(M(:,1) == -1);
G.Right    = find(M(:,1) == 1);
G.StimLow  = find(M(:,2) == 1);
G.StimHigh = find(M(:,2) == 3);
G.Session  = M(:,5);
end

function tr = condMeanTraj(Pr, idx)
tr = smoothdata(nanmean(Pr(idx,:,:)),'gaussian',1);
end

function plotTrajPanel(CD, SV, ar, colLow, colHigh, FixHold, CueON, bins)
conds  = {'LL','LR','HL','HR'};
styles = {':','-',':','-'};
cols   = {colLow, colLow, colHigh, colHigh};

for c = 1:4
    plot(CD.(conds{c})(:,bins,ar), SV.(conds{c})(:,bins,ar), ...
        'LineStyle',styles{c},'LineWidth',2,'Color',cols{c}); hold on
end

for c = 1:4
    plot(CD.(conds{c})(:,FixHold,ar), SV.(conds{c})(:,FixHold,ar), 'd','Color',[255 104 31]/255,'MarkerSize',7,...
        'MarkerEdgeColor','k','MarkerFaceColor',[0.7 0.7 0.7]); hold on
    plot(CD.(conds{c})(:,CueON,ar), SV.(conds{c})(:,CueON,ar), 's','Color',[255 104 31]/255,'MarkerSize',7,...
        'MarkerEdgeColor','k','MarkerFaceColor',[0.7 0.7 0.7]); hold on
end

xlabel ('Choice Direction')
ylabel ('Stimulus Value')
end

function [D1, D2] = computeSameOtherDist(lab, Dir1, SV1, SV2, nAreas, nSessTot, searchBins, binExt, effName)

G = getTrialGroups(lab);

D1 = nan(nSessTot, nAreas);
D2 = nan(nSessTot, nAreas);

offset = searchBins(1) - 1;

for b = unique(G.Session)'

    sess  = find(G.Session == b);
    lowS  = intersect(G.StimLow,  sess);
    highS = intersect(G.StimHigh, sess);
    L     = intersect(G.Left,  sess);
    Rt    = intersect(G.Right, sess);

    idx_LL = intersect(lowS,  L);
    idx_LR = intersect(lowS,  Rt);
    idx_HL = intersect(highS, L);
    idx_HR = intersect(highS, Rt);

    if isempty(idx_LL) || isempty(idx_LR) || isempty(idx_HL) || isempty(idx_HR)
        warning('%s session %d: empty LL/LR/HL/HR group, session skipped (NaN).', effName, b);
        continue
    end

    for ar = 1:nAreas

        y_LL = nanmean(SV1(idx_LL, searchBins, ar), 1);
        y_LR = nanmean(SV1(idx_LR, searchBins, ar), 1);
        y_HL = nanmean(SV1(idx_HL, searchBins, ar), 1);
        y_HR = nanmean(SV1(idx_HR, searchBins, ar), 1);

        [~, Bin_Left]  = max(abs(y_LL - y_HL));
        [~, Bin_Right] = max(abs(y_LR - y_HR));

        winL = (Bin_Left  + offset - binExt) : (Bin_Left  + offset + binExt);
        winR = (Bin_Right + offset - binExt) : (Bin_Right + offset + binExt);

        LL = condPoint(Dir1, SV1, idx_LL, winL, ar);
        LR = condPoint(Dir1, SV1, idx_LR, winR, ar);
        HL = condPoint(Dir1, SV1, idx_HL, winL, ar);
        HR = condPoint(Dir1, SV1, idx_HR, winR, ar);

        D1(b, ar) = mean([norm(HL - LL), norm(HR - LR)]);

        LL = condPoint(Dir1, SV2, idx_LL, winL, ar);
        LR = condPoint(Dir1, SV2, idx_LR, winR, ar);
        HL = condPoint(Dir1, SV2, idx_HL, winL, ar);
        HR = condPoint(Dir1, SV2, idx_HR, winR, ar);

        D2(b, ar) = mean([norm(HL - LL), norm(HR - LR)]);
    end
end
end

function pt = condPoint(PX, PY, idx, win, ar)
x  = nanmean(PX(idx, win, ar), 1);
y  = nanmean(PY(idx, win, ar), 1);
pt = [nanmean(x), nanmean(y)];
end

function S = summarizeSameOther(D1, D2)
S.nsess = sum(~isnan(D1), 1);

S.mean1 = mean(D1, 1, 'omitnan');
S.mean2 = mean(D2, 1, 'omitnan');
S.sem1  = std(D1, [], 1, 'omitnan') ./ sqrt(S.nsess);
S.sem2  = std(D2, [], 1, 'omitnan') ./ sqrt(S.nsess);

S.barMeans = reshape([S.mean1; S.mean2], 1, []);
S.barSEMs  = reshape([S.sem1;  S.sem2 ], 1, []);

diffD = D1 - D2;
[S.ttest_h, S.ttest_p] = ttest(D1, D2);
S.sepIdx    = mean(diffD, 1, 'omitnan');
S.sepIdxSEM = std(diffD, [], 1, 'omitnan') ./ sqrt(S.nsess);
S.ciLow     = prctile(diffD,  2.5, 1);
S.ciHigh    = prctile(diffD, 97.5, 1);
end

function Rcorr = plotAngleVsDeltaBoth(Aall, var_angle, DeltaEye, DeltaArm, areaLabels, colEye, colArm)
nAreas    = size(DeltaEye, 2);
Rcorr.Eye = nan(1, nAreas);
Rcorr.Arm = nan(1, nAreas);

D    = {DeltaEye, DeltaArm};
cols = {colEye, colArm};
efs  = {'Eye', 'Arm'};
yTxt = [0.95 0.80];

fig = figure('Color','w','Position',[100 100 1100 520]);

for area = 1:nAreas

    ax = subplot(2,4,area); hold on

    for k = 1:2
        ang   = Aall(:, var_angle, area);
        d     = D{k}(:, area);
        valid = ~isnan(ang) & ~isnan(d);
        X = ang(valid);
        Y = d(valid);

        plot(X, Y, '.', 'Color', cols{k}, 'MarkerSize', 14);

        if numel(X) >= 2
            mdl = fitlm(X, Y);
            xx  = linspace(min(X), max(X), 100);
            yy  = predict(mdl, xx');
            plot(xx, yy, '-', 'Color', cols{k}, 'LineWidth', 2);

            r = corr(X, Y, 'rows', 'complete');
            Rcorr.(efs{k})(area) = r;
            text(0.05, yTxt(k), ['r = ' fmtNoLeadZero(r)], ...
                'Units','normalized','FontSize',12,'Color',cols{k}, ...
                'VerticalAlignment','top');
        end
    end

    if area == 1 || area == 2 || area == 4
        ylim([-.5 1.5]); yt = [-.5 0 1.5]; ytl = {'-.5','0','1.5'};
    else
        ylim([-.5 1]);   yt = [-.5 0 1];   ytl = {'-.5','0','1'};
    end
    xlim([0 90]);
    set(ax, 'XTick', [0 90], 'YTick', yt, 'YTickLabel', ytl, ...
        'TickDir', 'out', 'LineWidth', .75, 'FontSize', 11, 'Box', 'off');

    if area <= 4
        set(ax, 'XTickLabel', {});
    else
        xlabel('Angle \theta');
    end
    if area == 1 || area == 5
        ylabel({'\Delta value difference', '(Matched - Cross)'});
    end

    title(areaLabels{area}, 'FontWeight', 'normal', 'FontSize', 12);
end

annotation(fig, 'textbox', [0.20 0.95 0.10 0.05], 'String', 'Saccade', ...
    'Color', colEye, 'EdgeColor', 'none', 'FontSize', 13, ...
    'HorizontalAlignment', 'right', 'VerticalAlignment', 'middle');
annotation(fig, 'textbox', [0.30 0.95 0.10 0.05], 'String', 'Reach', ...
    'Color', colArm, 'EdgeColor', 'none', 'FontSize', 13, ...
    'HorizontalAlignment', 'left', 'VerticalAlignment', 'middle');
end

function s = fmtNoLeadZero(r)
s = regexprep(sprintf('%.2f', r), '^(-?)0\.', '$1.');
end

function plotSameVsOther(S, Colors, opt)
figure('Color','w','Position',[300 300 400 400]); hold on;

maxVal = 2.5;
plot([0 maxVal], [0 maxVal], 'k--', 'LineWidth', 1);

for ar = 1:numel(S.mean1)

    plot([S.mean2(ar)-S.sem2(ar), S.mean2(ar)+S.sem2(ar)], ...
        [S.mean1(ar), S.mean1(ar)], ...
        'Color', Colors(ar,:), 'LineWidth', opt.lineWidth);

    plot([S.mean2(ar), S.mean2(ar)], ...
        [S.mean1(ar)-S.sem1(ar), S.mean1(ar)+S.sem1(ar)], ...
        'Color', Colors(ar,:), 'LineWidth', opt.lineWidth);

    plot(S.mean2(ar), S.mean1(ar), 'o', ...
        'MarkerFaceColor', Colors(ar,:), ...
        'MarkerEdgeColor', 'none', ...
        'MarkerSize', opt.markerSize);
end

axis square;
set(gca, ...
    'XTick', opt.ticks, ...
    'YTick', opt.ticks, ...
    'TickDir','out', ...
    'LineWidth', .5,  ...
    'FontSize',5);

xlim(opt.lim);
ylim(opt.lim);

xlabel('other');
ylabel('same');
title(opt.title);
box off;

if opt.export
    exportgraphics(gcf, strcat(opt.title, '.pdf'), 'Resolution', 500);
end
end

function L = buildLong(D1, D2, sessList, areaLabels, simSess)
nAreas  = size(D1, 2);
L.dist  = [];
L.cond  = {};
L.area  = {};
L.mSess = {};
L.monk  = {};
L.behav = {};

for ar = 1:nAreas
    for s = sessList(:)'

        if s <= 32
            monk = 'M1';
        else
            monk = 'M2';
        end
        sessLabel = sprintf('%s_S%02d', monk, s);

        if ismember(s, simSess)
            behav = 'Similar';
        else
            behav = 'Different';
        end

        d1 = D1(s, ar);
        if ~isnan(d1)
            L.dist(end+1)  = d1;
            L.cond{end+1}  = 'Matched';
            L.area{end+1}  = areaLabels{ar};
            L.mSess{end+1} = sessLabel;
            L.monk{end+1}  = monk;
            L.behav{end+1} = behav;
        end

        d2 = D2(s, ar);
        if ~isnan(d2)
            L.dist(end+1)  = d2;
            L.cond{end+1}  = 'Cross';
            L.area{end+1}  = areaLabels{ar};
            L.mSess{end+1} = sessLabel;
            L.monk{end+1}  = monk;
            L.behav{end+1} = behav;
        end
    end
end
end

function St = runReadoutStats(D1, D2, sessList, areaLabels, effName, isSubset)
nAreas = size(D1, 2);
L = buildLong(D1, D2, sessList, areaLabels, []);

if isSubset
    fprintf('\n=== Cross-system readout — Similar behavior sessions %s ===\n', effName)
    fprintf('Sessions: %s\n', mat2str(sessList))
else
    fprintf('\n=== Cross-system readout data summary %s ===\n', effName)
end
fprintf('Total observations:    %d\n', length(L.dist))
fprintf('Matched observations:  %d\n', sum(strcmp(L.cond, 'Matched')))
fprintf('Cross observations:    %d\n', sum(strcmp(L.cond, 'Cross')))
fprintf('\nObservations per area:\n')
for ar = 1:nAreas
    n_match = sum(strcmp(L.area, areaLabels{ar}) & strcmp(L.cond, 'Matched'));
    n_cross = sum(strcmp(L.area, areaLabels{ar}) & strcmp(L.cond, 'Cross'));
    fprintf('  %-8s matched=%d  cross=%d\n', areaLabels{ar}, n_match, n_cross)
end

if ~isSubset
    fprintf('\nFitting ANOVAN model...\n')
end
modelMatrix = [...
    1 0 0;
    0 1 0;
    0 0 1;
    1 1 0];

[St.p_anovan, St.tbl, St.anovaStats] = anovan(L.dist', ...
    {L.cond', L.area', L.mSess'}, ...
    'model',    modelMatrix, ...
    'varnames', {'Condition','Area','MonkeySession'}, ...
    'display',  'off');

if ~isSubset
    fprintf('\nFull ANOVAN table:\n')
    disp(St.tbl)
end

tbl = St.tbl;
St.p_cond = NaN; St.F_cond = NaN; St.df1_cond = NaN;
St.p_area = NaN; St.F_area = NaN; St.df1_area = NaN;
St.p_int  = NaN; St.F_int  = NaN; St.df1_int  = NaN;
St.df_error = tbl{end-1, 3};

for row = 2:size(tbl,1)-1
    tname = strtrim(tbl{row,1});
    if strcmpi(tname, 'Condition')
        St.F_cond = tbl{row,6}; St.p_cond = tbl{row,7}; St.df1_cond = tbl{row,3};
    elseif strcmpi(tname, 'Area')
        St.F_area = tbl{row,6}; St.p_area = tbl{row,7}; St.df1_area = tbl{row,3};
    elseif ~isempty(strfind(tname,'Condition')) && ~isempty(strfind(tname,'Area'))
        St.F_int = tbl{row,6}; St.p_int = tbl{row,7}; St.df1_int = tbl{row,3};
    end
end

if isSubset
    fprintf('\n--- ANOVAN results (similar behavior sessions) ---\n')
else
    fprintf('\n=== ANOVAN results ===\n')
end
if ~isnan(St.F_cond)
    fprintf('%-25s F(%d,%d) = %.3f, p = %.4f\n', 'Condition', St.df1_cond, St.df_error, St.F_cond, St.p_cond)
end
if ~isnan(St.F_area)
    fprintf('%-25s F(%d,%d) = %.3f, p = %.4f\n', 'Area', St.df1_area, St.df_error, St.F_area, St.p_area)
end
if ~isnan(St.F_int)
    fprintf('%-25s F(%d,%d) = %.3f, p = %.4f\n', 'Condition x Area', St.df1_int, St.df_error, St.F_int, St.p_int)
end

St.pvals       = nan(1, nAreas);
St.tstats      = nan(1, nAreas);
St.match_means = nan(1, nAreas);
St.cross_means = nan(1, nAreas);
St.df          = nan(1, nAreas);

for ar = 1:nAreas
    d1    = D1(sessList, ar);
    d2    = D2(sessList, ar);
    valid = ~isnan(d1) & ~isnan(d2);
    if sum(valid) < 2; continue; end

    [~, p, ~, stats]    = ttest(d1(valid), d2(valid));
    St.pvals(ar)        = p;
    St.tstats(ar)       = stats.tstat;
    St.match_means(ar)  = mean(d1(valid));
    St.cross_means(ar)  = mean(d2(valid));
    St.df(ar)           = stats.df;
end

St.pvals_bonf = min(St.pvals * nAreas, 1);

if ~isnan(St.p_int) && St.p_int < 0.05

    fprintf('\n--- Post-hoc: Condition per area (Bonferroni) ---\n')
    fprintf('Interaction significant — testing matched vs cross per area\n\n')
    fprintf('%-8s %12s %12s %10s %8s %10s %10s %8s\n', ...
        'Area','Match mean','Cross mean','t','df','p (raw)','p (Bonf)','sig')
    for ar = 1:nAreas
        if isnan(St.pvals(ar)); continue; end
        if St.pvals_bonf(ar) < 0.001;     sig = '***';
        elseif St.pvals_bonf(ar) < 0.01;  sig = '**';
        elseif St.pvals_bonf(ar) < 0.05;  sig = '*';
        else;                             sig = 'ns';
        end
        fprintf('%-8s %12.4f %12.4f %10.3f %8.0f %10.4f %10.4f %8s\n', ...
            areaLabels{ar}, St.match_means(ar), St.cross_means(ar), ...
            St.tstats(ar), St.df(ar), St.pvals(ar), St.pvals_bonf(ar), sig)
    end

elseif ~isnan(St.p_cond) && St.p_cond < 0.05

    fprintf('\nCondition significant (p=%.4f), interaction not significant (p=%.4f)\n', ...
        St.p_cond, St.p_int)
    fprintf('Effect consistent across areas — no post-hoc needed.\n')
    printUncorrected(St, areaLabels)

else
    fprintf('\nCondition not significant (p=%.4f) — no post-hoc conducted.\n', St.p_cond)
    printUncorrected(St, areaLabels)
end

if isSubset
    fprintf('\n=== Descriptive summary (similar behavior sessions) ===\n')
    fprintf('%-8s %22s %22s %12s\n', 'Area','Matched','Cross','Reduction')
    minValid = 1;
else
    fprintf('\n=== Descriptive summary per area ===\n')
    fprintf('Mean +- SEM across sessions\n\n')
    fprintf('%-8s %22s %22s %12s\n', 'Area','Matched','Cross','Reduction')
    fprintf('%-8s %22s %22s %12s\n', '----','--------------------','--------------------','----------')
    minValid = 2;
end

St.match_desc = nan(1, nAreas);
St.cross_desc = nan(1, nAreas);

for ar = 1:nAreas
    d1    = D1(sessList, ar);
    d2    = D2(sessList, ar);
    valid = ~isnan(d1) & ~isnan(d2);
    if sum(valid) < minValid; continue; end

    m1   = mean(d1(valid));  sem1 = std(d1(valid)) / sqrt(sum(valid));
    m2   = mean(d2(valid));  sem2 = std(d2(valid)) / sqrt(sum(valid));
    red  = (m1 - m2) / m1 * 100;

    St.match_desc(ar) = m1;
    St.cross_desc(ar) = m2;

    fprintf('%-8s %10.4f +- %6.4f %10.4f +- %6.4f %10.1f%%\n', ...
        areaLabels{ar}, m1, sem1, m2, sem2, red)
end

if isSubset
    sfx = '';
else
    sfx = ' (mean +- SEM across areas)';
end
fprintf('\nOverall:\n')
fprintf('  Matched:   %.4f +- %.4f%s\n', ...
    mean(St.match_desc,'omitnan'), std(St.match_desc,'omitnan')/sqrt(sum(~isnan(St.match_desc))), sfx)
fprintf('  Cross:     %.4f +- %.4f%s\n', ...
    mean(St.cross_desc,'omitnan'), std(St.cross_desc,'omitnan')/sqrt(sum(~isnan(St.cross_desc))), sfx)
fprintf('  Reduction: %.1f%%\n', ...
    mean((St.match_desc - St.cross_desc)./St.match_desc*100,'omitnan'))

if isSubset
    fprintf('\nSimilar behavior sessions statistics %s done.\n', effName)
else
    fprintf('\nCross-system readout statistics %s done.\n', effName)
end
end

function printUncorrected(St, areaLabels)
fprintf('\nPer-area paired t-tests (uncorrected, descriptive only):\n')
fprintf('%-8s %12s %12s %10s %8s %10s\n', ...
    'Area','Match mean','Cross mean','t','df','p (raw)')
for ar = 1:numel(St.pvals)
    if isnan(St.pvals(ar)); continue; end
    fprintf('%-8s %12.4f %12.4f %10.3f %8.0f %10.4f\n', ...
        areaLabels{ar}, St.match_means(ar), St.cross_means(ar), ...
        St.tstats(ar), St.df(ar), St.pvals(ar))
end
end

function St = runBehavSimilarityStats(D1, D2, simSess, areaLabels, effName)
nAreas    = size(D1, 2);
nSessions = size(D1, 1);
L = buildLong(D1, D2, 1:nSessions, areaLabels, simSess);

fprintf('\n=== Cross-system readout with Behavioral Similarity %s===\n', effName)
fprintf('Total observations:   %d\n', length(L.dist))
fprintf('Matched observations: %d\n', sum(strcmp(L.cond, 'Matched')))
fprintf('Cross observations:   %d\n', sum(strcmp(L.cond, 'Cross')))
fprintf('Similar sessions:     %d\n', sum(strcmp(L.behav, 'Similar')))
fprintf('Different sessions:   %d\n', sum(strcmp(L.behav, 'Different')))

modelMatrix_bs2 = [...
    1 0 0 0;
    0 1 0 0;
    0 0 1 0;
    0 0 0 1;
    1 1 0 0;
    1 0 1 0];

[St.p_anovan, St.tbl, St.anovaStats] = anovan(L.dist', ...
    {L.cond', L.behav', L.area', L.monk'}, ...
    'model',    modelMatrix_bs2, ...
    'varnames', {'Condition','BehavSimilarity','Area','Monkey'}, ...
    'display',  'off');

tbl = St.tbl;
St.df_error = tbl{end-1, 3};

fprintf('\n--- ANOVAN results ---\n')
for row = 2:size(tbl,1)-1
    tname = strtrim(tbl{row,1});
    F_val = tbl{row,6};
    p_val = tbl{row,7};
    df1   = tbl{row,3};
    if ~isnan(F_val)
        fprintf('%-30s F(%d,%d) = %.3f, p = %.4f\n', tname, df1, St.df_error, F_val, p_val)
    end
end

fprintf('\nPer-area descriptive by behavioral similarity:\n')
bvNames = {'Similar', 'Different'};
for k = 1:2
    bv = bvNames{k};
    fprintf('\n  %s sessions:\n', bv)
    fprintf('  %-8s %12s %12s %12s\n', 'Area', 'Matched', 'Cross', 'Reduction')

    if strcmp(bv, 'Similar')
        sessSet = simSess;
    else
        sessSet = setdiff(1:nSessions, simSess);
    end

    match_means_bv = nan(1, nAreas);
    cross_means_bv = nan(1, nAreas);

    for ar = 1:nAreas
        d1    = D1(sessSet, ar);
        d2    = D2(sessSet, ar);
        valid = ~isnan(d1) & ~isnan(d2);
        if sum(valid) < 1; continue; end

        mm = mean(d1(valid)); mc = mean(d2(valid));
        match_means_bv(ar) = mm;
        cross_means_bv(ar) = mc;
        red = (mm - mc) / mm * 100;
        fprintf('  %-8s %10.4f +- %6.4f %10.4f +- %6.4f %10.1f%%\n', ...
            areaLabels{ar}, mm, std(d1(valid))/sqrt(sum(valid)), ...
            mc, std(d2(valid))/sqrt(sum(valid)), red)
    end

    fprintf('  Overall (mean of area means):\n')
    fprintf('    Matched: %.4f +- %.4f\n', ...
        mean(match_means_bv, 'omitnan'), std(match_means_bv, 'omitnan')/sqrt(sum(~isnan(match_means_bv))))
    fprintf('    Cross:   %.4f +- %.4f\n', ...
        mean(cross_means_bv, 'omitnan'), std(cross_means_bv, 'omitnan')/sqrt(sum(~isnan(cross_means_bv))))

    St.(bv).match_means = match_means_bv;
    St.(bv).cross_means = cross_means_bv;
end

fprintf('\nCross-system readout all sessions behavioral similarity analysis %s done.\n', effName)
end