# host 能力表：Claude Code

init、run、resolve、audit 是互動 session。協定文件（`run.md`、`run-start.md`、`resolve.md`、`init.md`、`audit.md`、`SKILL.md`）只寫能力名，用 `〔…〕` 標出；在這個 host 上照下表的「做法」做。「沒有時」是那個工具查不到（例如純 CLI、headless，沒有桌面 app 的工具）時的做法；欄位寫「—」的能力一定有。

這份表在子指令開場和上下文被壓縮之後，和協定文件一起整份讀進來，用到時不必再查。

| 能力 | 做法 | 沒有時 |
|---|---|---|
| 〔辨識 host〕 | `bash <assets>/ctx-usage.sh` 印 `host=claude-code`（看環境變數 `CLAUDE_CODE_SESSION_ID`／`CLAUDE_CODE_ENTRYPOINT`）；`check` 也印同一個 `host=` | — |
| 〔載入工具〕 | 下面用到的桌面 app 工具是延後載入的，不先載入就不能呼叫：`ToolSearch` 查 `select:mcp__ccd_session_mgmt__get_session,mcp__ccd_session_mgmt__set_session_title,mcp__ccd_session_mgmt__get_usage,mcp__ccd_sidebar__set_unread,PushNotification`；resolve 那一組是 `select:mcp__ccd_session_mgmt__get_session,mcp__ccd_session_mgmt__list_sessions,mcp__ccd_session_mgmt__send_message,mcp__ccd_session_mgmt__set_session_title` | 查不到 → 純 CLI：凡是寫「桌面 app 工具」的能力都照「沒有時」做 |
| 〔自己的 session id〕 | `printenv CLAUDE_CODE_SESSION_ID`：寫進檔案的 id（`main.json` 的 `sessionId`、STOP 與 `parked` 的 `session=`） | 寫 pid |
| 〔app session id〕 | 桌面 app 工具 `get_session`（`session_id` 傳字串 `"self"`）的 `sessionId`（`local_…`）：存進 `main.json` 的 `appSessionId`，resolve 靠它〔叫醒主 session〕 | 空的（`appSessionId=`） |
| 〔自己的模型與強度〕 | 桌面 app 工具 `get_session`（`"self"`）的 `model`；強度 `printenv CLAUDE_EFFORT`（low／medium／high／xhigh／max；上下文裡的 `<reasoning_effort>` 數字沒有對應表，不要拿它推斷） | `bash <assets>/ctx-usage.sh` 的 `model=`、`effort=` |
| 〔量上下文〕 | 桌面 app 工具 `get_usage`（`"self"`）的 `context.tokensUsed`（token 數，不是 `percentUsed`：百分比的分母會隨自動壓縮設定變），帶成 `next --ctx <n>`；工具回 unavailable 就帶 `--ctx none`（`check` 的 `window-tool=yes` 時 `next` 沒帶 `--ctx` 會回 `need-ctx`） | 不帶 `--ctx`：`next` 用 `check` 的 `ctx=`（transcript 裡最近一次請求的 token 數） |
| 〔提問〕 | `AskUserQuestion`：有選項的提問，建議的放第一個標「（建議）」，選單內建「其他」 | headless：問不了，照各協定寫的 headless 做法；互動但沒有這個工具 → 文字列出選項，請使用者回覆編號 |
| 〔改標題〕 | 桌面 app 工具 `set_session_title`，`session_id` 一律傳字串 `"self"` | 跳過 |
| 〔設未讀〕／〔清未讀〕 | 桌面 app 工具 `set_unread`（`"self"`），`true`／`false`：側欄的藍點 | 跳過 |
| 〔推播〕 | `PushNotification`（status `proactive`），一行、200 字內；人在 app 前工具回「not sent」是正常的，不要自己判斷使用者在不在 | `LOOP_NOTIFY_CMD`（有設就執行它，訊息當第一個參數），沒設就用系統通知（macOS `osascript -e 'display notification "<訊息>" with title "loop"'`，Linux `notify-send loop "<訊息>"`），都不可用就只在對話裡寫 |
| 〔工具失敗〕 | 桌面 app 工具缺參數或回 `Session not found` → `session_id` 改成字串 `"self"` 重試一次；回「工具未載入」→ 重做〔載入工具〕再試一次 | — |
| 〔背景執行〕 | Bash 工具帶 `run_in_background`：指令結束時自動叫醒這個 session，在那之前不輪詢、不 sleep | — |
| 〔停背景工作〕 | 對那個背景指令用 `TaskStop`（run-round 會把工作者整組殺掉並清理） | — |
| 〔查 session〕 | 桌面 app 工具 `get_session`，傳那個 session 的〔app session id〕（`local_…`）：回傳它的標題、是否封存；回 `Session not found` 或已封存就是不在。要列出 session 時用 `list_sessions`，找 cwd 是這個 repo、標題以 `▶`／`🚦`／`⏸`／`⚠`／`✓`／`■` `loop` 開頭、最近活動的那個。寫進檔案的〔自己的 session id〕（不是 `local_…`）這兩個工具不認 | 無法確認：問使用者那個 session 還開著沒 |
| 〔叫醒主 session〕 | 桌面 app 工具 `send_message`，對象是 `main.json` 的 `appSessionId`（`local_…`） | 請使用者自己切回主 session 說「繼續」 |
| 〔壓縮〕 | 只有使用者在該 session 打 `/compact`；session 自己和別的 session 都做不到。壓縮本身不開 turn，壓完要等使用者說話 | — |
| 〔查官方文件〕 | `WebFetch`／`WebSearch` 讀平台官方的模型總覽與 effort 說明 | 無法連網或被拒：推測，並在選項說明與報告裡標明「未查到官方說明，推測」 |
| 〔允許規則〕 | repo 的 `.claude/settings.json` 的 `permissions.allow` 加 `"Bash(bash <assets 的文字路徑>/run-round.sh *)"`。Claude Code 的 Bash 規則對**整條指令字串做前綴比對**，必須和實際送出的指令開頭一模一樣：一律照字面送 `bash <assets>/run-round.sh …`（含 `bash `、不展開 `~`、前面不加 `cd` 或環境變數）。舊形式（沒有 `bash ` 前綴）換掉、不要兩條並存；已有內容就合併，不動其他鍵。新 repo 另加 `"effortLevel": "high"`、deny `git push`、只預先允許明確列出的安全指令 | 請使用者在第一輪手動核准並選「總是允許」 |
| 〔子代理定義檔〕 | `.claude/agents/<名>.md`（reviewer、decider、explorer；有畫面的 repo 另有 visual-qa）。frontmatter：`name`、`description`、`model`、`effort`、`tools`（唯讀子代理只給讀取工具） | — |
| 〔指令檔〕 | `AGENTS.md`；有 `CLAUDE.md` 時它優先、`AGENTS.md` 不會被讀（兩個都有就要合併） | — |
| 〔skill 位置〕 | repo 層 `.claude/skills/autoloop/assets`（相對 repo 根目錄）；使用者層 `~/.claude/skills/autoloop/assets`（**寫 `~`，不要展開成 `/Users/...`**） | — |
| 〔agent CLI〕 | 工作者用的 `claude`：預設 `~/.local/bin/claude`（`CLAUDE_BIN` 可改）；沒有就給 `curl -fsSL https://claude.ai/install.sh \| bash`；`claude auth status` 的 `loggedIn` 要是 true（否則請使用者在終端機執行 `claude` 登入，憑證由使用者親自處理）。**扣哪一邊的陷阱**：從桌面 app 的 session 開的工作者繼承 `CLAUDE_CODE_ENTRYPOINT=claude-desktop`，`claude` 看到它就用 claude.ai 訂閱登入、不用環境裡的 `ANTHROPIC_API_KEY`（2.1.340 實測；終端機沒有這個變數，在終端機測會以為金鑰有效；`apiKeySource` 兩種情況都寫 `ANTHROPIC_API_KEY`，不能拿來判斷）。要走金鑰就設 `LOOP_WORKER_AUTH=api-key`（轉接檔拿掉那個變數），要確定扣訂閱就設 `subscription`（拿掉金鑰變數）；`check` 的 `worker-auth=` 與摘要的 `auth=` 看實際扣哪邊 | — |
| 〔headless〕 | 沒有 `AskUserQuestion` 的 session（例如 `claude -p`） | — |
