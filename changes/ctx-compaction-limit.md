---
type: patch
tested: 70、80（新增：check 的 compacted／reread、ctx-usage.sh 不猜視窗、state 存中文原文，用 cloudtick 主 session 的真 transcript 核對）；腳本層 slot-cases.sh 全部（passed=55 failed=0）
untested: 81（session 層，要真人開 `/autoloop run` 並 `/compact`，下次用到時驗）
---
主 session 的上下文改以 session 實際的視窗為準：桌面 app 的主 session 每次跑 `next` 前呼叫 `get_usage`，把 `context.percentUsed` 帶成 `next --ctx`；`ctx-usage.sh` 不再從模型名稱猜視窗（原本假設 Claude 5 是 100 萬），只有設了 `LOOP_CTX_WINDOW` 才算百分比，否則 `ctx=?`；多印 `compacted=<n>`。門檻維持 30%，目的是品質而不是避開壓縮：Claude Code 的閒置壓縮（官方 `idleCompaction`，預設開啟，上下文達 `CLAUDE_CODE_IDLE_COMPACT_MIN_TOKENS`、預設 20 萬，閒置約 1 小時就壓縮；本機 26 次壓縮有 25 次是它）會在長輪次與停靠時發生，現在讓它發生、再照協定恢復。`check` 多印 `compacted=<n>|? reread=yes|no`。壓縮後 SKILL.md 原文保留、run.md 只剩檔名（看 cloudtick 主 session 壓縮後的 transcript 確認），所以「被壓縮就重讀」的規則放進 SKILL.md；`check` 只在呼叫者就是 `main.json` 的主 session 時才可能 `reread=yes`，並多印一行 `reread:` 寫明要 Read 哪個檔、恢復哪些欄位。run.md 新增「上下文被壓縮之後」一節（重讀 run.md、重新載入桌面 app 工具、從 `main.json` 恢復、`state compacted=<n>`，摘要註明一句，不停）；使用者說話時處理前先 `check`；原本只記在對話裡的狀態改存 `main.json`：輪次進行中收到的使用者決定（`heldDecision`，原文，寫入成功才清）與各種計數，開場時列出前一個 session 留下的 `heldDecision` 請使用者確認。順手修 `state` 的編碼：檔案已有非 ASCII 值時，再寫入的非 ASCII 值會被重新編碼成亂碼。
