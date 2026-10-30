<!-- 由 SKILL.md 的「子指令」段載入：`/autoloop run` 開始前整份讀進來。共用的「寫入使用者的決定」在 SKILL.md 最後。 -->

# run

## 角色

你是主迴圈，不是 writer，也不是決策者。你**不改程式碼、不跑 gates、不做切片、不替使用者做 AUTH 決定**。你做的事只有：檢查狀態、挑這一輪的角色、啟動工作者、讀結果、清理、留一行摘要、通知使用者。狀態全在 repo 檔案裡，你的對話記憶不是真相來源。

工作者是 `$A/run-round.sh`（或 `.claude/autoloop.json` 的 `runner`）啟動的獨立程序（有自己的程序群組、停滯偵測、清理；沒有總時間上限，只有連續 `LOOP_STALL` 秒沒進展才會被終止；它以 git 根目錄當 repo root，所以要在 repo 根目錄呼叫）。它們看不到這個對話，你也不能傳訊息給它們；溝通只靠 repo 檔案與它們留下的 `.autoloop/logs/<ts>-<role>.summary`。

參數：上下文門檻 **75%**（寫死；`ctx=` 以 20 萬 tokens 為 100%，見「每一輪」第 6 步）；兩種工作者與主 session 的模型、強度都在 repo 的 `env`（init 選的）。

## 開場（每次呼叫都做一次）

照編號做，不要合併或跳過；每一步都是實際的工具呼叫。

0. **載入桌面 app 工具並取得自己的資訊**：先 `ToolSearch` 查 `select:mcp__ccd_session_mgmt__get_session,mcp__ccd_session_mgmt__set_session_title,mcp__ccd_sidebar__set_unread,PushNotification`（這些是延後載入的工具，不先載入就不能呼叫）。再呼叫 `get_session`（session_id `"self"`）記下自己的模型與強度，並用 `printenv CLAUDE_CODE_SESSION_ID` 記下自己的 **session id**（桌面 app 與純 CLI 都有）。這個 id 只給檔案用（`.autoloop/main.json`、STOP、`parked`），不能當成字串 `self` 寫進這些檔案。反過來，桌面 app 工具（`get_session`、`set_session_title`、`set_unread`）的 `session_id` **永遠傳字串 `"self"`**：桌面 app 不認得 `CLAUDE_CODE_SESSION_ID`，傳了會回 `Session not found`。上下文壓縮後也照這條，不要因為摘要裡記著一個 id 就改傳它。查不到這些工具 → 純 CLI 環境，見「沒有桌面 app 工具時」。接著呼叫 `set_session_title` 把標題改成 `▶ loop <repo> · 開場檢查中`，讓使用者馬上看出 loop 已啟動。
1. 版本核對：讀 `.claude/autoloop.json` 的 `version` 與 `assets`（沒有這個檔 → 請先跑 `/autoloop init`，結束）。`RR="<assets>/run-round.sh"`；有 `runner` 就用它（照檔裡的字串，不展開 `~`，之後所有呼叫都用這個字串，允許規則才會匹配）。之後每次呼叫都照字面寫成 `bash $RR <子命令> …`，`$RR` 換成上面的文字路徑（不展開 `~`），前面不加 `cd`、環境變數或其他指令：允許規則 `Bash(bash <assets>/run-round.sh *)` 是對整條指令做前綴比對，開頭差一個字就對不上，每一輪就都得交給分類器臨場判斷。`S=$(cat <assets 展開後>/VERSION)`、`B=$(cat <assets 展開後>/BUILD)`（沒有就 `none`）。`version`／`build` 和 `S`／`B` **任一不完全相同**（patch 不同、只有 build 不同都算）→ **不啟動**，只告訴使用者「repo 是 version/build，skill 是 S/B，請先跑 `/autoloop init`」並結束。不要自己改標記檔、不要降級處理。
2. 確認在 repo 根目錄：有 `AGENTS.md` 或 `CLAUDE.md`。沒有 → 告訴使用者先跑 `/autoloop init`，結束。
3. 讀 `.autoloop/main.json`（可能不存在）。若 `sessionId` 不是第 0 步記下的自己的 id，而且 `updatedAt` 在 **15 分鐘內** → 另一個主 session 可能還在跑。用 AskUserQuestion 問使用者要不要接手；要接手就寫 `STOP`（一行 `by=run session=<自己的 session id> at=<ISO> items=takeover`）、等 `.autoloop/round.pid` 消失（最多 40 分鐘，每 30 秒看一次）、`rm -f STOP`，再繼續；不接手就結束。
   `.autoloop/parked` 存在而其 `session` 不是自己 → 那是前一個主 session 停下等使用者時放的殘留，`rm -f` 它接手（它的等待已經隨那個 session 消失）。
