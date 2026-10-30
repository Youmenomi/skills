---
type: patch
tested: 82（next-cases.sh 新增 3 項：記下 compacted 後的第一行摘要註明「上下文被壓縮過（第 1 次）」並記 `notedCompacted`、下一行不重複、`--start` 從本 session 的 transcript 取壓縮次數；共 71 項全過）
untested: decide.md／SKILL.md／implement.md 的套用規則（session 層與工作者層：要有決策輪自己決定的項目、使用者決定寫入、以及 PLAN 沒有 TODO 只剩 RESOLVED 的實作輪，下次跑 loop 時看）；park／stop 的 `then:` 重申推播照發（session 層）
---
case 79、81 測出的三件事。(1) 壓縮後的摘要註記改由 `next` 加：`main.json` 的 `compacted` 比 `notedCompacted` 大時，摘要的備註欄加「上下文被壓縮過（第 n 次），已重讀協定」並記下 `notedCompacted`；run.md「上下文被壓縮之後」第 5 步不再要主 session 自己加（79、81 都沒加）。順手修一個漏洞：`--start` 原本沿用前一個 session 留在 `main.json` 的 `compacted`，新 session 的壓縮次數要超過它才會 `reread=yes`；現在開場改記本 session transcript 的次數。(2) case 81 壓縮後再停靠時主 session 自己判斷「使用者在看」而沒推播、沒 `set_unread`；run.md 本來就規定照發、由工具判斷，`next` 的 park／stop `then:` 現在把這句寫在動作旁邊。(3) case 79 白跑一輪：決策輪自己決定的項目（TECH 與 AUTH 的保守選項例外）照舊改 RESOLVED，實作輪沒順手改 APPLIED，PLAN 做完後 `next` 為了套用它開了一輪，被 repo 的開場腳本以「PLAN 沒有 TODO」擋下並寫了停止記錄。改成：決策輪把決定寫進 PLAN 後直接 APPLIED（BLOCKED 的改回 TODO）；「寫入使用者的決定」決定當場全部落地時也直接 APPLIED，只有 `需求：`、PLAN 在停止清單裡、改規則這類要實作輪做的才留 RESOLVED；實作輪開場腳本只因「PLAN 沒有 TODO」而擋、卻有 RESOLVED 時，先套用並 commit、再檢查一次，仍沒有 TODO 就回 CONTINUE，不寫停止記錄。
