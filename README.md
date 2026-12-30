# @makechart/heatmap.gl

大量資料的熱力圖 ( x / y 兩個類別維度 + 數值 ), 用 WebGL2 畫, 撐得到上百萬格, 可以縮放平移.
格子不多 ( 幾千格以內 ) 而需要標數值、圓點、圓角等樣式的話用 `@makechart/heatmap`.

畫法:

 - 整張格網是一張 R32F 貼圖, 一格一個 texel, 存色階上的位置 ( 0 ~ 1, 沒資料是 -1 ). 另一張 R8 貼圖是每格的不透明度 ( 篩選、子集 )
 - 色階是 256 格的色票貼圖, fragment shader 查表上色; 格子放大到間距 ( `cell.gap` ) 的 4 倍以上才留縫
 - 縮放平移只改 uniform ( 看得到的範圍 ), 每一格都順. 刻度依看得到的範圍重算
 - 格數超過貼圖邊長上限時, 格子依序攤平再折成多列, 上限是邊長的平方 ( 通常 16384² )
 - 沒有 WebGL2 時退回 canvas 2D: 一格一個像素畫在另一張 canvas 上, 再依範圍放大貼上 ( 不留縫 )
 - 讀資料不經核心的 `@data`: `parseRows: false` 讓核心不替每列建物件 ( @plotdb/chart >= 3.22.0, 舊版核心照樣能畫, 只是省不到 ), 圖自己從 `raw` 依 binding 讀成 typed array
 - 小地圖: 全圖縮成 view 的一部分, 每個像素取中心落在的那一格, 只在換資料或換色時重算; 平移縮放只重畫框

格子畫在 layout 的 render 層的 canvas 上 ( 在 svg 底下 ); 軸、色條、滑鼠事件與外框在 svg.


## 資料

| 維度 | 型別 | 說明 |
| --- | --- | --- |
| `x` | NCO | 欄 |
| `y` | NCO | 列 ( 由上而下 ) |
| `value` | R, 可多個 | 數值. 綁好幾個欄位時, 圖的右上角有選單切換; 不綁則每格是列數 |

同一格好幾列時依 `aggregate` 合併 ( sum / mean / count / min / max ).

資料直接從 raw 依 binding 讀成 typed array, 不用核心 parse 出來的物件.
不過核心仍會先把每一列轉成物件 ( `_parse-rows` ), 100 萬列時這一步約 1 秒, 是目前主要的瓶頸;
heatmap.gl 自己的 parse 約 25ms, 換設定重畫約 170ms.


## 設定

 - `heat`: 色階, 同 heatmap ( sequential / diverging, linear / log / pow / quantile, 分級, 中點 )
 - `cell.gap`: 格子間距 ( px )
 - `zoom.enabled` / `zoom.axis`: 滾輪或雙指縮放、拖拉平移、雙擊還原; 縮放的方向 ( both / x / y )
 - `zoom.overview`: 放大後在右下角顯示全圖, 框出目前看得到的範圍, 框外調暗; 點一下把框移到那裡, 按住框拖拉平移, 雙擊還原 ( 預設開 )
 - `sort.x` / `sort.y`: 欄 / 列的順序 ( data / name / value, asc / desc )
 - `legend`: 色條 ( 右邊或下面 )


## 互動

 - 滑鼠移到格子上: tooltip 與外框, 軸上該格的刻度會顯示出來
 - 點一格: 對其他圖發 x 與 y 的 filter ( 再點一次取消 ); 收到的 filter 與子集讓其他格子變淡 ( shrink 模式改用子集的值上色 )


## 開發

    npm install
    ./build            # src/index.pug -> dist/index.html
    npx mctest         # test/index.ls. 格子在 canvas 上, snapshot 只看得到軸、色條與選單
    npx mctest serve -o --playground