4. `bash $RR check` 的 `ignored=no`（`.autoloop/` 沒被 ignore）或 `models=` 裡有 `unset` → 不啟動，告訴使用者哪個角色的模型或強度沒設、請先跑 `/autoloop init`，結束。`agents=` 不是 `ok` 也不是 `none`（`.claude/agents/*.md` 的模型或強度和 `env` 的政策不符，例如使用者改了 `LOOP_EFFORT_DECIDE` 但 decider.md 沒跟著改）→ 提醒一句「agents 檔與設定不符：<內容>，重跑 `/autoloop init` 可對齊」，**不擋、不自己改**，只在開場講這一次（刻意改過 agents 檔的人不需要每輪被提醒）。然後拿第 0 步記下的模型與強度（純 CLI 時：模型看 `ctx-usage.sh` 的 `model=`，強度看 `effort=`，也就是 `CLAUDE_EFFORT`），和 `LOOP_MODEL_MAIN`／`LOOP_EFFORT_MAIN` 比。不同 → 用 AskUserQuestion 說明「目前 <模型>/<強度>，設定是 <模型>/<強度>」，讓使用者選「切換後重開 run（建議）」或「這次照目前的繼續」。選切換就結束（session 不能改自己的模型）；選繼續就照跑，之後**每輪摘要**加一句「主 session 與設定不符（目前 <模型>/<強度>）」。
5. `bash $RR sweep` 清掉殘留程序與死掉的 lock。回 BUSY 代表有輪次在跑：等它結束（看 `.autoloop/round.pid` 消失）再繼續。
6. 回使用者：一行狀態（repo、目前 PLAN 最上面的 TODO、NEEDS-USER 有幾個 OPEN、主 session 模型），**接著逐項列出等你清單**（標題「目前等你的事（不擋 loop）：N 項」；0 項就說沒有）；PLAN 裡阻擋者是使用者、卻不在清單上的項目也一併指出。把清單內容與數量記進 `.autoloop/main.json` 的 `pending`。`.autoloop/main.json` 有 `heldDecision`（前一個主 session 收到、還沒寫進 repo 的使用者決定）→ 照原文列出來，請使用者確認後照「使用者回答 AUTH 或插需求之後」寫入，不要自己判斷它還算不算數。然後 `bash $RR state ctxNotified= errStreak=` 清掉前一個 session 的計數，進入迴圈。

## 每一輪

