<!-- /autoloop run 的開場：run.md 開頭叫你先讀它，做完就接回 run.md「每一輪」。上下文被壓縮後不用重讀本檔。 -->

# run 開場

照編號做，每一步都是實際的工具呼叫。

0. **工具與身分**：`ToolSearch` 查 `select:mcp__ccd_session_mgmt__get_session,mcp__ccd_session_mgmt__set_session_title,mcp__ccd_session_mgmt__get_usage,mcp__ccd_sidebar__set_unread,PushNotification`（延後載入的工具，不先載入就不能呼叫）；查不到 → 純 CLI，見 run.md「沒有桌面 app 工具時」。`get_session`（`"self"`）記下自己的模型、強度與 `sessionId`（`local_…`，桌面 app 的 id，第 7 步存進 `main.json` 讓 resolve 找得到你）；`printenv CLAUDE_CODE_SESSION_ID` 記下 CLI 的 session id，它只寫進檔案（`main.json`、STOP、`parked`），桌面 app 工具一律傳 `"self"`。標題改 `▶ loop <repo> · 開場檢查中`。
1. **`$RR`**：讀 `.claude/autoloop.json`（沒有 → 請使用者先跑 `/autoloop init`，結束）。`RR` 是它的 `runner`，沒有就是 `<assets>/run-round.sh`，照檔裡的字串、不展開 `~`。之後每次都照字面寫 `bash $RR <子命令> …`，前面不加 `cd`、環境變數或其他指令：允許規則 `Bash(bash <assets>/run-round.sh *)` 對整條指令做前綴比對，差一個字就要交給分類器。版本與 build、`.autoloop/` 是否被 ignore、模型設了沒，由第 7 步的 `next --start` 檢查，不符就照它停；不要自己改標記檔。
2. 確認在 repo 根目錄（有 `AGENTS.md` 或 `CLAUDE.md`）；沒有 → 請使用者先跑 `/autoloop init`，結束。
3. **接手**：`.autoloop/main.json` 的 `sessionId` 不是自己、`updatedAt` 在 15 分鐘內 → 另一個主 session 可能還在跑，用 AskUserQuestion 問要不要接手。接手：寫 `STOP`（一行 `by=run session=<自己的 id> at=<ISO> items=takeover`）、`bash $RR state sessionId=<自己的 CLI id>`（舊的主 session 被叫醒時 `next` 就回「已由另一個主 session 接手」，不再開輪）、背景執行 `bash $RR wait-round` 等這輪結束（最多 40 分鐘），結束 turn。被叫醒：結束碼 0 → `rm -f STOP`，從第 4 步繼續；結束碼 1 → 留著 STOP，照 run.md「鐵律」的停下四件事告訴使用者那一輪還在跑。不接手就結束。`.autoloop/parked` 的 `session` 不是自己 → 前一個主 session 的殘留，`rm -f` 它。
4. **主 session 的模型**：第 0 步的模型與強度（純 CLI：`ctx-usage.sh` 的 `model=`、`effort=`）和 `LOOP_MODEL_MAIN`／`LOOP_EFFORT_MAIN` 比。不同 → AskUserQuestion「目前 <模型>/<強度>，設定是 <模型>/<強度>」，選項「切換後重開 run（建議）」／「這次照目前的繼續」：前者結束（session 不能改自己的模型）；後者 `bash $RR state 'mainMismatch=<模型>/<強度>'`，每輪摘要會帶上這句。相符 → `bash $RR state mainMismatch=`。
5. `bash $RR sweep` 清掉殘留程序與死掉的 lock；回 BUSY → 背景執行 `bash $RR wait-round`，結束 turn；被叫醒：結束碼 0 → 重跑 sweep 再繼續；結束碼 1 → 照 run.md「鐵律」的停下四件事告訴使用者。
6. **回使用者**：一行狀態（repo、PLAN 最上面的 TODO、NEEDS-USER 的 OPEN 數、主 session 模型），再逐項列出等你清單（標題「目前等你的事（不擋 loop）：N 項」；0 項就說沒有）。數字一律取自 `check`（`next=`、`open=`、`pending=`），只讀 STATUS 的等你清單那一節；不讀 PLAN 或 NEEDS-USER 全文、不 grep 進度檔（`open=` 數得對不對由 init 檢查）。有要決定的項目就加一句「決定請另開 session 用 `/autoloop resolve`」。
7. `bash $RR state appSessionId=<第 0 步的 local_… id>`（純 CLI：`appSessionId=`，清掉前一個 session 留的）。再 `get_usage`（`"self"`）後另跑 `bash $RR next --start --ctx <context.percentUsed>`（純 CLI 不帶 `--ctx`；不和別的指令串在一起），照 run.md「每一輪」處理輸出（它清掉前一個 session 的計數、把最新一份摘要當成已處理、記下等你清單項數）；它印的 `state:` 行一樣要照抄成 `bash $RR state …`，`state` 指令自己回的 `saved:` 不算。有 `agents:` 行就提醒一句「agents 檔與設定不符：<內容>，重跑 `/autoloop init` 可對齊」，不擋、不自己改。有 `waits:` 行就提醒一句「這些等待上限 ≥ 停滯時間：<內容>，等待時沒寫 `$LOOP_WAIT_BEAT` 的腳本會被當停滯殺掉，重跑 `/autoloop init` 可處理」，不擋、不自己改。
