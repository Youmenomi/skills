---
type: minor
tested: 57、90、104（沙盒跑 `check`）；74–78、82、86、89、94–98、100、102、103（四組自動腳本全過）
untested: 腳本層其餘手動情境（2、18、30、38、43、45、49、50、58、91、70–73、80：這次 run-round.sh 只改 `check` 的子代理清單，沒碰它們走的路徑）；1、4（implement.md 多了畫面檢查步驟、decide.md 多了看圖再寫判準，要真的開工作者，下次跑工作者層時驗）；init 的畫面檢查診斷、建立 visual-qa 與 resolve 叫 visual-qa（session 層，要真人在有畫面的 repo 開 `/autoloop init`、`resolve`）；visual-qa 看圖準不準不靠盲測（2026-11-25 web-games 回饋：一次性的考試證明不了什麼），看實作輪 `## 畫面檢查` 一輪一輪記的確定／疑似與查證結果
---
新增選配的看圖檢查子代理 visual-qa（範本 `assets/visual-qa.md`）：只有有畫面的 repo 由 `/autoloop init` 建立（需同意），工具只給 Read，只看一份看圖清單檔列出的截圖、放大裁圖、多版本拼圖與機械檢查報告，不讀程式、diff 或改動說明；模型預設跟決策輪，可用 `LOOP_MODEL_VISUAL_QA`／`LOOP_EFFORT_VISUAL_QA` 個別指定，`check` 的 `agents=`／`models=` 一併比對（沒有這個檔不算不符）。實作輪改到指令檔「畫面檢查」章節列的路徑時，gate 之後、審查之前交它看（只給清單檔路徑；變了的畫面全部看，超過每批張數就分批、機械檢查標出的排前面；本切片造成的修到沒有、既有的寫提案；切片記錄記張數、耗時、token），`[目視]` 只留它看不清楚或主觀的給使用者。畫面類判準一律先看成品截圖再寫、驗收含看圖確認（實作輪、決策輪、resolve、PLAN 規則）。resolve 遇到子代理檔的建立或對齊改成建議重跑 `/autoloop init`。