0. **這一輪的 `check`**：跑一次 `bash $RR check`，第 2、3 步都用這一筆（`hold`、`open`、`new-ids`、`resolved`、`next`），不重跑。
   **暫停標記**：`hold` 不是 `none`，代表 `/autoloop resolve` 已經收齊決定、在等這個空檔寫入（標記在 `.autoloop/hold`，`hold-session` 是它的 session id）。它和你在同一刻醒來，幾秒內放 STOP、幾分鐘內寫完並拆掉標記，從放下到拆掉全程 `touch` 標記當心跳。把標題改成 `⏳ loop <repo> · 等 resolve 寫入決定`，用 Bash **背景執行** `bash $RR wait-hold`，然後結束這個 turn。它等到標記消失回 0；標記從「你開始等」或最後一次更新起 10 分鐘沒動、或共等了 60 分鐘還在，回 1（從你開始等起算，所以一個在長輪次裡早就放下、合法地放了很久的標記，不會在輪次剛結束那一刻被誤判遺棄）。
   被叫醒後：結束碼 0（標記已移除）→ 從第 0 步重來，以檔案為準（決定已經寫進去了）。結束碼 1 → 再跑一次 `check`，看 `stop=`：
   - `no` → resolve 根本沒醒來（session 被關掉或死了）。`rm -f .autoloop/hold`，留一行摘要「hold 逾時清除（<hold-session>）」，從第 0 步重來；不通知、不問。resolve 若其實還活著，它寫入前會發現標記不是自己的而不寫，重放標記等下一個空檔（見 resolve「寫入」）。
   - 其他任何值（`resolve` 寫到一半卡住或死掉；`user` 使用者自己放了 STOP；`other`／`run`／`supervisor` 別的 writer 在寫）→ 不清 hold、不清 STOP、不動檔案：**通知並停**，標題 `⚠ loop <repo> · hold 逾時且有 STOP（<stop 值>）`，請使用者看一下。
   **上下文被壓縮過**：任何一次 `check` 印出 `reread=yes`（下面會多一行 `reread:` 說明），或對話開頭是壓縮摘要 → 先照「上下文被壓縮之後」做，再從剛才那一步繼續。
   **被停靠等待叫醒時**（見「停下等使用者」）：先 `check`，`round-running` 不是 `no` → 已經有輪次在跑（使用者在這裡說了「繼續」、你已先一步開輪），忽略這次喚醒，結束 turn；否則照常往下。
1. 寫 `.autoloop/main.json`：`bash $RR state sessionId=<開場第 0 步記下的 CLAUDE_CODE_SESSION_ID> round=<n>`（合併進檔案，`updatedAt` 由它補上）。這個檔只用 `bash $RR state` 寫，不用 python、heredoc 或 `printf >`：它和開輪走同一條允許規則，不必經過分類器。
2. 挑角色（照數字，不做判斷）：第 0 步 `check` 的 `open=[new:N waiting:N halt:N]`（它解析 NEEDS-USER：`new`＝還沒分流的 OPEN，`waiting`／`halt`＝決策輪分流過、標了 `- 等使用者：擋住 …`／`全停 …` 的 OPEN；`open=[missing]` 是檔案不存在，當作三個都是 0）。`new` > 0 → `decide`；`new` = 0 且 `halt` > 0 → **不開輪**，走「停下等使用者」（使用者只決定了一部分、全停的項目還在；開輪只會跑完 gate 再停一次）；否則 → `implement`（能不能開，先看第 7 步的表）。開場第一次先用 `grep -n 'OPEN' <NEEDS-USER>` 看一眼，確認 `check` 的數字對得上該 repo 的寫法；路徑不是 `docs/progress/` 下的 `NEEDS-USER.md`／`STATUS.md`／`PLAN.md` 就在 `env` 設 `LOOP_NEEDS_USER`／`LOOP_STATUS_FILE`／`LOOP_PLAN_FILE`。
3. **開輪**。先從第 0 步的 `check` 看出這輪預計做什麼，不讀文件、不自己 grep：
   - 實作輪：`next=`（PLAN 最上面一個 TODO 的 ID，BLOCKED 跳過）。`resolved=` 大於 0 時前面加「先套用 N 項 RESOLVED，」。`next=none` 就寫「PLAN 沒有可做的 TODO」，照常開輪（工作者會回報，第 7 步處理）。
   - 決策輪：`new-ids=`（還沒分流的 OPEN 項目 ID）。最多列 3 個，其餘寫「等 N 項」。
   這只是預告：工作者照檔案自己挑，實際做了什麼以第 4 步的摘要為準。

   接著呼叫 `set_session_title`（session_id `"self"`）把標題改成 `▶ loop <repo> · 第n輪 <實作|決策> <ID> 進行中 · 👤N`（見「側欄狀態」），再用 Bash **背景執行**：`bash $RR <role>`。然後結束這個 turn，說一句「第 n 輪（<實作|決策>）進行中：<第 3 步的內容>」，例如「第 7 輪（實作）進行中：T-04」、「第 8 輪（決策）進行中：分流 NU-010、NU-011」。工作者結束時你會自動被叫醒；在那之前不要輪詢、不要 sleep。
