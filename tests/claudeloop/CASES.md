# claudeloop 驗證清單

claudeloop 的工作者是桌面 app 的 session，沒辦法像 autoloop 那樣用假的 `claude` 在沙盒裡跑；下面的情境都要在 app 裡用真的 session 驗。每項記：日期、結果、備註。`loop.sh` 本身的子指令可以在任何 repo 對任何 session 試（情境 1–4）。

## 已驗（2026-10-15，skills repo，主 session 用 Fable，工作者用 haiku/low）

| # | 情境 | 結果 |
|---|---|---|
| 1 | `loop.sh find "<標題>"`：用 app 的標題在 `claude agents --json` 找到 CLI session id、pid、status | 通過（中文標題要先把 argv 解成 UTF-8，已修） |
| 2 | `loop.sh status <sid>`：從 transcript 取最後一行 `LOOP-STATUS` | 通過 |
| 3 | `loop.sh usage <sid>`：transcript 的 usage 加總 | 通過（12 turns、877k tok，cache read 佔大宗） |
| 4 | `loop.sh watch` 對已完成的工作者：第一次取樣就 exit 0 | 通過 |
| 5 | 主 session 用 `start_session`（fresh、同資料夾、haiku、low、auto）開工作者 | 通過；回傳 app id `local_…`，和 CLI id 不同 |
| 6 | 工作者把 `sleep 90` 丟背景後結束回合 → 主 session **立刻**收到「結束回合」通知，列表 status=idle | 通過（所以回合結束 ≠ 做完，主 session 只認 LOOP-STATUS 行） |
| 7 | 背景指令結束後工作者被叫醒、做完第 2–4 步 | 通過（bg-done 14:55:24） |
| 8 | 工作者用 SendMessage 傳訊息給主 session（兩邊都 auto 模式）| 通過，主 session 在 turn 中間收到，未被扣住 |
| 9 | `get_usage self`：方案額度百分比 + 自己的上下文百分比 | 通過 |
| 10 | `get_session <工作者 app id>`、`list_sessions {linked:true}`：有 model、effort、permissionMode、parentSessionId，**沒有** CLI id | 通過（所以 join key 是標題） |
| 11 | app 的每個 session 都有自己的程序群組；Bash 工具的指令又在另一個群組 | 通過（`ps -o pgid`） |
| 12 | `start_session` 的模型上限管不管 session 裡的 Agent 子代理：haiku/low 的 session 用 Agent 開 opus/high 子代理 | 不管（2026-10-16）：子代理 transcript 的 `message.model` 是 claude-opus-5-5，子代理殼層 `CLAUDE_EFFORT=high`，母 session 是 low。所以 reviewer＝顧問的設定在工作者裡開得出來 |
| 13 | 主 session 在被「側 session 結束」事件叫醒的回合呼叫 `start_session` | **被拒**（2026-10-17）：「只有使用者親口在這裡說的話才能開 session」。被「背景指令完成」叫醒的回合一樣被拒；被別的 session 的訊息或任務啟動的回合也一樣（實驗 2、3 的工作者因此開不了 session）。**這就是設計改成長命工作者的原因** |
| 14 | 被事件叫醒的回合用 `SendMessage` 派工給閒置的工作者 | 通過：工作者的回合立刻開始、做完、主 session 收到結束通知 |
| 15 | 被事件叫醒的回合對閒置工作者 `clear_session`（auto 模式） | 通過，沒有跳核准。使用者正開著那個 session 的畫面時會被拒（「the user has it open on screen」），run 的派工步驟對此有退路 |
| 16 | 洗過之後再派工：對話是不是空的、CLI session id 有沒有變 | 對話空白（工作者回 `prior=no`）；CLI id 與 pid 都變了（91b99b99→0696dcef），標題與 app id 不變，`loop.sh find` 照常、`status --since` 只看這輪 |
| 17 | 弱 session 開強 session 會不會被降級（工具說明如此） | **未測到**：要測得在弱模型的 session 裡由使用者親口叫它開；兩次用訊息或任務叫它開都被情境 13 的規則擋下。目前當保險處理（init 建議主 session 用最強組合，run 開場核對） |

## 未驗（下次在真的 repo 跑 `/claudeloop run` 時逐項勾）

