%% gen_dlp.m - generate a small int8 generic Deep Learning Processor for an ASIC (Croc SoC on Sky130)
% Run inside the dl-matlab container from /home/matlab/work.
outdir = fullfile(pwd, 'dlp');
if ~exist(outdir, 'dir'); mkdir(outdir); end
diary(fullfile(outdir, 'gen_dlp.log'));

hPC = dlhdl.ProcessorConfig;
hPC.TargetPlatform    = 'Generic Deep Learning Processor';
hPC.ProcessorDataType = 'int8';
hPC.UseVendorLibrary  = 'off';
hPC.TargetFrequency   = 40;            % MHz, Sky130 target

% Smallest useful configuration: 4 conv threads, small feature buffers.
hPC.setModuleProperty('conv', 'ConvThreadNumber', 4);
hPC.setModuleProperty('conv', 'InputMemorySize',  [28 28 4]);
hPC.setModuleProperty('conv', 'OutputMemorySize', [28 28 4]);
hPC.setModuleProperty('conv', 'FeatureSizeLimit', 64);
try hPC.setModuleProperty('conv', 'SegmentationBlockGeneration', 'off'); catch e, disp(e.message); end
hPC.setModuleProperty('fc',   'FCThreadNumber', 2);
hPC.setModuleProperty('fc',   'InputMemorySize', 1024);
hPC.setModuleProperty('fc',   'OutputMemorySize', 128);
hPC.setModuleProperty('custom', 'ModuleGeneration', 'off');
disp(hPC);

% Block-RAM estimate (relative size indicator only)
try, estimateResources(hPC), catch e, disp(e.message); end

% Tiny MNIST-style network that fits the buffers above
layers = [
    imageInputLayer([28 28 1], 'Normalization', 'none', 'Name', 'in')
    convolution2dLayer(3, 4, 'Padding', 'same', 'Name', 'conv1')
    reluLayer('Name', 'relu1')
    maxPooling2dLayer(2, 'Stride', 2, 'Name', 'pool1')
    convolution2dLayer(3, 8, 'Padding', 'same', 'Name', 'conv2')
    reluLayer('Name', 'relu2')
    maxPooling2dLayer(2, 'Stride', 2, 'Name', 'pool2')
    fullyConnectedLayer(10, 'Name', 'fc')
    softmaxLayer('Name', 'sm')];
net = dlnetwork(layers);   % random weights are fine for hardware verification
save(fullfile(outdir, 'tinynet.mat'), 'net');
try, estimatePerformance(hPC, net), catch e, disp(e.message); end

% Generate Verilog IP core
dlhdl.buildProcessor(hPC, 'ProjectFolder', fullfile(outdir, 'prj'), ...
    'ProcessorName', 'dlp_croc', 'HDLCoderConfig', {'TargetLanguage', 'Verilog'});
diary off;
