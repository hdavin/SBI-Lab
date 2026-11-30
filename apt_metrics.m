function out=apt_metrics(action,varargin)
% Truth is used in this evaluator, never passed to scope inference.
switch lower(action)
case 'partition'
    truth=varargin{1}(:); prediction=varargin{2}(:);
    n=numel(truth); assert(numel(prediction)==n);
    out=struct('ARI',nan,'NMI',nan,'PairwiseF1',nan);
    if n<2, return; end % No informative partition comparison.
    [~,~,t]=unique(truth); [~,~,p]=unique(prediction);
    C=accumarray([t,p],1); r=sum(C,2); c=sum(C,1);
    choose2=@(x) x.*(x-1)/2;
    a=sum(choose2(C(:))); b=sum(choose2(r)); d=sum(choose2(c)); z=choose2(n);
    den=.5*(b+d)-b*d/z;
    same=all(sum(C>0,1)==1) && all(sum(C>0,2)==1);
    if abs(den)<1e-12, out.ARI=double(same); else, out.ARI=(a-b*d/z)/den; end
    if b+d==0, out.PairwiseF1=1; else, out.PairwiseF1=2*a/(b+d); end
    Q=C/n; R=r/n; P=c/n; nz=Q>0; independent=R*P;
    mi=sum(Q(nz).*log(Q(nz)./independent(nz)));
    ent=-sum(R.*log(R))-sum(P.*log(P));
    if ent<eps, out.NMI=1; else, out.NMI=2*mi/ent; end
case 'binary'
    y=logical(varargin{1}(:)); pred=logical(varargin{2}(:));
    out=struct('TP',sum(y&pred),'FP',sum(~y&pred),'FN',sum(y&~pred),'TN',sum(~y&~pred));
    out.Precision=ratio(out.TP,out.TP+out.FP);
    out.Recall=ratio(out.TP,out.TP+out.FN);
    out.F1=ratio(2*out.TP,2*out.TP+out.FP+out.FN);
case 'risk'
    y=logical(varargin{1}(:)); p=varargin{2}(:); threshold=varargin{3};
    out=apt_metrics('binary',y,p>=threshold);
    out.N=numel(y); out.Positives=sum(y); out.MSE=mean((double(y)-p).^2);
    out.LogLoss=mean(-double(y).*log(max(p,1e-15))-double(~y).*log(max(1-p,1e-15)));
    out.AP=nan;
    if any(y)
        % Group tied scores; arbitrary node ordering must not improve AP.
        [s,order]=sort(p,'descend'); ys=y(order); tp=cumsum(ys);
        ends=[find(diff(s)~=0);numel(s)]; recalls=tp(ends)/sum(y);
        precisions=tp(ends)./ends;
        out.AP=sum(diff([0;recalls]).*precisions);
    end
    out.ECE=0; out.Bins=zeros(10,3); % count, sum probability, sum truth
    bin=min(10,floor(p*10)+1);
    for j=1:10
        chosen=bin==j; count=sum(chosen);
        out.Bins(j,:)=[count,sum(p(chosen)),sum(y(chosen))];
        if count>0, out.ECE=out.ECE+abs(sum(p(chosen))-sum(y(chosen)))/numel(y); end
    end
case 'ratio', out=ratio(varargin{:});
otherwise, error('Unknown metric action.');
end
end

function x=ratio(a,b)
x=nan(size(a+b)); valid=b>0; x(valid)=a(valid)./b(valid);
end

