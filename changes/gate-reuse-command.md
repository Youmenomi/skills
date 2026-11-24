---
type: patch
tested: 113（gates-cases.sh 新增 3 項，共 70 項全過）；next、rounds、slot、stall 全過
untested: 無
real-run: 沙盒第一輪真工作者把三項的 gate 都包成 `gates run gate`，T-02、T-03 被 T-01 的 PASS 沿用而沒跑；工作者自己發現後改名 `gate:<ID>` 重跑
---
gate 沿用改成要同一條指令：同一棵程式碼樹上，`gates run <級別>` 只沿用同一級、同一條指令的 PASS；同一個級別名跑的是別的指令（一輪多項時各項自己的 gate）就照跑。`--covered-by` 的涵蓋級別照舊不論跑過什麼都算。implement.md 的上下文檢查點改成「單獨跑一次、看到結果才決定開不開下一項」（沙盒裡工作者把量測和下一項寫在同一個迴圈）。reviewer 範本加「一輪多項」：整組因時間或上下文檢查點沒做完是允許的，沒開始的項目要原樣留 TODO（沙盒裡 reviewer 找不到規則可對）。