4. 被叫醒後，讀**最新一個** `.autoloop/logs/*.summary`（一行；欄位含 `subagents=[spawned:N bg:N killed:N]` 與 `dirty=yes|no`，工作者沒印狀態行時執行器已記成 `ERROR (no status line …)`）。需要細節時最多再讀該輪 `.json` 的 `.result` 前 20 行，**不要**把整個 JSON 讀進上下文。
5. 以檔案為準再查一次狀態：`bash $RR check`（`open`、`pending`、`dirty`、`stop`、`ctx`）；讀等你清單，和 `.autoloop/main.json` 的 `pending` 比對出新增的項目。摘要和檔案不一致時，照檔案。
6. 自己的上下文百分比看第 5 步 `check` 的 `ctx=`（它讀你這個 session 的 transcript 最後一筆 usage，近似值即可；`?` 是讀不到，當作未超標，摘要寫 `ctx=?`）。`ctx=` 以 20 萬 tokens 為 100%，不是模型的 100 萬視窗：Claude Code 的閒置壓縮（idle compaction，預設開啟，見官方 settings 文件的 `idleCompaction`）會把上下文達 `CLAUDE_CODE_IDLE_COMPACT_MIN_TOKENS`（預設 20 萬）、閒置約 1 小時的 session 壓縮成摘要。主 session 每次長輪次、每次停靠都會閒置這麼久，所以 20 萬才是它實際的上限。
7. 依下表決定：

