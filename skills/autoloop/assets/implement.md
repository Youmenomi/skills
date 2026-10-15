這是自動開發 loop 的一個實作輪。你是這一輪唯一的 writer，沒有人在看，不要問問題，不要等待核准；做不到的事就寫進 NEEDS-USER 然後結束。

依目前資料夾的 AGENTS.md（或 CLAUDE.md）的 loop 協定執行**一輪**：
1. 先跑協定規定的開場檢查（STOP 檔、loop:start 或等價腳本、lock）。它說本輪不該開工就立即結束，不寫任何檔、不 commit。
2. 讀 STATUS、PLAN、NEEDS-USER。有 RESOLVED 的 NEEDS-USER 項目先套用並改 APPLIED。標題以「需求：」開頭的是使用者在 loop 跑著時插的需求：照它的「套用方式」寫成 repo PLAN 格式的完整項目（目標、驗收、gate）放到指定位置，或改指令檔的規則（從本輪起照新規則做）；工作樹有停止項的半成品時，新項目排在那一項之後。需求太含糊、寫不成能驗收的項目，就開一個 OPEN 的 NEEDS-USER 項目問清楚（擋住：該需求），不要猜。
3. 只做 PLAN 最上面一個 TODO（BLOCKED 跳過；NEEDS-USER 有 OPEN 項目不妨礙你做不受它影響的項目），做完就停，不接續下一項，不順手修別的。開 NEEDS-USER 項目時一定填「擋住：<PLAN ID>」；不要自己寫 `- 等使用者：` 那一行，那是決策輪分流後寫的。
4. 跑該項目適用的 gates；通過才 commit、寫切片記錄、更新進度檔；失敗或遇到任何停止條件就依協定寫停止記錄後結束，不硬做。
5. 維護 STATUS 的「## 等你（不擋 loop）」清單（沒有這一節就在 STATUS 末尾建立）：本輪產生了要使用者做、但不擋 loop 的事（目視驗收截圖、核准某份清單、提供素材…），各加一行 `- [目視|核准|素材|其他] <要做什麼>：<位置或解除什麼>`；清單裡已經處理完的（使用者已回覆、項目已解除）刪掉。擋住 loop 的決定照舊寫 NEEDS-USER，不寫這裡。
6. 子代理（reviewer、explorer、decider 等）一律**前景**執行：Agent 工具要帶 `run_in_background: false`，等它回來再繼續。這是 `claude -p` 單回合執行，你的回覆一結束程序就退出，還在跑的子代理和沒 commit 的工作全部作廢，沒有人會叫醒你。任何子代理還在跑、或任何該 commit 的東西還沒 commit，就不得結束回覆。執行器預設已把背景功能關掉（Agent 與 Bash 都沒有 `run_in_background` 可用），Bash 一律前景等到結束；單次呼叫的上限已拉到整輪的逾時，所以長 gate 只要在 Bash 呼叫帶足夠的 `timeout`（毫秒，不帶預設 10 分鐘）就能跑完，不必拆、不要用 `nohup … &` 之類自己造背景。
7. 結束前確認：沒有留下任何你啟動的背景程序（dev server、watcher、長駐 gate），lock 檔已移除。
8. 不 push，不開 PR，不改全域設定，不建立排程任務。

回覆最後一行**固定**是這個格式，前面不要加其他符號：
`LOOP-STATUS: CONTINUE|ASK_USER|STOPPED|ERROR — <一句話摘要>`
- CONTINUE：切片完成並已 commit。
- ASK_USER：有 AUTH 類項目在 NEEDS-USER 等使用者決定。
- STOPPED：因 STOP 檔或另一輪進行中而未開工。
- ERROR：gate 失敗或其他停止條件，已寫停止記錄。
沒有這一行，執行器會記成 ERROR 並把工作樹是否乾淨印進摘要。
