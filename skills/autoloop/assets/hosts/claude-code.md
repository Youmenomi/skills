# host 能力表：Claude Code

init、run、resolve、audit 是互動 session。它們在哪個 host 上跑，就用那個 host 的工具做下面這些事。這份表是 Claude Code（桌面 app 與 CLI）的做法；`run.md`、`run-start.md`、`resolve.md`、`init.md`、`audit.md` 目前直接寫這些工具名稱，換別的 host 時照 RUNNER.md 第 3 節與這張表的格式另寫一份 `hosts/<名>.md`。

| 能力 | 做法 | 沒有時 |
|---|---|---|
| 認出自己是這個 host | 有 `ToolSearch` 工具；環境變數 `CLAUDE_CODE_SESSION_ID` | — |
| 自己的 session id | `printenv CLAUDE_CODE_SESSION_ID`（寫進 `main.json` 的 `sessionId`、STOP 的 `session=`） | 寫 pid |
| 桌面 app 的 session id | `get_session`（`"self"`）的 `sessionId`（`local_…`，resolve 叫醒主 session 用） | 不叫醒，請使用者自己回主 session 說「繼續」 |
| 等一輪結束 | 背景 Bash 執行 `bash $RR <角色>`，結束時自動叫醒 | — |
| 停一輪 | 對背景的 run-round 用 `TaskStop` | 寫 STOP（`by=run …`），再終止 `.autoloop/round.pid` 的執行器 |
| 有選項的提問 | `AskUserQuestion` | 文字列出選項，請使用者回覆編號 |
| 自己的模型與強度 | `get_session`（`"self"`）的 `model`；`printenv CLAUDE_EFFORT` | `ctx-usage.sh` 的 `model=`、`effort=` |
| 自己的上下文 % | `get_usage`（`"self"`）的 `context.percentUsed`，帶給 `next --ctx`（`check` 的 `window-tool=yes`：桌面 app 沒帶會回 `need-ctx`） | `ctx-usage.sh`（要設 `LOOP_CTX_WINDOW` 才有百分比） |
| 被壓縮過 | `check` 的 `reread=yes`（`agents/claude-ctx.sh` 數 transcript 裡的 `compactMetadata`） | — |
| 標題、藍點、推播 | `set_session_title`、`set_unread`（`"self"`）、`PushNotification` | `LOOP_NOTIFY_CMD`，沒設就用系統通知（macOS `osascript`、Linux `notify-send`），都沒有就只在對話裡寫 |
| 叫醒另一個 session | `send_message`（resolve 寫完決定後叫醒停著的主 session） | 請使用者自己切回去說「繼續」 |
| 允許規則 | `.claude/settings.json` 的 `permissions.allow` 加 `Bash(bash <assets>/run-round.sh *)`：對整條指令字串做前綴比對，開頭必須和送出的指令一模一樣 | 請使用者在第一輪手動核准並選「總是允許」 |
| 子代理定義檔 | `.claude/agents/<名>.md`（frontmatter：`name`、`description`、`model`、`effort`、`tools`） | — |
| skill 安裝位置 | 使用者層 `~/.claude/skills/autoloop`、repo 層 `.claude/skills/autoloop` | — |
| 壓縮上下文 | 只有使用者在該 session 打 `/compact`；壓完不會自己開 turn | — |
