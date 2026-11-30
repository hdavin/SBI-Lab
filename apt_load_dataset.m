function [A,phi,psi,info]=apt_load_dataset(root,name)
% Load raw inputs only, never cached simulation/community results.
folder=fullfile(root,name); [A,info]=loadMainAdjacency(folder,name);
[phi,psi,attributes]=loadMainAttributes(folder,name,size(A,1));
info.Attributes=attributes;
end

function [A,info] = loadMainAdjacency(folder,dataset)
if ~isfolder(folder)
    error('NHCMain:Dataset', ...
        ['Input dataset directory does not exist: %s. ', ...
        'Set rootDirectory to your data root, or select available datasets with cfg.DatasetNames.'],folder);
end
if isempty(dir(fullfile(folder,'*.mat')))
    error('NHCMain:MissingAdjacency', ...
        ['No input MAT files are present directly in %s. ', ...
        'Result subdirectories are not source data. Provide the original %s_A.mat, ', ...
        'set the correct data root, or remove %s from cfg.DatasetNames.'],folder,dataset,dataset);
end
files = {fullfile(folder,[dataset '_A.mat']),fullfile(folder,'A.mat'), ...
    fullfile(folder,[dataset '.mat'])};
selected = ''; variable = '';
for i = 1:numel(files)
    if ~isfile(files{i}), continue; end
    variable = matrixVariable(files{i});
    if ~isempty(variable), selected = files{i}; break; end
end
if isempty(selected)
    listing = dir(fullfile(folder,'*.mat')); candidates = cell(0,2);
    for i = 1:numel(listing)
        name = listing(i).name;
        if ismember(lower(name),lower(string({[dataset '_phi.mat'],[dataset '_psi.mat']}))) ...
                || startsWith(name,{'Proposed_','NecessaryHiddenCore_'},'IgnoreCase',true)
            continue;
        end
        file = fullfile(folder,name); v = matrixVariable(file);
        if ~isempty(v), candidates(end+1,:) = {file,v}; end %#ok<AGROW>
    end
    if size(candidates,1) ~= 1
        error('NHCMain:Adjacency', ...
            'Found %d candidate adjacency files in %s. Provide %s_A.mat with variable A.', ...
            size(candidates,1),folder,dataset);
    end
    selected = candidates{1,1}; variable = candidates{1,2};
end
data = load(selected,variable); A = data.(variable);
validateattributes(A,{'numeric','logical'},{'2d','square','nonempty','real'});
if any(~isfinite(nonzeros(A))), error('NHCMain:Adjacency','A contains NaN or Inf: %s',selected); end
% 与验证函数保持一致：保留全部节点，把非零通信边作为无向边。
A = spones(sparse(double(A))); A = spones(A+A');
A = A-spdiags(diag(A),0,size(A,1),size(A,1));
info = struct('Dataset',dataset,'AdjacencyFile',selected, ...
    'AdjacencyVariable',variable,'NodeCount',size(A,1));
end

function name = matrixVariable(file)
info = whos('-file',file); eligible = false(numel(info),1);
for i = 1:numel(info)
    eligible(i) = numericClass(info(i).class) && numel(info(i).size)==2 ...
        && info(i).size(1)>0 && info(i).size(1)==info(i).size(2);
end
indices = find(eligible); preferred = find(strcmpi({info.name},'A'));
if ~isempty(preferred)
    if numel(preferred) ~= 1 || ~eligible(preferred)
        error('NHCMain:Adjacency','Variable A in %s must be one square numeric matrix.',file);
    end
    indices = preferred;
end
if numel(indices)>1
    error('NHCMain:Adjacency','Multiple square matrices in %s; name the adjacency variable A.',file);
end
name = ''; if ~isempty(indices), name = info(indices).name; end
end

%% 从当前数据集加载属性，不截断、补齐或随机生成属性
function [phi,psi,info] = loadMainAttributes(folder,dataset,N)
phiFile = fullfile(folder,[dataset '_phi.mat']);
psiFile = fullfile(folder,[dataset '_psi.mat']);
[phi,phiVariable] = mainVector(phiFile,'phi',N);
[psi,psiVariable] = mainVector(psiFile,'psi',N);
if any(phi<0), error('NHCMain:Attributes','phi must be nonnegative: %s',phiFile); end
info = struct('PhiFile',phiFile,'PhiVariable',phiVariable, ...
    'PsiFile',psiFile,'PsiVariable',psiVariable);
end

function [value,name] = mainVector(file,preferred,N)
if ~isfile(file), error('NHCMain:Attributes','Attribute file does not exist: %s',file); end
info = whos('-file',file); indices = find(strcmpi({info.name},preferred));
if isempty(indices)
    eligible = false(numel(info),1);
    for i = 1:numel(info)
        eligible(i) = numericClass(info(i).class) && numel(info(i).size)==2 ...
            && any(info(i).size==1) && prod(info(i).size)==N;
    end
    indices = find(eligible);
end
if numel(indices)~=1
    error('NHCMain:Attributes', ...
        'Cannot uniquely identify %s in %s. Save an N-element vector named %s (N=%d).', ...
        preferred,file,preferred,N);
end
name = info(indices).name; loaded = load(file,name); value = loaded.(name);
if ~(isnumeric(value)||islogical(value)) || ~isreal(value) || ~isvector(value) ...
        || numel(value)~=N || any(~isfinite(value(:)))
    error('NHCMain:AttributeSize', ...
        ['%s: A has N=%d nodes, but variable %s in %s has size %s (%d elements). ', ...
        'Provide one finite real value per node in the same node order.'], ...
        preferred,N,name,file,mat2str(size(value)),numel(value));
end
value = double(value(:));
end

function tf = numericClass(name)
tf = ismember(name,{'double','single','logical','uint8','uint16','uint32', ...
    'uint64','int8','int16','int32','int64'});
end

