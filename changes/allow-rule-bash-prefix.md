---
type: patch
tested: 2、18、30、38、43、45、49、50、57、58、70（腳本層全部，70 是新增的 state 情境）；另以 `claude -p --permission-mode default --settings` 實測：`Bash(<路徑>/run.sh *)` 對不上 `bash <路徑>/run.sh check`（要求核准），`Bash(bash <路徑>/run.sh *)` 直接放行
untested: init 寫新規則、逐字核對、換掉舊形式（session 層，要真人開 `/autoloop init`）；run 主 session 每輪用 `state` 寫 main.json、開輪不經分類器（session 層，要真人開 `/autoloop run`）
---
允許規則改成和實際呼叫一致：Claude Code 的 Bash 規則對整條指令字串做前綴比對，run／resolve 送出的是 `bash <assets>/run-round.sh …`，init 卻寫 `Bash(<assets>/run-round.sh *)`，從來沒有匹配過，開輪一直是 auto 模式的分類器臨場放行（cloudtick 第 72 輪被拒而停下）。init 改寫 `Bash(bash <assets>/run-round.sh *)`，寫完逐字核對規則與指令開頭（auto 模式下試跑通過不能證明規則有效），重跑 init 時把舊形式換掉並說明。`run-round.sh` 新增 `state <key>=<value>…`：合併寫入 `.autoloop/main.json`（數字、布林、`key=` 刪除，自動補 `updatedAt`，暫存檔改名），不開輪、不看標記；run 主 session 的三處 main.json 寫入（每輪開頭、等你清單 `pending`、`streakNotified`）都改用它，和開輪落在同一條規則內，不再用 python heredoc。run.md 規定每次呼叫都照字面寫成 `bash $RR …`，前面不加 `cd`、環境變數或其他指令。