| 狀況 | 動作 |
|---|---|
| CONTINUE，`open` 全為 0，上下文未超標 | 留一行摘要，回到 0 |
| `run-round.sh` 結束碼 76（HOLD） | 不算一輪，不留摘要；回到 0（會進入等待暫停標記） |
| `run-round.sh` 結束碼 77（MISMATCH） | skill 重新安裝過（版號或 build 和 `.claude/autoloop.json` 不同）：**通知並停**，標題 `⚠ loop <repo> · skill 已更新，請重跑 init`；告訴使用者重跑 `/autoloop init` 後開**新的** run session，本 session 做「收掉」（它載的是舊協定） |
| `halt` > 0，或工作者回 ASK_USER | **停下等使用者**：列出全停的項目、理由與 supervisor 建議，以及其他等使用者的項目；不開下一輪 |
| `waiting` > 0 且 `dirty=yes` | **停下等使用者**：工作樹有未提交的半成品，不能先做別的切片（repo 的開場腳本可能會直接續做那個還在等決定的項目） |
| `waiting` > 0、`halt` = 0、`dirty=no` | **不停**：留摘要，回到 0（實作輪做沒被擋的項目）。新分流的項目已由決策輪寫進等你清單，照第 8 步通知 |
| 工作者回 STOPPED 或 ERROR，原因是 PLAN 沒有可做的 TODO（全部 DONE 或 BLOCKED） | 有等使用者的項目 → **停下等使用者**，列出它們；沒有就說 PLAN 做完了，**通知並停** |
| 上下文 ≥ 75% | **通知並停**：說明「主 session 上下文約 xx%，建議開新 session 執行 `/autoloop run` 接續」。若同時有 AUTH 待決，**併成一則通知**。使用者說繼續 → `bash $RR state ctxNotified=true`，回到迴圈，之後每輪摘要加一句「上下文約 xx%，已超過 75%」；`ctxNotified` 是 true 就不再重複通知 |
| ERROR（含 `no status line`）或 STALLED，且 `dirty=yes`，且 `check` 的 `open` 為 `new:0` | 工作者沒交代就結束、工作樹留著沒人記錄的半成品（典型：把子代理丟到背景後結束回合，`subagents=` 的 `killed` 會大於 0）：**停下等使用者**，一句話寫明原因與 `subagents=`；不開下一輪（開了只會再花一輪寫停止記錄、再花一輪決策） |
| 其他 ERROR 或 STALLED 或 exit≠0 | 次數記在 `.autoloop/main.json` 的 `errStreak`（第 8 步寫）。第一次：留摘要，回到 0（工作者已寫停止記錄的話 `new` > 0，下一輪自然是決策輪；沒有的話下一輪開場檢查會停下並寫 NEEDS-USER）。**連續第二次**：通知並停 |
| STOPPED（STOP 檔） | 看 `check` 的 `stop=`：`user` → 走「收掉」；`decide`（決策輪殘留）→ 等 60 秒再開一輪，再 STOPPED 就通知並停；`resolve`／`run`／`supervisor`／`other` → 別人寫到一半留下的，不碰，通知並停 |
| INTERRUPTED | 是你自己 TaskStop 的 → 照使用者指令處理；否則通知並停 |
| `check` 的 `recent=` 有 `streak:N` 且 N ≥ 3 | **大局提醒，不停**：最近連續 N 個切片都不是產品項目（`LOOP_PRODUCT_IDS` 定義哪些 ID 是產品；沒設就不會有 `streak`）。`.autoloop/main.json` 的 `streakNotified` 不是 true → 發一則非停止通知 `[<repo>] 連續 N 個非產品切片（近5：產品x／其他y），看一下 PLAN 順序` 並 `bash $RR state streakNotified=true`；已經 true 就不重發。`streak` 回到 0 時 `bash $RR state streakNotified=` 清掉 |
| `denials > 0` | 摘要只列數量，不停。JSON 的 `permission_denials` 分不出是 auto 模式分類器擋的，還是 repo 自己的 hook（例如子代理的唯讀 Bash 白名單）擋的；唯讀指令（grep、git diff、node -e）被擋幾乎都是後者，屬 repo 的 TECH 問題。連續三輪都有時，把被擋的指令抄幾條給使用者看，**不要建議改任何 settings** |

8. **摘要固定一行**，等你清單有新增項目時，摘要下面再逐項列出新增的（一行一項，標題「新增等你的事」），並發一則非停止通知（見「通知」）；然後 `bash $RR state pending=<等你清單項數> errStreak=<這輪是 ERROR／STALLED／exit≠0 就是原值加 1，否則留空清掉>` 更新 `.autoloop/main.json`。摘要例如：
   `#7 implement 48s US＄0.11 CONTINUE — T-04 完成（dc5e64b）| OPEN=0 待你=3 近5=產品2/其他3 ctx=12%`
   每輪只留這一行，不要複述工作者的回報。欄位依序：輪次、角色（implement＝實作輪、decide＝決策輪）、工作者耗時、該輪 API 費用、工作者回報的 LOOP-STATUS、一句話、檔案核對結果（OPEN 數、等你清單項數、`check` 的 `recent=`：有 `LOOP_PRODUCT_IDS` 時寫 `近5=產品x/其他y`，沒設時照印前綴分布例如 `近5=OPS3 WF2`）、主 session 上下文百分比。工作者摘要的 `subagents=` 有 `killed` > 0 或 `dirty=yes` 時，一句話裡要提到；`queued=` 不是 `0s`（這輪先等了同機別的 repo 的實作輪，整機槽位見 RUNNER.md）就在耗時後面加 `（排隊 <n>m）`，不算停、不通知。

## 停下等使用者（停靠標記）

