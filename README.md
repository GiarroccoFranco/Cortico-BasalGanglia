README


# Embodied Reinforcement Learning Analysis Code

## MATLAB requirements and installation

The analysis code was developed in MATLAB R2023b.
The following MATLAB toolboxes are required:

- Statistics and Machine Learning Toolbox
- Parallel Computing Toolbox

No additional installation is required beyond MATLAB and the
listed toolboxes. Downloading the repository and preparing
the files should take less than 5 minutes.

## Overview

This repository contains the MATLAB code used for the analyses
reported in the manuscript "Embodied reinforcement learning
in the primate cortico-basal ganglia system."

The scripts implement the main single-neuron, population-level,
and behavioral analyses, including:

- Regression analyses of neuronal activity.
- Quantification of the fraction of neurons encoding task variables.
- Targeted dimensionality reduction and population geometry.
- Within- and cross-motor-system population readout.
- Within- and cross-motor-system SVM decoding.
- Analysis of eye movements and saccade kinematics.
- Additional control analyses.

The repository includes one example recording session to
demonstrate the single-neuron regression analysis and the
expected data organization.

The population-level and eye-movement analyses require the
complete dataset. Results obtained from the example session
are illustrative and are not intended to reproduce the
full-dataset results reported in the manuscript.

## Repository setup

Download the repository, preserving its directory structure.

Before running the analyses, update the data paths specified
in the scripts to match the local directory. For the example
analysis, select the recording session provided in the repository.

## Main analysis scripts

### RegressionAndValueCoding.m

Performs single-neuron regression analyses of neuronal activity.
The script quantifies the time-resolved fraction of neurons
encoding task variables and compares sustained motor-system-
independent and motor-system-specific value coding.

The following custom functions are required:

- FindDirection.m
- DefineIDs.m
- GetElectrodesLocation_BothMonkeys.m
- CreateDataRegression_2.m

### PopulationGeometry.m

Performs targeted dimensionality reduction and characterizes
the geometry of value representations across motor systems.

The script includes single-session and pseudo-population
angle analyses, comparisons across neuron classes, split-half
and noise-related controls, alternative regression models,
and analyses of behaviorally similar sessions.

### CrossSystemReadout.m

Projects population activity onto value- and choice-coding
dimensions derived from the same or the other motor system.

The script generates state-space trajectories, quantifies
the separation between low- and high-value representations,
and compares within- and cross-motor-system readout for
both saccade and reach trials.

### SVM_WithinAndCrossSystemDecoding.m

Uses support vector machine classifiers to decode stimulus
value within and across motor systems.

The script computes shuffled-label baselines, generates
time-resolved decoding curves, and performs statistical
comparisons across brain areas, monkeys, and behaviorally
similar sessions.

### AnalyisisOfSaccades.m

Analyzes eye movements and saccade kinematics across
recording sessions.

The script quantifies fixation variability, saccade endpoint
variability, amplitude, peak velocity, and latency, including
comparisons between early and late learning trials.

