function export_clustering_heatmap_svg(file,Z,coverage,detection,palette,lowerLimit,font,sizes,titleText)
%EXPORT_CLUSTERING_HEATMAP_SVG Editable vector heatmaps in the reference style.
% Z may be one numeric matrix or a cell array containing four score matrices.
% Values are supplied already multiplied by100; annotations alone are rounded.
% Rectangles/text remain independent SVG objects; no raster images or glyph outlines.
if isnumeric(Z),panels={Z};else,panels=Z;end
assert(iscell(panels)&&ismember(numel(panels),[1 4]), ...
    'APT:EditableSVG','Supply one matrix or four panel matrices.');
validateattributes(palette,{'numeric'},{'2d','nonempty','real','finite','>=',0,'<=',1});
assert(size(palette,2)==3,'APT:EditableSVG','The palette must have three columns.');
validateattributes(lowerLimit,{'numeric'},{'scalar','finite','real','<',100});
coverage=double(coverage(:));detection=double(detection(:));
ny=numel(detection);nx=numel(coverage);
for pi=1:numel(panels)
    validateattributes(panels{pi},{'numeric'},{'2d','nonempty','real'});
    assert(isequal(size(panels{pi}),[ny nx]),'APT:EditableSVG', ...
        'Grid coordinates do not match panel%d.',pi);
end
labels=cellstr(string(titleText));labels=labels(:);
assert(numel(labels)==numel(panels),'APT:EditableSVG','Panel title count differs.');
L=clustering_heatmap_figure_layout(numel(panels),nx,ny);
file=char(string(file));font=char(string(font));
[fid,message]=fopen(file,'w','n','UTF-8');
assert(fid>=0,'APT:EditableSVG','Cannot create SVG: %s',message);
cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'<?xml version="1.0" encoding="UTF-8"?>\n');
fprintf(fid,['<svg xmlns="http://www.w3.org/2000/svg" width="%.8gmm" height="%.8gmm" ' ...
    'viewBox="0 0 %.10g %.10g" version="1.1" shape-rendering="crispEdges">\n'], ...
    L.WidthCm*10,L.HeightCm*10,L.W,L.H);
fprintf(fid,'<title>%s</title>\n',xmlEscape(strjoin(labels,'; ')));
fprintf(fid,['<desc>Editable SVG rectangles and text. IDS detection probability increases upward; ' ...
    'IDS coverage increases rightward. Supplied mean scores are scaled by100. ' ...
    'Cell text has one decimal while fills use full precision. ' ...
    'The horizontal top scale runs from100 at left to the lower bound at right.</desc>\n']);
fprintf(fid,'<rect class="canvas" width="%.10g" height="%.10g" fill="#ffffff"/>\n',L.W,L.H);
fprintf(fid,'<g font-family="%s" fill="#000000">\n',xmlEscape(font));
cellFont=sizes.Cells;if max(nx,ny)>10,cellFont=sizes.DenseCells;end
for pi=1:numel(panels)
    A=panels{pi};r=L.HeatRects(pi,:);
    left=r(1);top=r(2);w=r(3);h=r(4);right=left+w;bottom=top+h;
    cw=w/nx;ch=h/ny;
    fprintf(fid,'<g class="heatmap-panel" data-panel="%d">\n',pi);
    captionOffset=70;if numel(panels)==1,captionOffset=80;end
    writeCaption(left+w/2,bottom+captionOffset,labels{pi});
    for row=1:ny
        y=bottom-row*ch;
        for col=1:nx
            x=left+(col-1)*cw;score=A(row,col);
            if isfinite(score),rgb=scoreColor(score);label=sprintf('%.1f',score);
            else,rgb=[230 230 230];label='–';end
            fprintf(fid,['<rect class="score-cell" data-panel="%d" data-row="%d" data-col="%d" ' ...
                'data-score="%.17g" x="%.10g" y="%.10g" width="%.10g" height="%.10g" ' ...
                'fill="#%02x%02x%02x"/>\n'], ...
                pi,row,col,score,x,y,cw,ch,rgb(1),rgb(2),rgb(3));
            fprintf(fid,['<text class="cell-label" data-row="%d" data-col="%d" ' ...
                'x="%.10g" y="%.10g" dy="0.35em" font-size="%.8g" ' ...
                'font-weight="normal" text-anchor="middle">%s</text>\n'], ...
                row,col,x+cw/2,y+ch/2,cellFont,xmlEscape(label));
        end
    end
    fprintf(fid,['<rect class="heatmap-border" x="%.10g" y="%.10g" width="%.10g" height="%.10g" ' ...
        'fill="none" stroke="#333333" stroke-width="0.65"/>\n'],left,top,w,h);
    for col=displayTicks(nx)
        x=left+(col-.5)*cw;
        writeLine(x,bottom,x,bottom+4);
        writeText(x,bottom+19,sprintf('%g',coverage(col)),sizes.Ticks,'middle','normal');
    end
    for row=displayTicks(ny)
        y=bottom-(row-.5)*ch;
        writeLine(left-4,y,left,y);
        writeText(left-8,y+.35*sizes.Ticks,sprintf('%g',detection(row)),sizes.Ticks,'end','normal');
    end
    writeText(left+w/2,bottom+38,'IDS coverage rate',sizes.Labels,'middle','normal');
    writeRotatedText(left-49,top+h/2,'IDS detection probability',sizes.Labels);
    fprintf(fid,'</g>\n');