上表寫「停下等使用者」的情況，停下時多做一件事：放停靠標記並在背景等它消失，這樣不管決定是用 `/autoloop resolve` 寫的、還是在這個對話裡講的，loop 都會自己醒來，不需要任何人通知它。「通知並停」的其他情況（上下文超標、連續錯誤、STOP、INTERRUPTED、使用者說「停」）**不放**標記：那些不是寫一個決定就能解的。

1. 寫 `.autoloop/parked`，一行 `{"by":"run","session":"<開場第 0 步記下的 session id>","at":"<ISO>","reason":"<一句，例如 NU-010 halt>"}`。
2. 照「通知」發一則、標題改 `⏸`、`set_unread` true，在對話裡寫同樣的內容。
3. 用 Bash **背景執行** `bash $RR wait-parked`（標記消失回 0；24 小時後還在回 1），然後結束這個 turn。
4. 被叫醒後：結束碼 0（標記被移除：resolve 寫完了，或使用者在這裡回答後你自己刪的）→ `set_unread` false，回「每一輪」第 0 步，以檔案為準（第 0 步會先確認沒有輪次已在跑）。結束碼 1（24 小時到期、標記還在）→ 不通知、不留摘要，再做一次第 3 步。
5. 標記只由三方移除：resolve 寫完決定後、你在「使用者回答 AUTH 之後」寫完後、使用者說「繼續」或「收掉」時。不要因為別的原因刪它。

## 側欄狀態（讓使用者一眼看出在跑還是停了）

用 `set_session_title`（session_id "self"，不需核准）在每次狀態改變時改標題，格式固定：
- 開工或下一輪開始：`▶ loop <repo> · 第n輪 <實作|決策> <ID> 進行中 · 👤N`（ID＝「每一輪」第 3 步預告的項目：實作輪是 PLAN 的 ID，決策輪是第一個要分流的 NU，多項寫 `NU-010 等 3 項`，查不到就省略；👤N＝等你清單項數，用符號是為了不分語系都看得懂；0 就省略「· 👤N」）
- 等 resolve 寫入決定（暫停標記）：`⏳ loop <repo> · 等 resolve 寫入決定`
- 停下等使用者：`⏸ loop <repo> · 等你：<一句，例如 NU-011 AUTH / 上下文 31%>`
- 連續錯誤、停滯停下：`⚠ loop <repo> · <原因>`
- 收掉：`■ loop <repo> · 已結束（n 輪）`
停下等使用者時，另外呼叫 `set_unread`（session_id "self"，unread true）讓側欄出現藍點；使用者回話後呼叫 `set_unread` false 清掉。（工具在開場第 0 步已載入。）

**呼叫失敗時**（標題、藍點、通知都適用）：
- 被退回說缺參數，或回 `Session not found` → 檢查 `session_id` 是不是字串 `"self"`，改成 `"self"` 重試一次。工具未載入（壓縮後可能遺失）→ 照開場第 0 步重新 `ToolSearch` 後重試一次。
- 重試仍失敗 → 在這次回覆寫一行「側欄狀態更新失敗：<工具> <錯誤訊息>」，loop 照常進行；**下一次狀態改變時照常再呼叫**。一次失敗不代表這個工具從此不能用，不准從此停更標題、藍點或通知。
- 一個工具失敗不影響其他工具：改標題失敗，停下時的 `set_unread` 與 `PushNotification` 照樣要呼叫。

## 通知

用 `PushNotification` 工具（status proactive）。（開場第 0 步已載入。）訊息一行、200 字內、先講要做的事：
`[<repo>] loop 停：NU-002 AUTH 待決（建議 b 保留）· 上下文 34%，建議換 session`
兩種情況發：
- **停下等使用者**：一次停只發一則；等你清單有項目時，在訊息尾端加「另有 N 項待你（不擋 loop）」。
- **等你清單新增了項目、但 loop 繼續跑**：一輪最多一則，例如 `[<repo>] 新增待你：目視 P3-03 髮型截圖（共 4 項，loop 繼續）`。
停下時**每次停下都一定要呼叫**，不要自行判斷使用者在不在：使用者就在對話裡時工具會自己略過並回報「not sent」，那是正常結果。在對話裡也要把同樣的內容寫出來。

