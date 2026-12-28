# Change Logs

## v0.0.2

 - cell gap is computed in device pixels with cell edges rounded to whole pixels, so every gap has the same width ( before, at some sizes only some cell boundaries got a gap, which looked like thin seams )
 - axis titles default to `caption.padding` 5, so the title no longer touches or overlaps long tick labels ( e.g. dates on the y axis )
 - sample: rainy days raise the level for a few hours instead of the whole day, so the thumbnail no longer shows full-width bright lines

## v0.0.1

 - init release: WebGL heatmap for large grids ( x / y / value ). The whole grid is one float texture and the color scale a 256-entry lookup texture, so zooming and panning only change uniforms. Wheel or pinch to zoom, drag to pan, double click to reset ( `zoom.axis`: both / x / y ); axis ticks follow the visible range
 - color scales from heatmap ( sequential / diverging, linear / log / pow / quantile, classes ), aggregate ( sum / mean / count / min / max ), column / row sorting, color bar, cell gap once cells are large enough
 - `value` takes several fields, switched with a menu above the chart
 - tooltip and outline of the cell under the pointer, click a cell to filter x and y, subset dimming / shrink
 - without WebGL2, falls back to canvas 2D ( one pixel per cell, scaled up, no gap )
 - `palette` declares `inactive` rules for the editor: cells are always colored by value, so the palette has no effect and the editor points to `heat.sequential` / `heat.diverging` instead
