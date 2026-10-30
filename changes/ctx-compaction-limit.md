---
type: patch
tested: 70、80（新增：check 的 compacted／reread、ctx-usage.sh 的基準、state 存中文原文，用 cloudtick 主 session 的真 transcript 核對）；腳本層 slot-cases.sh 全部（passed=55 failed=0）
untested: 81（session 層，要真人開 `/autoloop run` 並 `/compact`，下次用到時驗）
---
主 session 的上下文門檻改以 20 萬 tokens 為 100%、門檻 75%（約 15 萬），取代以 100 萬為基準的 30%（30 萬）：Claude Code 的閒置壓縮（官方 `idleCompaction`，預設開啟）會把上下文達 `CLAUDE_CODE_IDLE_COMPACT_MIN_TOKENS`（預設 20 萬）、閒置約 1 小時的 session 壓縮（本機 26 次壓縮中 25 次是它，204k–700k），主 session 每次長輪次與停靠都閒置這麼久，舊門檻永遠來不及觸發。`ctx-usage.sh` 視窗預設取 `CLAUDE_CODE_IDLE_COMPACT_MIN_TOKENS`，沒設就 200000（`LOOP_CTX_WINDOW` 優先），多印 `compacted=<n>`；`check` 多印 `compacted=<n>|? reread=yes|no`。壓縮後 SKILL.md 原文保留、run.md 只剩檔名（看 cloudtick 主 session 壓縮後的 transcript 確認），所以「被壓縮就重讀」的規則放進 SKILL.md；`check` 只在呼叫者就是 `main.json` 的主 session 時才可能 `reread=yes`，並多印一行 `reread:` 寫明要 Read 哪個檔、恢復哪些欄位。run.md 新增「上下文被壓縮之後」一節（重讀 run.md、重新載入桌面 app 工具、從 `main.json` 恢復狀態、`state compacted=<n>`，摘要註明一句，不停）；使用者說話時處理前先 `check`；原本只記在對話裡的狀態改存 `main.json`：輪次進行中收到的使用者決定（`heldDecision`，原文，寫入成功才清）、連續錯誤次數（`errStreak`）、上下文超標已通知（`ctxNotified`），開場時列出前一個 session 留下的 `heldDecision` 請使用者確認，並清掉計數。順手修 `state` 的編碼：檔案已有非 ASCII 值時，再寫入的非 ASCII 值會被重新編碼成亂碼。