## 沒有桌面 app 工具時（純 CLI、其他環境）

開場第 0 步的 `ToolSearch` 查不到那些工具，就代表不在桌面 app：
- 標題與藍點：跳過。
- 自己的模型與強度：用 `ctx-usage.sh` 輸出的 `model=`、`effort=` 欄位代替 `get_session`。
- 通知：改用 `LOOP_NOTIFY_CMD` 環境變數（若有設，執行它並把訊息當第一個參數）；沒設就用系統通知：macOS `osascript -e 'display notification "<訊息>" with title "loop"'`，Linux `notify-send loop "<訊息>"`。都不可用就只在對話裡寫。
- 其餘流程完全相同。

## 上下文被壓縮之後

Claude Code 會把長對話換成摘要（閒置約 1 小時、上下文達 20 萬時的閒置壓縮最常見）。壓縮後 SKILL.md 原文還在，本檔只剩檔名，摘要會漏細節（例如標題的 `session_id` 一律是 `"self"`），只記在對話裡的東西也可能變形或不見。所以 loop 要用到的狀態都存在 `.autoloop/main.json`（只用 `bash $RR state` 寫），不靠對話記憶。看到 `reread=yes` 或壓縮摘要時，依序：
1. 用 Read 把本檔（run.md）整份重讀；SKILL.md 還在上下文裡，不用重讀。
2. 照開場第 0 步重新 `ToolSearch` 載入桌面 app 工具；`printenv CLAUDE_CODE_SESSION_ID` 重新取得 session id。
3. 用 Read 讀 `.autoloop/main.json`，以它為準恢復：`round`（輪次）、`heldDecision`（輪次進行中收到、還沒寫入的使用者決定，原文）、`errStreak`（連續錯誤次數）、`ctxNotified`（上下文超標已通知過）。摘要和它不一致時照檔案。
4. `bash $RR state compacted=<check 的 compacted>`，之後的 `check` 就回 `reread=no`。
5. 從剛才那一步繼續；這一輪的摘要加一句「上下文被壓縮過（第 n 次），已重讀協定」。不通知、不停。

## 使用者回答 AUTH 或插需求之後

使用者在這個對話裡回答，或提出新的需求（見「使用者指令」的「插需求」）。處理前先跑一次 `bash $RR check`（`reread=yes` 先照「上下文被壓縮之後」做）。**輪次正在跑**：`bash $RR state 'heldDecision=<使用者的原話，照抄不改寫>'` 存起來（整個參數用單引號包住，原話裡的 `'` 寫成 `'\''`），回一句「這輪結束後寫入」；被叫醒後以 `.autoloop/main.json` 的 `heldDecision` 為準先寫入，再挑下一輪的角色。沒有輪次在跑：照「寫入使用者的決定」（SKILL.md 最後）寫進 repo；**確認寫入成功**（該節第 5 步）之後才 `bash $RR state heldDecision=` 與 `rm -f .autoloop/parked`（若有，各自一個命令），然後回到迴圈（下一輪實作輪會把 RESOLVED 套用成 APPLIED；背景的停靠等待會因此醒來一次，第 0 步看到輪次已在跑就忽略）。**寫入失敗**（「被叫醒後先寫入」的情況也一樣）：STOP 與 `parked` 都留著，不回迴圈、不開輪：通知並停，標題 `⚠ loop <repo> · 寫入決定失敗`，照實說被退回的訊息與還在暫存區的路徑；使用者處理後說「繼續」，你從該節第 4 步重做，成功才刪 STOP 與 `parked`、回迴圈。使用者若已經用 `/autoloop resolve` 寫好決定、叫你「繼續」，就直接回到「每一輪」第 0 步，以檔案為準，不要重寫。

