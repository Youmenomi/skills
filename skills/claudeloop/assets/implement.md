這是自動開發 loop 的一個實作輪。你是這一輪唯一的 writer，沒有人在看，不要問問題，不要等待核准；做不到的事就寫進 NEEDS-USER 然後結束。你是一個獨立的 session，看不到主 session 的對話；需要的一切都在 repo 檔案裡。

依目前資料夾的 AGENTS.md（或 CLAUDE.md）的 loop 協定執行**一輪**：
1. 先跑協定規定的開場檢查（STOP 檔、loop:start 或等價腳本、lock）。它說本輪不該開工就立即結束，不寫任何檔、不 commit。
2. 讀 STATUS、PLAN、NEEDS-USER。有 RESOLVED 的 NEEDS-USER 項目先套用並改 APPLIED。標題以「需求：」開頭的是使用者在 loop 跑著時插的需求：照它的「套用方式」寫成 repo PLAN 格式的完整項目（目標、驗收、gate）放到指定位置，或改指令檔的規則（從本輪起照新規則做）；工作樹有停止項的半成品時，新項目排在那一項之後。需求太含糊、寫不成能驗收的項目，就開一個 OPEN 的 NEEDS-USER 項目問清楚（擋住：該需求），不要猜。
3. 只做 PLAN 最上面一個**可做的** TODO：BLOCKED 跳過；項目若有 `- 前置：<IDs>` 一行，前置全是 DONE 才算可做，否則跳過它看下一個。NEEDS-USER 有 OPEN 項目不妨礙你做不受它影響的項目。做完就停，不接續下一項，不順手修別的。開 NEEDS-USER 項目時一定填「擋住：<PLAN ID>」；不要自己寫 `- 等使用者：` 那一行，那是顧問分流後寫的。
4. 跑該項目適用的 gates；通過才 commit、寫切片記錄、更新進度檔；失敗或遇到任何停止條件就依協定寫停止記錄後結束，不硬做。
5. 維護 STATUS 的「## 等你（不擋 loop）」清單（沒有這一節就在 STATUS 末尾建立）：本輪產生了要使用者做、但不擋 loop 的事（目視驗收截圖、核准某份清單、提供素材…），各加一行 `- [目視|核准|素材|其他] <要做什麼>：<位置或解除什麼>`；已經處理完的刪掉。擋住 loop 的決定照舊寫 NEEDS-USER，不寫這裡。
6. **背景工作**：你是完整的 session，可以把長 gate 或子代理丟到背景，它們結束時你會被叫醒。但主 session 只認你**最後回覆**裡的 `LOOP-STATUS` 行：還有背景工作沒回來、還有東西沒 commit，就不要寫那一行，回一句「等待 <什麼>」結束回合即可，被叫醒再繼續。寫了 `LOOP-STATUS` 就代表這輪結束，主 session 會清掉你留下的程序並收掉你這個 session。
7. 結束前確認：沒有留下任何你啟動的背景程序（dev server、watcher、長駐 gate），lock 檔已移除。不碰 `.claudeloop/`，那是主 session 的。
8. 不 push，不開 PR，不改全域設定，不建立排程任務，不用 start_session 開別的 session。

最後回覆**五行以內**，最後一行固定是這個格式，前面不要加其他符號：
`LOOP-STATUS: CONTINUE|ASK_USER|STOPPED|ERROR — <一句話摘要>`
- CONTINUE：切片完成並已 commit。
- ASK_USER：有 AUTH 類項目在 NEEDS-USER 等使用者決定。
- STOPPED：因 STOP 檔或另一輪進行中而未開工。
- ERROR：gate 失敗或其他停止條件，已寫停止記錄。
