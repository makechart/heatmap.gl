# heatmap.gl 的 test case ( @makechart/viewer 的 mctest )
# 格子畫在 canvas 上, snapshot 只看得到軸、色條與欄位選單; 主要確認各種資料與設定不會出錯

# 每天 x 每小時, 兩個數值欄位
days = (n = 60, seed = 1) ->
  rnd = mctest.random seed
  raw = []
  for d from 0 til n
    for h from 0 til 24 => raw.push {day: "D#{d + 1}", hour: h, a: Math.round(rnd! * 1000), b: Math.round(rnd! * 10) / 10}
  raw: raw, binding: {x: {key: \hour}, y: {key: \day}, value: [{key: \a, unit: \次}, {key: \b}]}

# 大格網: 400 x 300 = 12 萬格
big = (seed = 2) ->
  rnd = mctest.random seed
  raw = []
  for y from 0 til 300
    for x from 0 til 400 => raw.push {x, y, v: Math.sin(x / 30) * Math.cos(y / 20) + rnd! * 0.2}
  raw: raw, binding: {x: {key: \x}, y: {key: \y}, value: {key: \v}}

# 原始列 ( 同一格好幾列 ), 缺一些格子
records = (n = 300, seed = 3) ->
  rnd = mctest.random seed
  raw: [0 til n].map ->
    {cat: "C#{Math.floor(rnd! * 8)}", grp: "G#{Math.floor(Math.pow(rnd!, 2) * 6)}", amt: Math.round(rnd! * 100)}
  binding: {x: {key: \cat}, y: {key: \grp}, value: {key: \amt}}

mctest.suite do
  size: [560, 360]
  normalize: [[/heatmap-grad-[a-z0-9]+/g, "heatmap-grad-x"]]
  data:
    days: days!
    one: -> d = days!; d.binding.value = d.binding.value.0; d
    big: big!
    records: records!
    count: -> d = records!; delete d.binding.value; d
  cases:
    * name: "days", data: \days
    * name: "one-field", data: \one
    * name: "big", data: \big
    * name: "big:diverging", data: \big, config: {heat: {mode: \diverging, center: {mode: \manual, value: 0}}}
    * name: "records:mean", data: \records, config: {aggregate: \mean}
    * name: "records:max", data: \records, config: {aggregate: \max, sort: {x: {by: \name, dir: \desc}, y: {by: \value}}}
    * name: "count", data: \count
    * name: "classes", data: \days, config: {heat: {scale: \quantile, steps: 7}}
    * name: "log", data: \days, config: {heat: {scale: \log}}
    * name: "legend:bottom", data: \days, config: {legend: {position: \bottom}}
    * name: "legend:off", data: \days, config: {legend: {enabled: false}}
    * name: "small", data: \days, size: [300, 200]
    # 圖表自己的範例資料 ( 說明卡與樣式縮圖用 )
    * name: "sample", data: (-> {raw: [], binding: {}}), steps: (c) -> d = c.mod.sample!; c.set-raw d.raw, d.binding
    * name: "empty", data: -> {raw: [], binding: {x: {key: \a}, y: {key: \b}, value: {key: \v}}}
    * name: "update", data: \records, steps: (c) -> d = records 80, 9; c.set-raw d.raw, d.binding
    # 第二個數值欄位
    * name: "field-2", data: \days
      steps: [(c, ctx) ->
        s = ctx.root.querySelector 'select.heatmap-gl-field'
        s.value = 1
        s.dispatchEvent new Event(\change)
      ]
