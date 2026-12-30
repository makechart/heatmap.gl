module.exports =
  pkg:
    name: '@makechart/heatmap.gl', version: '0.0.1'
    extend: {name: "@makechart/base", version: "^0.2.2", path: "lite/index.html"}
    dependencies: []
    i18n:
      "zh-TW":
        "count": "筆數"
        "date": "日期"
        "time": "時間"
        "level": "音量"
        "events": "事件數"
        "zoom": "滾輪縮放、拖拉平移、雙擊還原"
  init: ({root, context, t, pubsub}) ->
    pubsub.fire \init, mod: mod {context, t}

svgns = "http://www.w3.org/2000/svg"
mk = (p, tag, cls) ->
  n = document.createElementNS svgns, tag
  if cls => n.setAttribute \class, cls
  p.appendChild n
  n

palettes =
  sequential: {name: "magma", colors: <[#000004 #3b0f70 #8c2981 #de4968 #fe9f6d #fcfdbf]>}
  diverging: {name: "rdbu", colors: <[#2166ac #67a9cf #f7f7f7 #ef8a62 #b2182b]>}

# 給編輯器看的: 格子一律依數值上色, 頂層 palette 沒有作用, 顏色由 heat 的色票決定
pal-inactive = <[diverging sequential]>.map (hm) ->
  when: if hm == \diverging => {cfg: {'heat.mode': \diverging}} else {}
  use: "heat.#hm"
  reason:
    en: "cells are colored by value, so their colors come from heat / #hm; this palette has no effect"
    "zh-TW": "依數值上色，顏色由 heat 的 #hm 色票決定；這組色盤沒有作用"

# ---------------------------------------------------------------- 顏色 ( 與 heatmap 相同 )
to-rgb = (c, ldcolor) ->
  c = c.value or c
  if typeof(c) == \string and m = /^#([0-9a-f]{3}|[0-9a-f]{6})$/i.exec c.trim! =>
    h = m.1
    if h.length == 3 => h = h.split('').map(-> it + it).join('')
    return [0 1 2].map (i) -> parseInt h.substr(i * 2, 2), 16
  try
    o = ldcolor.rgb c
    return [o.r, o.g, o.b].map -> Math.round it
  catch e
    return [128, 128, 128]
# 顏色 -> [r,g,b,a] ( 0 ~ 255 ), transparent 的 a 是 0
to-rgba = (c, ldcolor) ->
  if !c or c == \transparent => return [0 0 0 0]
  try
    o = ldcolor.rgb c
    return [o.r, o.g, o.b].map(-> Math.round it) ++ [Math.round(255 * (if o.a? => o.a else 1))]
  catch e
  to-rgb(c, ldcolor) ++ [255]
rgb-str = (c) -> "rgb(#{c.map(-> Math.round(it) >? 0 <? 255).join(',')})"
ramp = (cs) -> (t) ->
  if !(cs and cs.length) => return [200, 200, 200]
  if cs.length == 1 => return cs.0
  t = (if isNaN(t) => 0 else t) >? 0 <? 1
  x = t * (cs.length - 1)
  i = Math.floor(x) <? (cs.length - 2)
  f = x - i
  [0 1 2].map (k) -> cs[i][k] + (cs[i + 1][k] - cs[i][k]) * f

# 分位數: 值 -> 名次 ( 0 ~ 1, 相鄰兩值之間線性內插, 相同的值取中間 ), 與反函式. vs 已排序
rank = (vs) -> (x) ->
  n = vs.length
  if n < 2 => return 0.5
  if x <= vs.0 => return 0
  if x >= vs[n - 1] => return 1
  [lo, hi] = [0, n - 1]
  while hi - lo > 1
    m = (lo + hi) .>>. 1
    if vs[m] <= x => lo = m else hi = m
  a = lo
  while a > 0 and vs[a - 1] == vs[lo] => a--
  b = lo
  while b < n - 1 and vs[b + 1] == vs[lo] => b++
  i = if vs[lo] == x => (a + b) / 2 else lo + (x - vs[lo]) / ((vs[lo + 1] - vs[lo]) or 1)
  i / (n - 1)
unrank = (vs) -> (t) ->
  n = vs.length
  if !n => return 0
  if n == 1 => return vs.0
  x = (t >? 0 <? 1) * (n - 1)
  i = Math.floor(x) <? (n - 2) >? 0
  vs[i] + (vs[i + 1] - vs[i]) * (x - i)

# 數值 ( 已排序, 可以是 typed array ) -> {t: 值 -> 0 ~ 1, color: 0 ~ 1 -> [r,g,b], ...}. 雙極時中點在 0.5
heat = (vs, c, ldcolor) ->
  if !vs.length => return null
  e = c.exponent or 0.5
  tf = switch c.scale
  | \log => (x) -> (if x < 0 => -1 else 1) * Math.log10(1 + Math.abs(x))
  | \pow => (x) -> (if x < 0 => -Math.pow(-x, e) else Math.pow(x, e))
  | \quantile => rank vs
  | otherwise => (x) -> x
  [lo, hi] = [vs.0, vs[vs.length - 1]]
  div = c.mode == \diverging
  cc = c.center or {}
  center = if !div => null
  else if cc.mode == \manual => (cc.value or 0)
  else if cc.mode == \mean => vs.reduce(((a, b) -> a + b), 0) / vs.length
  else
    m = vs.length / 2
    if vs.length % 2 => vs[Math.floor m] else (vs[m - 1] + vs[m]) / 2
  if div and c.symmetric != false =>
    r = Math.max(Math.abs(tf(hi) - tf(center)), Math.abs(tf(center) - tf(lo)))
    [tlo, thi] = [tf(center) - r, tf(center) + r]
  else [tlo, thi] = [tf(lo), tf(hi)]
  tc = if div => tf(center) else null
  steps = Math.round(c.steps or 0)
  t = (v) ->
    x = tf v
    r = if !div => (if thi == tlo => 0.5 else (x - tlo) / (thi - tlo))
    else if x < tc => 0.5 * (x - tlo) / ((tc - tlo) or 1)
    else 0.5 + 0.5 * (x - tc) / ((thi - tc) or 1)
    r = r >? 0 <? 1
    if steps > 1 => r = Math.min(steps - 1, Math.floor(r * steps)) / (steps - 1)
    r
  pal = if div => c.diverging else c.sequential
  cs = ((pal and pal.colors and pal.colors.length and pal.colors) or palettes[if div => \diverging else \sequential].colors)
    .map -> to-rgb it, ldcolor
  inv = switch c.scale
  | \log => (x) -> (if x < 0 => -1 else 1) * (Math.pow(10, Math.abs(x)) - 1)
  | \pow => (x) -> (if x < 0 => -1 else 1) * Math.pow(Math.abs(x), 1 / e)
  | \quantile => unrank vs
  | otherwise => (x) -> x
  {t, color: ramp(cs), div, inv, tlo, thi, tc, steps}

# 類別的比較: 都是數字時照數字, 否則照字串
cmp-name = (a, b) ->
  [na, nb] = [+a, +b]
  if "#a" != '' and "#b" != '' and !isNaN(na) and !isNaN(nb) => return na - nb
  "#a".localeCompare "#b"

# 數值: 數字照用, 字串去掉千分位逗號; 讀不出來是 NaN
num = (v) ->
  if typeof(v) == \number => return v
  if !(v?) => return NaN
  s = "#v".replace(/,/g, '').trim!
  if s == '' => NaN else +s

# 固定種子的亂數 ( mulberry32 ), 範例資料每次都一樣
rand = (seed) -> ->
  seed := (seed + 0x6D2B79F5) .|. 0
  t = seed
  t = Math.imul(t .^. (t .>>>. 15), t .|. 1)
  t = t .^. (t + Math.imul(t .^. (t .>>>. 7), t .|. 61))
  ((t .^. (t .>>>. 14)) .>>>. 0) / 4294967296

# ---------------------------------------------------------------- WebGL
#
# 整張格網是一張貼圖: 每格一個 texel ( R32F, 色階上的位置 0 ~ 1, 沒資料是 -1 ), 另一張 R8 是每格的不透明度
# ( 篩選 / 子集 ). 色階是 256 格的色票貼圖, fragment shader 查表. 縮放平移只改 uniform.
# 格數可能超過貼圖的邊長上限, 所以格子依序 ( 列優先 ) 攤平再折成寬 TW 的貼圖.
VS = '''#version 300 es
in vec2 p;
out vec2 uv;
void main() { uv = p * 0.5 + 0.5; gl_Position = vec4(p, 0.0, 1.0); }
'''
FS = '''#version 300 es
precision highp float;
precision highp int;
uniform sampler2D tv;
uniform sampler2D ta;
uniform sampler2D lut;
uniform vec4 win;
uniform ivec2 n;
uniform int tw;
uniform vec2 size;
uniform float gap;
uniform vec4 empty;
in vec2 uv;
out vec4 o;
void main() {
  // 以裝置像素計算 ( 左上為原點 ), 格子邊界取整到像素, 間距才會每格一樣寬, 不會有的有縫有的沒有
  vec2 pix = vec2(gl_FragCoord.x - 0.5, size.y - gl_FragCoord.y - 0.5);
  vec2 cpx = size / (win.zw - win.xy);
  vec2 q = win.xy + (pix + 0.5) / cpx;
  if(q.x < 0.0 || q.y < 0.0 || q.x >= float(n.x) || q.y >= float(n.y)) { o = vec4(0.0); return; }
  ivec2 c = ivec2(floor(q));
  if(gap > 0.0) {
    vec2 e0 = floor((vec2(c) - win.xy) * cpx + 0.5);
    vec2 e1 = floor((vec2(c) + 1.0 - win.xy) * cpx + 0.5);
    float gw = max(1.0, floor(gap + 0.5));
    float h0 = floor(gw * 0.5);
    float h1 = gw - h0;
    bool gx = cpx.x >= gap * 4.0 && (pix.x < e0.x + h0 || pix.x >= e1.x - h1);
    bool gy = cpx.y >= gap * 4.0 && (pix.y < e0.y + h0 || pix.y >= e1.y - h1);
    if(gx || gy) { o = vec4(0.0); return; }
  }
  int i = c.y * n.x + c.x;
  ivec2 p = ivec2(i % tw, i / tw);
  float t = texelFetch(tv, p, 0).r;
  float a = texelFetch(ta, p, 0).r;
  vec4 col = t < 0.0 ? empty : vec4(texelFetch(lut, ivec2(int(t * 255.0 + 0.5), 0), 0).rgb, 1.0);
  col.a *= a;
  o = vec4(col.rgb * col.a, col.a);
}
'''

gl-new = (canvas) ->
  gl = canvas.getContext \webgl2, {antialias: false, alpha: true, premultipliedAlpha: true, preserveDrawingBuffer: true}
  if !gl => return null
  sh = (type, src) ->
    s = gl.createShader type
    gl.shaderSource s, src
    gl.compileShader s
    if !gl.getShaderParameter(s, gl.COMPILE_STATUS) => throw new Error(gl.getShaderInfoLog s)
    s
  try
    prog = gl.createProgram!
    gl.attachShader prog, sh(gl.VERTEX_SHADER, VS)
    gl.attachShader prog, sh(gl.FRAGMENT_SHADER, FS)
    gl.linkProgram prog
    if !gl.getProgramParameter(prog, gl.LINK_STATUS) => throw new Error(gl.getProgramInfoLog prog)
  catch e
    console.warn "[heatmap.gl] shader:", e
    return null
  vao = gl.createVertexArray!
  gl.bindVertexArray vao
  buf = gl.createBuffer!
  gl.bindBuffer gl.ARRAY_BUFFER, buf
  gl.bufferData gl.ARRAY_BUFFER, new Float32Array([-1 -1 1 -1 -1 1 1 1]), gl.STATIC_DRAW
  loc = gl.getAttribLocation prog, \p
  gl.enableVertexAttribArray loc
  gl.vertexAttribPointer loc, 2, gl.FLOAT, false, 0, 0
  tex = ->
    t = gl.createTexture!
    gl.bindTexture gl.TEXTURE_2D, t
    for k in <[TEXTURE_MIN_FILTER TEXTURE_MAG_FILTER]> => gl.texParameteri gl.TEXTURE_2D, gl[k], gl.NEAREST
    for k in <[TEXTURE_WRAP_S TEXTURE_WRAP_T]> => gl.texParameteri gl.TEXTURE_2D, gl[k], gl.CLAMP_TO_EDGE
    t
  u = {}
  for k in <[tv ta lut win n tw size gap empty]> => u[k] = gl.getUniformLocation prog, k
  {gl, prog, vao, u, tv: tex!, ta: tex!, lut: tex!, max: gl.getParameter(gl.MAX_TEXTURE_SIZE)}

# 一維的格子資料折成 tw x th 的貼圖 ( 後面補 0 )
fold = (arr, n, max) ->
  tw = Math.max(1, Math.min(n, max))
  th = Math.max(1, Math.ceil(n / tw))
  if tw * th == arr.length => return {data: arr, tw, th}
  ret = new arr.constructor(tw * th)
  ret.set arr
  {data: ret, tw, th}

mod = ({context, t}) ->
  {chart, ldcolor} = context
  {format} = chart.utils

  # 一年的聲景: 每天 ( 列 ) x 每 10 分鐘 ( 欄 ) 的音量, 共 52,560 格. 清晨鳥叫、傍晚蟲鳴, 夏天比較吵
  sample: ->
    r = rand 11
    raw = []
    d0 = Date.UTC(2025, 0, 1)
    pad = -> if it < 10 => "0#it" else "#it"
    for d from 0 til 365
      day = new Date(d0 + d * 86400000)
      date = "#{day.getUTCFullYear!}-#{pad day.getUTCMonth! + 1}-#{pad day.getUTCDate!}"
      season = 0.5 + 0.5 * Math.sin((d - 100) / 365 * 2 * Math.PI)
      # 下雨只持續幾個小時 ( 整天都加的話, 縮小看會變成一條條橫切整張圖的亮線 )
      rain = r! < 0.12
      rs = 2 + r! * 18
      rd = 1.5 + r! * 3
      for m from 0 til 144
        h = m / 6
        dawn = Math.exp(-Math.pow((h - 5.5 + season) / 0.8, 2))
        dusk = Math.exp(-Math.pow((h - 19) / 1.5, 2)) * season
        night = if h > 20 or h < 4 => 0.35 * season else 0
        v = 30 + 25 * dawn + 18 * dusk + 12 * night + 6 * r! + (if rain => (14 + 4 * r!) * Math.exp(-Math.pow((h - rs) / rd, 2)) else 0)
        o = {}
        o[t \date] = date
        o[t \time] = "#{pad Math.floor(h)}:#{pad (m % 6) * 10}"
        o[t \level] = Math.round(v * 10) / 10
        raw.push o
    raw: raw
    binding:
      x: {key: t(\time)}
      y: {key: t(\date)}
      value: [{key: t(\level), unit: \dB}]

  # 樣式預設集: 網站先把設定重設成預設值, 再深度合併 config. 所以只寫跟預設不同的部分
  styles:
    * id: \default, name: {en: "Default", "zh-TW": "預設"}, config: {}
    # 依名次分成 7 級, 偏斜的資料也分得開
    * id: \classes, name: {en: "Classes", "zh-TW": "分級"}
      config: heat: {scale: \quantile, steps: 7}
    # 雙極色階, 以中位數為中點
    * id: \diverging, name: {en: "Diverging", "zh-TW": "雙極"}
      config: heat: {mode: \diverging}
  config: ((c) ->
    for k in <[xaxis yaxis]>
      c[k].baseline.show.default = false
      c[k].tick.inner.default = 3
      # axis 算寬度時標題和刻度幾乎貼在一起 ( 日期這類長標籤看得出重疊 ), 這裡多留一點
      c[k].caption.padding.default = 5
    c
  ) chart.utils.config.from({
    preset: \default
    tip: \tip
    xaxis: \axis
    yaxis: \axis
  }) <<< {
    palette: {} <<< chart.utils.config.preset.default.palette <<< {inactive: pal-inactive}
    aggregate: type: \choice, values: <[sum mean count min max]>, default: \sum, desc: {en: "how several rows in the same cell are combined; without a value field, cells count rows", "zh-TW": "同一格有好幾列時如何合併；沒有綁數值時，格子的值是列數"}
    heat:
      mode: type: \choice, values: <[sequential diverging]>, default: \sequential, desc: {en: "sequential: one ramp from low to high; diverging: two colors on either side of a center value", "zh-TW": "sequential：由低到高一條色階；diverging：以中點分成兩側，各用一種顏色"}
      scale: type: \choice, values: <[linear log pow quantile]>, default: \linear, desc: {en: "how values map to colors; quantile uses ranks, so skewed data still spreads over the whole ramp", "zh-TW": "數值對應到顏色的方式；quantile 依名次，偏斜的資料也會用到整條色階"}
      exponent: type: \number, default: 0.5, min: 0.1, max: 5, step: 0.1, desc: {en: "exponent of the pow scale", "zh-TW": "pow 色階的指數"}
      center:
        mode: type: \choice, values: <[median mean manual]>, default: \median, desc: {en: "center of the diverging colors: the median, the mean, or the value below ( manual )", "zh-TW": "雙極色階的中點：中位數、平均，或用下面指定的值 ( manual )"}
        value: type: \number, default: 0, desc: {en: "center value when the center mode is manual", "zh-TW": "中點設為 manual 時的中點數值"}
      symmetric: type: \boolean, default: true, desc: {en: "use the same distance on both sides of the center, so equal shades mean equally far from it", "zh-TW": "中點兩側用相同的距離，同樣深的顏色代表離中點一樣遠"}
      steps: type: \number, default: 0, min: 0, max: 12, step: 1, desc: {en: "number of color classes; 0 keeps the colors continuous", "zh-TW": "色階分成幾級；0 表示連續"}
      sequential: type: \palette, default: palettes.sequential, desc: {en: "colors used in sequential mode", "zh-TW": "sequential 模式用的色票"}
      diverging: type: \palette, default: palettes.diverging, desc: {en: "colors used in diverging mode", "zh-TW": "diverging 模式用的色票"}
      empty: type: \color, default: \#eeeeee, desc: {en: "color of cells without data; transparent leaves them blank", "zh-TW": "沒有資料的格子的顏色；transparent 表示留白"}
    cell:
      gap: type: \number, default: 1, min: 0, max: 20, step: 0.5, desc: {en: "space between cells ( px ), only drawn once cells are at least 4 times as large", "zh-TW": "格子之間的間距 ( px )；格子放大到間距的 4 倍以上才畫"}
    zoom:
      enabled: type: \boolean, default: true, desc: {en: "wheel or pinch to zoom, drag to pan, double click to reset", "zh-TW": "滾輪或雙指縮放、拖拉平移、雙擊還原"}
      axis: type: \choice, values: <[both x y]>, default: \both, desc: {en: "which axes zoom", "zh-TW": "縮放哪個方向"}
      overview: type: \boolean, default: true, desc: {en: "once zoomed in, show the whole grid in the lower right corner with the visible part framed; click or drag it to move around", "zh-TW": "放大後在右下角顯示全圖，框出目前看得到的範圍；點或拖拉可以移動"}
    sort:
      x:
        by: type: \choice, values: <[data name value]>, default: \data, desc: {en: "order of the columns: data keeps the order they first appear, name sorts by name, value by the column total", "zh-TW": "欄的順序：data 照資料中出現的順序，name 依名稱，value 依整欄的總和"}
        dir: type: \choice, values: <[asc desc]>, default: \asc
      y:
        by: type: \choice, values: <[data name value]>, default: \data, desc: {en: "order of the rows: data keeps the order they first appear ( top first ), name sorts by name, value by the row total", "zh-TW": "列的順序：data 照資料中出現的順序 ( 由上而下 )，name 依名稱，value 依整列的總和"}
        dir: type: \choice, values: <[asc desc]>, default: \asc
    legend:
      enabled: type: \boolean, default: true, desc: {en: "show the color scale", "zh-TW": "顯示色條"}
      position: type: \choice, values: <[right bottom]>, default: \right
      format: type: \format, default: \.3s, desc: {en: "number format of the color scale labels", "zh-TW": "色條刻度的數值格式"}
  }
  tabinfo: chart.utils.config.tabinfo({tip: \tip, xaxis: \axis, yaxis: \axis}) <<<
    heat: desc: {en: "the color scale that turns values into cell colors", "zh-TW": "把數值轉成格子顏色的色階"}
    "heat/center": desc: {en: "the center value of the diverging color scale", "zh-TW": "雙極 ( diverging ) 色階的中點"}
    cell: desc: {en: "spacing of the cells", "zh-TW": "格子的間距"}
    zoom: desc: {en: "zooming and panning the grid", "zh-TW": "格網的縮放與平移"}
    sort: desc: {en: "the order of the columns and rows", "zh-TW": "欄與列的順序"}
    "sort/x": desc: {en: "the order of the columns", "zh-TW": "欄的順序"}
    "sort/y": desc: {en: "the order of the rows", "zh-TW": "列的順序"}
    legend: desc: {en: "the color scale", "zh-TW": "色條"}
  dimension:
    x: {type: \NCO, name: "column", priority: 1}
    y: {type: \NCO, name: "row", priority: 2}
    # 可以綁好幾個欄位, 圖上方的選單切換
    value: {type: \R, name: "value", priority: 3, multiple: true}

  init: ->
    @g = Object.fromEntries <[view xaxis yaxis scale]>.map ~> [it, @layout.get-group it]
    @canvas = @root.querySelector \canvas.heatmap-gl
    @select = @root.querySelector \select.heatmap-gl-field
    @select.addEventListener \change, ~>
      @_field = +@select.value
      @resize!
      @render!
    @ov = @root.querySelector \canvas.heatmap-gl-overview
    @gl = try gl-new @canvas catch e => null
    if !@gl => @ctx2d = @canvas.getContext \2d
    @win = null
    # 收滑鼠事件的透明框 ( canvas 在 svg 底下 ), 與滑鼠所在的格子的外框
    @g.hit = mk @g.view, \rect
    @g.hit.setAttribute \fill, \transparent
    # 外框: 黑底白線, 深色淺色的格子上都看得到
    @g.hover = mk @g.view, \g
    @g.hover.style.pointerEvents = \none
    @g.hover.style.display = \none
    for [c, w] in [[\#000, 3], [\#fff, 1.5]]
      n = mk @g.hover, \rect
      for k, v of {fill: \none, stroke: c, "stroke-width": w} => n.setAttribute k, v
    @xaxis = new chart.utils.axis layout: @layout, name: \xaxis, direction: \bottom
    @yaxis = new chart.utils.axis layout: @layout, name: \yaxis, direction: \left
    for a in [@xaxis, @yaxis] => a.scale (-> it)
    @tip = new chart.utils.tip {
      root: @root
      accessor: ({evt}) ~>
        d = if @_drag or @_ovdrag or evt.target == @ov => null else @local.at evt
        @local.hover d
        if !d => return null
        f = format.from(@cfg.tip.format or '.3s')
        b = @local.fields![@_fi or 0]
        name = if b => (b.name or b.key) else t(\count)
        v = if isFinite(d.v) => "#{f d.v}#{(b or {}).unit or ''}" else '-'
        {group: "#{d.y}", name: "#{d.x}", value: v, value-alt: (if d.n > 1 and b => "#{name} ( #{t \count}: #{d.n} )" else name)}
      range: ~> @layout.get-node \view .getBoundingClientRect!
    }
    hit = @g.hit
    pos = (evt) ~>
      r = @layout.get-node(\view).getBoundingClientRect!
      [evt.clientX - r.left, evt.clientY - r.top, r.width, r.height]
    hit.addEventListener \pointerleave, ~> @local.hover null
    hit.addEventListener \pointerdown, (evt) ~>
      if evt.button != 0 => return
      @_drag = {start: [evt.clientX, evt.clientY], win: @win.slice!, moved: false}
      try hit.setPointerCapture evt.pointerId
    hit.addEventListener \pointermove, (evt) ~>
      if !(d = @_drag) => return
      dx = evt.clientX - d.start.0
      dy = evt.clientY - d.start.1
      if Math.abs(dx) + Math.abs(dy) > 3 => d.moved = true
      if !(d.moved and @cfg.zoom.enabled) => return
      [_, _, w, h] = pos evt
      [x0, y0, x1, y1] = d.win
      ax = @cfg.zoom.axis
      sx = if ax == \y => 0 else -dx / w * (x1 - x0)
      sy = if ax == \x => 0 else -dy / h * (y1 - y0)
      @local.set-win [x0 + sx, y0 + sy, x1 + sx, y1 + sy]
    hit.addEventListener \pointerup, (evt) ~>
      d = @_drag
      @_drag = null
      if d and !d.moved and (c = @local.at evt) => @local.click c
    hit.addEventListener \dblclick, ~>
      if @cfg.zoom.enabled => @local.set-win null
    hit.addEventListener \wheel, ((evt) ~>
      if !(@cfg.zoom.enabled and @win) => return
      evt.preventDefault!
      [px, py, w, h] = pos evt
      # 觸控板的雙指縮放是 ctrl + wheel, 一次的量小很多
      k = Math.exp(evt.deltaY * (if evt.ctrlKey => 0.01 else 0.002))
      [x0, y0, x1, y1] = @win
      ax = @cfg.zoom.axis
      [kx, ky] = [(if ax == \y => 1 else k), (if ax == \x => 1 else k)]
      cx = x0 + px / w * (x1 - x0)
      cy = y0 + py / h * (y1 - y0)
      @local.set-win [cx - (cx - x0) * kx, cy - (cy - y0) * ky, cx + (x1 - cx) * kx, cy + (y1 - cy) * ky]
    ), {passive: false}

    # 小地圖: 按在框內就拖著框走 ( 保持按下的位置 ), 按在框外先把框移到那裡
    ovpos = (evt) ~>
      r = @ov.getBoundingClientRect!
      [(evt.clientX - r.left) / r.width * @xs.length, (evt.clientY - r.top) / r.height * @ys.length]
    ovmove = (evt) ~>
      [px, py] = ovpos evt
      [ox, oy] = @_ovdrag
      [x0, y0, x1, y1] = @win
      [hw, hh] = [(x1 - x0) / 2, (y1 - y0) / 2]
      [cx, cy] = [px - ox, py - oy]
      @local.set-win [cx - hw, cy - hh, cx + hw, cy + hh]
    @ov.addEventListener \pointerdown, (evt) ~>
      if evt.button != 0 or !@win => return
      evt.preventDefault!
      evt.stopPropagation!
      [px, py] = ovpos evt
      [x0, y0, x1, y1] = @win
      inside = px >= x0 and px <= x1 and py >= y0 and py <= y1
      @_ovdrag = if inside => [px - (x0 + x1) / 2, py - (y0 + y1) / 2] else [0, 0]
      try @ov.setPointerCapture evt.pointerId
      ovmove evt
    @ov.addEventListener \pointermove, (evt) ~> if @_ovdrag => ovmove evt
    for e in <[pointerup pointercancel]> => @ov.addEventListener e, ~> @_ovdrag = null
    @ov.addEventListener \dblclick, (evt) ~>
      evt.stopPropagation!
      @local.set-win null

  destroy: ->
    @tip.destroy!
    if @_raf => cancelAnimationFrame @_raf
    if @gl and (ext = @gl.gl.getExtension \WEBGL_lose_context) => ext.loseContext!

  filter-dims: -> <[x y]>.filter ~> @binding[it]
  interactions: -> click: @filter-dims!
  filter: (filters, internal) ->

  # 核心不必替每列建物件 ( @data 留空, @plotdb/chart >= 3.22.0; 舊版核心忽略這個欄位, 照樣能畫 )
  parse-rows: false
  # 不走 @data: 幾十萬列的物件太慢. 直接從 raw 依 binding 讀成 typed array
  parse: ->
    fs = @local.fields!
    read = (rows, xi, yi, add) ~>
      bx = @binding.x
      bv = @binding.y
      n = rows.length
      rx = new Int32Array n
      ry = new Int32Array n
      rv = fs.map -> new Float64Array n
      j = 0
      for r in rows
        x = r[bx.key]
        y = r[bv.key]
        if !(x?) or x == '' or !(y?) or y == '' => continue
        [x, y] = ["#x", "#y"]
        a = xi.get x
        if !(a?) =>
          if !add => continue
          xi.set x, (a = xi.size)
        b = yi.get y
        if !(b?) =>
          if !add => continue
          yi.set y, (b = yi.size)
        rx[j] = a
        ry[j] = b
        for f, k in fs => rv[k][j] = num r[f.key]
        j++
      {n: j, rx, ry, rv}
    @xi = new Map!
    @yi = new Map!
    if !(@binding.x and @binding.y) =>
      @rows = {n: 0, rx: [], ry: [], rv: []}
      @xs = []
      @ys = []
      @sub = null
      return
    @rows = read (@raw or []), @xi, @yi, true
    @xs = Array.from @xi.keys!
    @ys = Array.from @yi.keys!
    @sub = if @_subset => read @_subset, @xi, @yi, false else null

  bind: ->

  resize: ->
    cfg = @cfg
    @root.querySelector('.pdl-layout').classList.toggle \legend-bottom, (cfg.legend.position == \bottom)
    @tip.toggle(if cfg.tip.enabled? => cfg.tip.enabled else true)
    # 數值欄位的選單
    fs = @local.fields!
    @_fi = if fs.length => ((@_field or 0) <? (fs.length - 1)) else 0
    @layout.get-node(\fields).style.display = if fs.length > 1 => '' else \none
    @select.style.display = if fs.length > 1 => '' else \none
    if fs.length > 1 =>
      @select.textContent = ''
      for f, i in fs
        o = document.createElement \option
        o.value = i
        o.textContent = f.name or f.key
        @select.appendChild o
      @select.value = @_fi
    [nx, ny] = [@xs.length, @ys.length]
    how = if fs.length => (cfg.aggregate or \sum) else \count
    # 依欄、列的原始編號合併
    agg = (rows) ~>
      sum = new Float64Array(nx * ny)
      cnt = new Uint32Array(nx * ny)
      vs = rows.rv[@_fi]
      if how in <[min max]> => sum.fill NaN
      for i from 0 til rows.n
        k = rows.ry[i] * nx + rows.rx[i]
        if how == \count => cnt[k]++; continue
        v = vs[i]
        if !isFinite(v) => continue
        cnt[k]++
        if how == \min => (if !(sum[k] <= v) => sum[k] = v)
        else if how == \max => (if !(sum[k] >= v) => sum[k] = v)
        else sum[k] += v
      val = new Float64Array(nx * ny)
      for k from 0 til nx * ny
        val[k] = if !cnt[k] => NaN
        else if how == \count => cnt[k]
        else if how == \mean => sum[k] / cnt[k]
        else sum[k]
      {val, cnt}
    all = agg @rows
    sub = if @sub => agg @sub else null
    shrink = sub and @subset.mode! == \shrink
    # 欄 / 列的順序: ox[位置] = 原始編號
    order = (list, dim) ~>
      s = (cfg.sort or {})[dim] or {}
      idx = [0 til list.length]
      if s.by == \name => idx.sort (a, b) -> cmp-name(list[a], list[b])
      else if s.by == \value =>
        tot = new Float64Array list.length
        for k from 0 til nx * ny
          v = all.val[k]
          if isFinite(v) => tot[if dim == \x => k % nx else Math.floor(k / nx)] += v
        idx.sort (a, b) -> (tot[a] - tot[b]) or cmp-name(list[a], list[b])
      if s.dir == \desc => idx.reverse! else idx
    @ox = order @xs, \x
    @oy = order @ys, \y
    # 依顯示的位置排好的格子: 值、筆數、色階位置、不透明度
    n = nx * ny
    @cv = new Float64Array n
    @cn = new Uint32Array n
    for py from 0 til ny
      oy = @oy[py] * nx
      for px from 0 til nx
        k = oy + @ox[px]
        @cv[py * nx + px] = if shrink => sub.val[k] else all.val[k]
        @cn[py * nx + px] = all.cnt[k]
    @_sub-in = if sub and !shrink =>
      m = new Uint8Array n
      for py from 0 til ny
        oy = @oy[py] * nx
        for px from 0 til nx => m[py * nx + px] = if sub.cnt[oy + @ox[px]] => 1 else 0
      m
    else null
    vs = @cv.filter(-> isFinite it).sort!
    @heat = heat vs, cfg.heat, ldcolor
    @tv = new Float32Array n
    for k from 0 til n
      v = @cv[k]
      @tv[k] = if isFinite(v) and @heat => @heat.t(v) else -1
    # 格數變了 ( 換資料 ) 就回到全圖
    if !@win or @_n0 != nx or @_n1 != ny => @win = [0, 0, nx, ny]
    [@_n0, @_n1] = [nx, ny]
    @local.set-win @win, true
    cap = (b) -> if !b => '' else (b.name or b.key or '') + (if b.unit => "(#{b.unit})" else '')
    @xaxis.config cfg.xaxis
    @xaxis.caption cap(@binding.x)
    @yaxis.config cfg.yaxis
    @yaxis.caption cap(@binding.y)
    @show-scale = !!(@heat and cfg.legend.enabled != false)
    @layout.get-node \scale .style.display = if @show-scale => '' else \none
    for i from 0 til 2
      @layout.update false
      @local.axes!
    box = @layout.get-box \view
    for k, v of {x: 0, y: 0, width: box.width, height: box.height} => @g.hit.setAttribute k, v
    @canvas.style <<< left: "#{Math.round box.x}px", top: "#{Math.round box.y}px", width: "#{box.width}px", height: "#{box.height}px"
    fb = @layout.get-box \fields
    @select.style <<< right: "0.5em", top: "#{fb.y}px"
    dpr = window.devicePixelRatio or 1
    @canvas.width = Math.max(1, Math.round(box.width * dpr))
    @canvas.height = Math.max(1, Math.round(box.height * dpr))

  render: ->
    {cfg} = @
    # 不透明度: 欄 / 列的篩選, 子集
    dim = ((cfg.common or {}).subset or {}).opacity ? 0.2
    fx = ((@binding.x or {}).filter or {}).value
    fy = ((@binding.y or {}).filter or {}).value
    [nx, ny] = [@xs.length, @ys.length]
    ax = new Float32Array(nx).fill 1
    ay = new Float32Array(ny).fill 1
    if fx => fx = new Set(fx.map -> "#it"); @ox.map (o, i) ~> if !fx.has(@xs[o]) => ax[i] = dim
    if fy => fy = new Set(fy.map -> "#it"); @oy.map (o, i) ~> if !fy.has(@ys[o]) => ay[i] = dim
    @ta = new Uint8Array(nx * ny)
    for py from 0 til ny
      for px from 0 til nx
        k = py * nx + px
        a = ax[px] * ay[py] * (if @_sub-in and !@_sub-in[k] => dim else 1)
        @ta[k] = Math.round(a * 255)
    empty = to-rgba (cfg.heat.empty or \#eeeeee), ldcolor
    lut = new Uint8Array(256 * 4)
    for i from 0 til 256
      c = if @heat => @heat.color(i / 255) else [200 200 200]
      for j from 0 til 3 => lut[i * 4 + j] = Math.round(c[j]) >? 0 <? 255
      lut[i * 4 + 3] = 255
    @_lut = lut
    @_ecol = empty
    if @gl => @local.upload!
    else @local.paint!
    @local.draw!
    @local.overview!
    @local.draw-scale!

  local:
    fields: ->
      b = @binding.value
      if !b => [] else if Array.isArray(b) => b.filter(-> it and it.key?) else [b]

    # 視窗 ( 以格為單位: [x0, y0, x1, y1] ) 夾在格網內, 最少看得到一格. now: 立即畫 ( 不等下一格 )
    set-win: (w, now) ->
      [nx, ny] = [@xs.length, @ys.length]
      if !w => w = [0, 0, nx, ny]
      clamp = (a, b, n) ->
        s = Math.min(n, Math.max(Math.min(1, n), b - a))
        a = Math.max(0, Math.min(n - s, a))
        [a, a + s]
      [x0, x1] = clamp w.0, w.2, nx
      [y0, y1] = clamp w.1, w.3, ny
      @win = [x0, y0, x1, y1]
      if now => return
      if @_raf => return
      @_raf = requestAnimationFrame ~>
        @_raf = null
        @local.axes!
        @local.draw!
        @local.overview-frame!

    # 滑鼠所在的格子
    at: (evt) ->
      if !@win => return null
      r = @layout.get-node(\view).getBoundingClientRect!
      [px, py] = [evt.clientX - r.left, evt.clientY - r.top]
      if px < 0 or py < 0 or px > r.width or py > r.height => return null
      [x0, y0, x1, y1] = @win
      cx = Math.floor(x0 + px / r.width * (x1 - x0))
      cy = Math.floor(y0 + py / r.height * (y1 - y0))
      [nx, ny] = [@xs.length, @ys.length]
      if cx < 0 or cy < 0 or cx >= nx or cy >= ny => return null
      k = cy * nx + cx
      {px: cx, py: cy, x: @xs[@ox[cx]], y: @ys[@oy[cy]], v: @cv[k], n: @cn[k]}

    hover: (d) ->
      @_hcell = d
      for a, i in [@xaxis, @yaxis] => if a.peek => a.peek(if d => (if i => d.y else d.x) else null)
      @local.outline!

    outline: ->
      n = @g.hover
      d = @_hcell
      if !(d and @win) => return n.style.display = \none
      box = @layout.get-box \view
      [x0, y0, x1, y1] = @win
      [sx, sy] = [box.width / (x1 - x0), box.height / (y1 - y0)]
      n.style.display = ''
      for r in n.childNodes
        for k, v of {x: (d.px - x0) * sx, y: (d.py - y0) * sy, width: sx, height: sy} => r.setAttribute k, v

    click: (d) ->
      if !(@binding.x or @binding.y) => return
      fx = ((@binding.x or {}).filter or {}).value
      fy = ((@binding.y or {}).filter or {}).value
      same = fx and fy and fx.length == 1 and fy.length == 1 and "#{fx.0}" == d.x and "#{fy.0}" == d.y
      filters = {}
      if @binding.x => filters.x = if same => undefined else {type: \index, value: [d.x]}
      if @binding.y => filters.y = if same => undefined else {type: \index, value: [d.y]}
      @filter filters, true

    # 看得到的欄 / 列的刻度. 刻度依絕對位置每隔幾格取一個, 平移時不會跳
    axes: ->
      if !@win => return
      box = @layout.get-box \view
      [x0, y0, x1, y1] = @win
      tick = (axis, list, ord, a, b, len, unit) ->
        i0 = Math.max(0, Math.floor a)
        i1 = Math.min(ord.length, Math.ceil b) - 1
        step = Math.max(1, Math.ceil((i1 - i0 + 1) / Math.max(1, len / unit)))
        ret = []
        for i from Math.ceil(i0 / step) * step to i1 by step
          # 只露出一半以下的格子 ( 中心在圖外 ) 不標, 不然字會跑出圖外
          c = (i + 0.5 - a) / (b - a) * len
          if c >= 0 and c <= len => ret.push {v: list[ord[i]], t: list[ord[i]], c}
        axis.ticks ret
        axis.render!
      tick @xaxis, @xs, @ox, x0, x1, box.width, 40
      tick @yaxis, @ys, @oy, y0, y1, box.height, 14
      @local.outline!

    upload: ->
      {gl, tv, ta, lut, max} = @gl
      [nx, ny] = [@xs.length, @ys.length]
      n = nx * ny
      if Math.ceil(n / max) > max =>
        console.warn "[heatmap.gl] too many cells: #n"
        @_tw = 0
        return
      gl.pixelStorei gl.UNPACK_ALIGNMENT, 1
      a = fold @tv, n, max
      gl.bindTexture gl.TEXTURE_2D, tv
      gl.texImage2D gl.TEXTURE_2D, 0, gl.R32F, a.tw, a.th, 0, gl.RED, gl.FLOAT, a.data
      b = fold @ta, n, max
      gl.bindTexture gl.TEXTURE_2D, ta
      gl.texImage2D gl.TEXTURE_2D, 0, gl.R8, b.tw, b.th, 0, gl.RED, gl.UNSIGNED_BYTE, b.data
      gl.bindTexture gl.TEXTURE_2D, lut
      gl.texImage2D gl.TEXTURE_2D, 0, gl.RGBA8, 256, 1, 0, gl.RGBA, gl.UNSIGNED_BYTE, @_lut
      @_tw = a.tw

    # 沒有 WebGL2: 一格一個像素畫在另一張 canvas 上, 再依視窗放大貼上 ( 不畫間距 )
    paint: ->
      [nx, ny] = [@xs.length, @ys.length]
      @_off = null
      if !(nx and ny) => return
      c = document.createElement \canvas
      c <<< width: nx, height: ny
      ctx = c.getContext \2d
      img = ctx.createImageData nx, ny
      d = img.data
      e = @_ecol
      for k from 0 til nx * ny
        t = @tv[k]
        a = @ta[k] / 255
        if t < 0 => [r, g, b, al] = [e.0, e.1, e.2, e.3 * a]
        else
          i = Math.round(t * 255) * 4
          [r, g, b, al] = [@_lut[i], @_lut[i + 1], @_lut[i + 2], 255 * a]
        d[k * 4] = r
        d[k * 4 + 1] = g
        d[k * 4 + 2] = b
        d[k * 4 + 3] = al
      ctx.putImageData img, 0, 0
      @_off = c

    draw: ->
      [w, h] = [@canvas.width, @canvas.height]
      [nx, ny] = [@xs.length, @ys.length]
      [x0, y0, x1, y1] = @win or [0 0 1 1]
      if !@gl =>
        ctx = @ctx2d
        ctx.clearRect 0, 0, w, h
        if !@_off => return
        ctx.imageSmoothingEnabled = false
        ctx.drawImage @_off, x0, y0, x1 - x0, y1 - y0, 0, 0, w, h
        return
      {gl, prog, vao, u, tv, ta, lut} = @gl
      gl.viewport 0, 0, w, h
      gl.clearColor 0, 0, 0, 0
      gl.clear gl.COLOR_BUFFER_BIT
      if !(nx and ny and @_tw) => return
      gl.useProgram prog
      gl.bindVertexArray vao
      for [tex, name], i in [[tv, \tv], [ta, \ta], [lut, \lut]]
        gl.activeTexture gl.TEXTURE0 + i
        gl.bindTexture gl.TEXTURE_2D, tex
        gl.uniform1i u[name], i
      gl.uniform4f u.win, x0, y0, x1, y1
      gl.uniform2i u.n, nx, ny
      gl.uniform1i u.tw, @_tw
      gl.uniform2f u.size, w, h
      gl.uniform1f u.gap, (@cfg.cell.gap or 0) * (window.devicePixelRatio or 1)
      e = @_ecol
      gl.uniform4f u.empty, e.0 / 255, e.1 / 255, e.2 / 255, e.3 / 255
      gl.drawArrays gl.TRIANGLE_STRIP, 0, 4

    # 小地圖的底圖: 全圖縮成 view 的大小乘上 k, 每個像素取它中心落在的那一格 ( 幾百萬格也只算幾萬個像素 )
    overview: ->
      c = @ov
      @_ovimg = null
      [nx, ny] = [@xs.length, @ys.length]
      if !(@cfg.zoom.enabled and @cfg.zoom.overview != false and nx and ny and @tv and @ta) =>
        c.style.display = \none
        return
      box = @layout.get-box \view
      k = Math.min(0.3, 160 / Math.max(box.width, box.height, 1))
      [w, h] = [Math.round(box.width * k), Math.round(box.height * k)]
      if w < 32 or h < 32 => return c.style.display = \none
      dpr = window.devicePixelRatio or 1
      [pw, ph] = [Math.round(w * dpr), Math.round(h * dpr)]
      img = document.createElement \canvas
      img <<< width: pw, height: ph
      ctx = img.getContext \2d
      data = ctx.createImageData pw, ph
      d = data.data
      e = @_ecol
      for j from 0 til ph
        cy = Math.min(ny - 1, Math.floor((j + 0.5) / ph * ny))
        for i from 0 til pw
          cx = Math.min(nx - 1, Math.floor((i + 0.5) / pw * nx))
          q = cy * nx + cx
          t = @tv[q]
          a = @ta[q] / 255
          o = (j * pw + i) * 4
          if t < 0 => [d[o], d[o + 1], d[o + 2], d[o + 3]] = [e.0, e.1, e.2, e.3 * a]
          else
            l = Math.round(t * 255) * 4
            [d[o], d[o + 1], d[o + 2], d[o + 3]] = [@_lut[l], @_lut[l + 1], @_lut[l + 2], 255 * a]
      ctx.putImageData data, 0, 0
      @_ovimg = img
      c <<< width: pw, height: ph
      c.style <<< width: "#{w}px", height: "#{h}px", left: "#{Math.round(box.x + box.width - w - 8)}px", top: "#{Math.round(box.y + box.height - h - 8)}px"
      @local.overview-frame!

    # 小地圖上的框. 看得到全圖時不顯示
    overview-frame: ->
      c = @ov
      if !(@_ovimg and @win) => return
      [nx, ny] = [@xs.length, @ys.length]
      [x0, y0, x1, y1] = @win
      eps = 1e-6
      if x0 <= eps and y0 <= eps and x1 >= nx - eps and y1 >= ny - eps => return c.style.display = \none
      c.style.display = \block
      [w, h] = [c.width, c.height]
      ctx = c.getContext \2d
      ctx.clearRect 0, 0, w, h
      ctx.fillStyle = \#fff
      ctx.fillRect 0, 0, w, h
      ctx.drawImage @_ovimg, 0, 0
      [rx, ry, rw, rh] = [x0 / nx * w, y0 / ny * h, (x1 - x0) / nx * w, (y1 - y0) / ny * h]
      # 框外調暗
      ctx.fillStyle = 'rgba(0,0,0,0.35)'
      ctx.beginPath!
      ctx.rect 0, 0, w, h
      ctx.rect rx, ry, rw, rh
      ctx.fill \evenodd
      dpr = window.devicePixelRatio or 1
      # 框: 黑底白線, 太小時至少 4px 才看得到
      [mw, mh] = [Math.max(rw, 4 * dpr), Math.max(rh, 4 * dpr)]
      [mx, my] = [rx + (rw - mw) / 2, ry + (rh - mh) / 2]
      for [col, lw] in [[\#000, 3], [\#fff, 1.5]]
        ctx.strokeStyle = col
        ctx.lineWidth = lw * dpr
        ctx.strokeRect mx, my, mw, mh

    # 色條 ( 連續 / 分級; 雙極時標出中點 )
    draw-scale: ->
      g = @g.scale
      g.textContent = ''
      s = @heat
      if !(@show-scale and s) => return
      box = @layout.get-box \scale
      bottom = @cfg.legend.position == \bottom
      f = format.from(@cfg.legend.format or '.3s')
      unit = (@local.fields![@_fi] or {}).unit or ''
      id = "heatmap-grad-#{Math.random!toString(36).substring(2)}"
      grad = mk mk(g, \defs), \linearGradient
      grad.setAttribute \id, id
      if bottom => grad.setAttribute \x2, '100%'
      else
        grad.setAttribute \x2, '0'
        grad.setAttribute \y1, '100%'
        grad.setAttribute \y2, '0'
      steps = s.steps
      n = if steps > 1 => steps else 24
      for i from 0 til n
        for e in (if steps > 1 => [i / n, (i + 1) / n] else [i / (n - 1)])
          st = mk grad, \stop
          st.setAttribute \offset, "#{(e * 100).toFixed(2)}%"
          st.setAttribute \stop-color, rgb-str(s.color(if steps > 1 => i / (steps - 1) else i / (n - 1)))
      th = 10
      len = (if bottom => box.width - 20 else box.height - 30) >? 20
      rect = mk g, \rect
      rect.setAttribute \fill, "url(##id)"
      [rx, ry, rw, rh] = if bottom => [10, 0, len, th] else [0, 10, th, len]
      for k, v of {x: rx, y: ry, width: rw, height: rh} => rect.setAttribute k, v
      val = (t) ->
        x = if !s.div => s.tlo + (s.thi - s.tlo) * t
        else if t < 0.5 => s.tlo + (s.tc - s.tlo) * t * 2
        else s.tc + (s.thi - s.tc) * (t - 0.5) * 2
        s.inv x
      for t in [0 0.5 1]
        n = mk g, \text
        n.textContent = "#{f val(t)}#{if t == 1 => unit else ''}"
        n.setAttribute \font-size, '0.75em'
        n.setAttribute \fill, \currentColor
        if bottom =>
          n.setAttribute \x, 10 + len * t
          n.setAttribute \y, th + 14
          n.setAttribute \text-anchor, \middle
        else
          n.setAttribute \x, th + 4
          n.setAttribute \y, 10 + len * (1 - t)
          n.setAttribute \dominant-baseline, \central