end
% One vector strip at the top: descending scores from left to right.
b=L.BarRect;barX=b(1);barY=b(2);barW=b(3);barH=b(4);ncolors=size(palette,1);
fprintf(fid,'<g class="horizontal-colorbar">\n');
for k=1:ncolors
    rgb=round(255*palette(k,:));
    fprintf(fid,'<rect x="%.10g" y="%.10g" width="%.10g" height="%.10g" fill="#%02x%02x%02x"/>\n', ...
        barX+barW*(1-k/ncolors),barY,barW/ncolors,barH,rgb(1),rgb(2),rgb(3));
end
fprintf(fid,['<rect x="%.10g" y="%.10g" width="%.10g" height="%.10g" ' ...
    'fill="none" stroke="#333333" stroke-width="0.65"/>\n'],barX,barY,barW,barH);
for value=unique([lowerLimit,0:20:100])
    x=barX+barW*(100-value)/(100-lowerLimit);
    writeLine(x,barY-3,x,barY);
    writeText(x,barY-6,sprintf('%g',value),sizes.Ticks,'middle','normal');
end
fprintf(fid,'</g>\n</g>\n</svg>\n');
[writeMessage,writeError]=ferror(fid);
assert(writeError==0,'APT:EditableSVG','Error writing SVG output: %s',writeMessage);

    function rgb=scoreColor(value)
        index=fix((value-lowerLimit)/(100-lowerLimit)*size(palette,1))+1;
        index=max(1,min(size(palette,1),index));
        rgb=round(255*palette(index,:));
    end
    function writeCaption(x,y,label)
        markup=xmlEscape(label);
        subSize=.72*sizes.Title;
        subAcc=sprintf('<tspan baseline-shift="sub" font-size="%.8g">acc</tspan>',subSize);
        subOne=sprintf('<tspan baseline-shift="sub" font-size="%.8g">1</tspan>',subSize);
        markup=strrep(markup,'K_{\mathrm{acc}}',['K',subAcc]);
        markup=strrep(markup,'K_{acc}',['K',subAcc]);
        markup=strrep(markup,'K_acc',['K',subAcc]);
        markup=strrep(markup,'F_{1}',['F',subOne]);
        markup=strrep(markup,'F_1',['F',subOne]);
        fprintf(fid,['<text class="panel-title" x="%.10g" y="%.10g" font-size="%.8g" ' ...
            'font-weight="bold" text-anchor="middle">%s</text>\n'],x,y,sizes.Title,markup);
    end
    function writeText(x,y,label,fontSize,anchor,weight)
        fprintf(fid,['<text x="%.10g" y="%.10g" font-size="%.8g" ' ...
            'font-weight="%s" text-anchor="%s">%s</text>\n'], ...
            x,y,fontSize,weight,anchor,xmlEscape(label));
    end
    function writeRotatedText(x,y,label,fontSize)
        fprintf(fid,['<text x="%.10g" y="%.10g" font-size="%.8g" text-anchor="middle" ' ...
            'transform="rotate(-90 %.10g %.10g)">%s</text>\n'], ...
            x,y,fontSize,x,y,xmlEscape(label));
    end
    function writeLine(x1,y1,x2,y2)
        fprintf(fid,'<line x1="%.10g" y1="%.10g" x2="%.10g" y2="%.10g" stroke="#333333" stroke-width="0.65"/>\n', ...
            x1,y1,x2,y2);
    end
end

function values=displayTicks(n)
if n<=10,values=1:n;else,values=unique([1:2:n,n]);end
end

function text=xmlEscape(text)
text=char(string(text));
text=strrep(text,'&','&amp;');text=strrep(text,'<','&lt;');
text=strrep(text,'>','&gt;');text=strrep(text,'"','&quot;');text=strrep(text,'''','&apos;');
end
