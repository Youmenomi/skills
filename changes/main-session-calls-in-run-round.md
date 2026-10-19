---
type: patch
tested: 2、18、30、38、43、45、49、50、57、58、70（腳本層全部）、71、72、73（新增：wait-hold、wait-parked、check 的 next／new-ids／resolved／ctx，含在真 session 的 Bash 裡核對 ctx= 與 ctx-usage.sh 的 pct= 相同）
untested: run 主 session 每輪只呼叫 `bash $RR check|state|<role>|wait-hold|wait-parked`、hold／parked 等待改走子命令、init 搬了角色段後的選模型流程（session 層，要真人開 `/autoloop run`／`init`）；50、43 改回後真開輪的部分沒跑
---
主 session 每輪的 Bash 呼叫全部收進 `run-round.sh`，落在同一條允許規則 `Bash(bash <assets>/run-round.sh *)` 內：新增 `wait-hold`（等 `.autoloop/hold` 消失回 0；從開始等起算、10 分鐘沒更新或共等 60 分鐘回 1，只回報不刪標記）與 `wait-parked`（等 `.autoloop/parked` 消失，24 小時回 1），取代 run.md 裡兩段內嵌的 bash 等待迴圈；`check` 多印 `next=<PLAN 最上面的 TODO>|none`（新增 `LOOP_PLAN_FILE`）、`new-ids=[還沒分流的 OPEN ID]`、`resolved=N`、`ctx=<主 session 上下文百分比>|?`（內部呼叫 `ctx-usage.sh`），run.md 的開輪預告與上下文門檻改讀這些欄位，不再手寫 grep 或另外跑腳本，每輪第 0 步與第 2 步只跑一次 `check`。順手修 `check` 解析 NEEDS-USER 時 `$1` 被後續比對清掉的問題（新欄位才用到）。兩個 skill 的 frontmatter description 縮到 150–180 字（只留什麼時候觸發、子指令各是什麼；它們載進每個 session 的 system prompt）；SKILL.md 的「角色與模型需求」角色描述與對照方法搬進各自的 `init.md`（只有 init 選模型時要讀），SKILL.md 留一行指向與 env 鍵名。沙盒的允許規則改成和 init 一致的 `bash ` 前綴形式。