| # | 情境 | 怎麼驗 |
|---|---|---|
| 20 | `loop.sh watch` 的 exit 10：工作者沒寫 LOOP-STATUS 就閒置 | 工作者 prompt 故意不寫狀態行 |
| 21 | exit 124 停滯：工作者卡在一條不吃 CPU 的前景指令 | `--stall 120`，工作者跑 `sleep 600` |
| 22 | exit 125 超過 token 上限 | `--tokens 1000` |
| 23 | exit 3：使用者手動 archive 工作者 | 開工後在側欄 archive 它 |
| 24 | 工作者剛開、列表還沒出現時 watch 不會誤判（6 次 20 秒的寬限）| 正常開輪觀察 watch 的前兩分鐘 |
| 25 | `stop_session` 工作者後，它正在跑的 Bash 子程序有沒有死；`sweep` 補殺 | 工作者跑 `tail -f /dev/null`，立刻停 |
| 26 | 洗上下文被拒（使用者開著工作者畫面）時照樣派工、摘要註明「未洗上下文」，下一輪再洗 | 開著工作者的畫面等下一輪 |
| 27 | 連續 20 輪以上無人干預，主 session 每輪都被叫醒 | 用 tests/loop/harness 那種假 gate 的 repo 跑一晚 |
| 28 | 顧問輪：`brief.md` 40 行內、`## 題目` 格式能直接變 AskUserQuestion | 造一個 AUTH 的 OPEN 項目 |
| 29 | 不擋流程：waiting>0 時 loop 繼續，使用者稍後在主 session 回答，主 session 在輪間寫入 | 同上 |
| 30 | 換代：上下文到門檻 → 停下、通知請使用者開新 session；新主 session 接手後舊的下次醒來 archive 自己開的工作者與顧問、停 | `CLOOP_CTX_MAX=1` 強迫換代 |
| 31 | 接手：人類開新 session 跑 `/claudeloop run`，舊主 session 15 分鐘內有活動 → 問接手；新主 session 開自己的工作者與顧問 | 開兩個 run |
| 32 | 工作者模型比主 session 高時會不會被降級（情境 17 的正式驗法）：在一個 sonnet 的 session 裡由使用者親口叫它 `start_session` 一個 opus/high 的 session，看對方 transcript 的 `message.model` | 使用者自己做一次 |
| 42 | 長命工作者連續多輪：每輪洗後派工，`loop.sh watch --since` 不會被上一輪的狀態行騙到 | 情境 27 一起驗 |
| 43 | 派工訊息送達但工作者拒收或扣住（權限模式不同）→ 主 session 當 ERROR、不重送超過一次 | 把工作者改成 default 模式 |
| 33 | 插需求：工作者在跑時說「插需求」，輪間寫入 NU 項目，下一輪套用成 PLAN 項目 | |
| 34 | 「立刻停」：stop_session + TaskStop 看門狗 + sweep，半成品留給下一輪開場 | |
| 35 | PushNotification 在使用者不在時真的推到手機 | 關掉 app 視窗等停下 |
| 36 | 從 autoloop 的 repo 遷移：init 的「從 autoloop 遷移」路徑，`.autoloop/` 與 `.claude/autoloop.json` 不動 | 在 slots-daggers 或 cloudtick 跑 init |
| 37 | 新項目只能提案：工作者把新發現的工作寫進切片記錄 `## 提案` 與等你清單 `[核准]` 行，PLAN 不變 | PLAN 項目的目標裡埋一個「順便會發現」的缺口（同 autoloop 情境 60） |
| 38 | 核准提案：主 session 說「核准 <ID>」後在輪間插進 PLAN；「不要做」移到 `## 擱置提案` | 37 之後 |
| 39 | 大局提醒：`CLOOP_PRODUCT_IDS` 設了、連續 3 個非產品切片 → 一則通知、`state.streakNotified`，不停 | 先放三個 `OPS-0x.md` 切片記錄 |
| 40 | 顧問對話保留：簡報有題目時 `state.advisorHold`，決定寫入前不洗顧問的對話，使用者可到顧問 session 追問 | 情境 28 一起驗 |
| 41 | 顧問可證偽核對：選項缺「達成判準／沒達到」或「最可能錯在哪」時顧問補寫，補不出的標記錄用 | NEEDS-USER 放一個驗收條件永遠成立的 OPEN 項目（例如「CPU 峰值 ≤ 核心數」） |

`loop.sh check` 的 `recent=`、`agents=` 兩個欄位已在沙盒以腳本驗過（和 autoloop 情境 57、58 同一組資料，用 `CLOOP_*` 變數）。