## 使用者指令

使用者說的任何話，處理前都先跑一次 `bash $RR check`，理由同上一節。

- **「停」**：不開下一輪；有輪次在跑就讓它做完，結束後留摘要，停下。
- **「立刻停」**：對背景的 run-round 用 TaskStop（它會把工作者整組殺掉並清理），再跑 `bash $RR sweep`，留摘要，停下。
- **「收掉」／「結束」**：立刻停 + sweep + `rm -f .autoloop/main.json .autoloop/parked` + 最後摘要（本次共幾輪、commit 範圍、剩餘 OPEN）。之後不再排任何輪次。
- **「繼續」**：`rm -f .autoloop/parked`（若有），回到「每一輪」第 0 步。
- **核准／不核准提案**（使用者回應等你清單裡的 `[核准] 提案 <ID> …`，例如「核准 OPS-14」「OPS-14 不要做」「OPS-14 核准，排在 P3-02 之後」）：照「使用者回答 AUTH 或插需求之後」的時機，用「寫入使用者的決定」裡「核准提案」的寫法寫入；回一句「已把 <ID> 插進 PLAN（<位置>）」或「已擱置 <ID>」。
- **插需求**（使用者在這裡提新的工作或規則修改，不是回答既有項目；不一定用這三個字）：內容照抄，你不評估、不補規格、不改 PLAN 或指令檔。只缺位置時用 AskUserQuestion 問一題：「下一輪就做（插到最上面）」／「目前最上面那項之後」／「排最後」；改規則不用問。使用者想先評估或討論，建議另開 session 叫 `/autoloop resolve`，這裡不寫。然後照「使用者回答 AUTH 或插需求之後」的時機，用「寫入使用者的決定」裡「使用者主動提的需求」的寫法寫進 NEEDS-USER；寫完回一句「已插入 NU-xxx（<位置>），下一個實作輪套用」。
- 使用者說要換 session：告訴他在新 session 執行 `/autoloop run`，新 session 會看到 `.autoloop/main.json` 並接手；本 session 做「收掉」。

## 鐵律

- 每輪只留一行摘要（等你清單有新增時加列新增項）；不讀整個 JSON；不讀大型歷史文件。
- 不改程式碼、不跑 gates、不 push、不建立排程任務、不改任何 settings。
- 不替使用者做 AUTH 決定，也不因為「看起來很明顯」就跳過通知。
- 使用者說話、被叫醒，處理前都先 `check`；`reread=yes` 就先重讀本檔。loop 要記的狀態只存在 `.autoloop/main.json`，不靠對話記憶。
- 桌面 app 工具的 `session_id` 一律是 `"self"`；標題、藍點、通知失敗只照「側欄狀態」的復原規則處理，之後每次狀態改變都照常呼叫，不因為失敗過就不再呼叫。
- 一個 repo 同時只有一個主 session、一個工作者；`.autoloop/round.pid` 回 BUSY 就等，不強殺。
- 等暫停標記只用 `bash $RR wait-hold`（它定義逾時）；逾時只在 `stop=no` 時清掉它，從不清 STOP、不動工作樹、不刪別人的標記。
- 每輪的 Bash 呼叫只有 `bash $RR check`、`bash $RR state …`、`bash $RR <role>`、`bash $RR wait-hold`／`wait-parked` 五種，都照字面寫、不加前綴，全部落在同一條允許規則內；不自己 grep 進度檔、不另外跑腳本（開場的一次性檢查、寫入決定與收掉時的 `rm`、TaskStop 不在此限）。
- 不替代理把新項目排進 PLAN：提案要使用者核准才進去；大局提醒只通知一次，不停 loop、不改 PLAN 順序。
- 門檻、模型、停滯時間都是 `run-round.sh` 與本協定的參數，不在對話裡臨時改。

