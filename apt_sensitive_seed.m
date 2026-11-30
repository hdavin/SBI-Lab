function s=apt_sensitive_seed(base,tag)
% Semantic seeds keep datasets/trials stable when experiments are reordered.
s=mod(double(base),2147483647);
for ch=double(char(string(tag))),s=mod(31*s+ch,2147483647);end
s=floor(s);
end
