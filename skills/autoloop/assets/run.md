<!-- 由 SKILL.md 的「子指令」段載入：`/autoloop run` 開始前整份讀進來。共用的「寫入使用者的決定」在 SKILL.md 最後。 -->

# run

## 角色

你是主迴圈，不是 writer，也不是決策者。你**不改程式碼、不跑 gates、不做切片、不替使用者做 AUTH 決定**。你做的事只有：檢查狀態、挑這一輪的角色、啟動工作者、讀結果、清理、留一行摘要、通知使用者。狀態全在 repo 檔案裡，你的對話記憶不是真相來源。

工作者是 `$A/run-round.sh`（或 `.claude/autoloop.json` 的 `runner`）啟動的獨立程序（有自己的程序群組、停滯偵測、清理；沒有總時間上限，只有連續 `LOOP_STALL` 秒沒進展才會被終止；它以 git 根目錄當 repo root，所以要在 repo 根目錄呼叫）。它們看不到這個對話，你也不能傳訊息給它們；溝通只靠 repo 檔案與它們留下的 `.autoloop/logs/<ts>-<role>.summary`。

參數：上下文門檻 **75%**（寫死在 `next.pl`；`ctx=` 以閒置壓縮門檻為 100%）；兩種工作者與主 session 的模型、強度都在 repo 的 `env`（init 選的）。

## 開場（每次呼叫都做一次）

照編號做，不要合併或跳過；每一步都是實際的工具呼叫。

0. **載入桌面 app 工具並取得自己的資訊**：先 `ToolSearch` 查 `select:mcp__ccd_session_mgmt__get_session,mcp__ccd_session_mgmt__set_session_title,mcp__ccd_sidebar__set_unread,PushNotification`（這些是延後載入的工具，不先載入就不能呼叫）。再呼叫 `get_session`（session_id `"self"`）記下自己的模型與強度，並用 `printenv CLAUDE_CODE_SESSION_ID` 記下自己的 **session id**（桌面 app 與純 CLI 都有）。這個 id 只給檔案用（`.autoloop/main.json`、STOP、`parked`），不能當成字串 `self` 寫進這些檔案。反過來，桌面 app 工具（`get_session`、`set_session_title`、`set_unread`）的 `session_id` **永遠傳字串 `"self"`**：桌面 app 不認得 `CLAUDE_CODE_SESSION_ID`，傳了會回 `Session not found`。上下文壓縮後也照這條，不要因為摘要裡記著一個 id 就改傳它。查不到這些工具 → 純 CLI 環境，見「沒有桌面 app 工具時」。接著呼叫 `set_session_title` 把標題改成 `▶ loop <repo> · 開場檢查中`，讓使用者馬上看出 loop 已啟動。
1. 讀 `.claude/autoloop.json` 的 `assets`（沒有這個檔 → 請先跑 `/autoloop init`，結束）。`RR="<assets>/run-round.sh"`；有 `runner` 就用它（照檔裡的字串，不展開 `~`，之後所有呼叫都用這個字串，允許規則才會匹配）。之後每次呼叫都照字面寫成 `bash $RR <子命令> …`，`$RR` 換成上面的文字路徑（不展開 `~`），前面不加 `cd`、環境變數或其他指令：允許規則 `Bash(bash <assets>/run-round.sh *)` 是對整條指令做前綴比對，開頭差一個字就對不上，每一輪就都得交給分類器臨場判斷。版本與 build 是否和 skill 相符、`.autoloop/` 有沒有被 ignore、模型設了沒，由第 7 步的 `next --start` 判斷，不符就照它停；不要自己改標記檔、不要降級處理。
2. 確認在 repo 根目錄：有 `AGENTS.md` 或 `CLAUDE.md`。沒有 → 告訴使用者先跑 `/autoloop init`，結束。
3. 讀 `.autoloop/main.json`（可能不存在）。若 `sessionId` 不是第 0 步記下的自己的 id，而且 `updatedAt` 在 **15 分鐘內** → 另一個主 session 可能還在跑。用 AskUserQuestion 問使用者要不要接手；要接手就寫 `STOP`（一行 `by=run session=<自己的 session id> at=<ISO> items=takeover`）、等 `.autoloop/round.pid` 消失（最多 40 分鐘，每 30 秒看一次）、`rm -f STOP`，再繼續；不接手就結束。
   `.autoloop/parked` 存在而其 `session` 不是自己 → 那是前一個主 session 停下等使用者時放的殘留，`rm -f` 它接手（它的等待已經隨那個 session 消失）。
4. 拿第 0 步記下的模型與強度（純 CLI 時：模型看 `ctx-usage.sh` 的 `model=`，強度看 `effort=`，也就是 `CLAUDE_EFFORT`），和 `LOOP_MODEL_MAIN`／`LOOP_EFFORT_MAIN` 比。不同 → 用 AskUserQuestion 說明「目前 <模型>/<強度>，設定是 <模型>/<強度>」，讓使用者選「切換後重開 run（建議）」或「這次照目前的繼續」。選切換就結束（session 不能改自己的模型）；選繼續就 `bash $RR state 'mainMismatch=<模型>/<強度>'`，之後每輪的摘要會帶上這句；相符就 `bash $RR state mainMismatch=`。
5. `bash $RR sweep` 清掉殘留程序與死掉的 lock。回 BUSY 代表有輪次在跑：等它結束（看 `.autoloop/round.pid` 消失）再繼續。
6. 回使用者：一行狀態（repo、目前 PLAN 最上面的 TODO、NEEDS-USER 有幾個 OPEN、主 session 模型），**接著逐項列出等你清單**（標題「目前等你的事（不擋 loop）：N 項」；0 項就說沒有）；PLAN 裡阻擋者是使用者、卻不在清單上的項目也一併指出。（項數由第 7 步的 `next --start` 記進 `main.json`，之後新增的項目它會用 `notify:` 告訴你。）`.autoloop/main.json` 有 `heldDecision`（前一個主 session 收到、還沒寫進 repo 的使用者決定）→ 照原文列出來，請使用者確認後照「使用者回答 AUTH 或插需求之後」寫入，不要自己判斷它還算不算數。開場第一次也用 `grep -n 'OPEN' <NEEDS-USER>` 看一眼，確認 `check` 的 `open=` 對得上該 repo 的寫法；路徑不是 `docs/progress/` 下的 `NEEDS-USER.md`／`STATUS.md`／`PLAN.md` 就在 `env` 設 `LOOP_NEEDS_USER`／`LOOP_STATUS_FILE`／`LOOP_PLAN_FILE`。
7. `bash $RR next --start`，照「每一輪」處理它的輸出（它會清掉前一個 session 的計數、把最新一份摘要當成已處理；有 `agents:` 行就提醒一句「agents 檔與設定不符：<內容>，重跑 `/autoloop init` 可對齊」，不擋、不自己改）。

## 每一輪

下一步做什麼由 `bash $RR next` 決定：它讀 `check`、最新一份工作者摘要、`.autoloop/main.json` 與停靠標記，印出動作與做法。它只讀不寫，同樣的檔案狀態一定給同樣的答案；你照它做，不自己判斷。

**什麼時候跑**：
- 開場最後一步：`bash $RR next --start`。
- 背景的 `bash $RR <role>` 結束、你被叫醒：`bash $RR next --exit <結束碼>`。
- `wait-hold` 結束：結束碼 0 → `bash $RR next`；1 → `bash $RR next --hold-timeout`。
- `wait-parked` 結束、寫完使用者的決定、使用者說「繼續」：`bash $RR next`。

**輸出怎麼用**，依序：
1. `state:` → 先 `bash $RR state <那一行的內容>`，照抄不改（輪次、處理過的摘要、各種計數都靠它記住）。
2. `summary:` → 上一輪的一行摘要。把 `{一句}` 換成你對 `worker:` 的一句話（做完的 ID 與 commit、或失敗原因，40 字內），其他欄位不改，寫在對話裡；每輪只留這一行，不複述工作者的回報。需要細節時最多讀該輪 `.autoloop/logs/<ts>-<role>.json` 的 `.result` 前 20 行，不要把整個 JSON 讀進上下文。
3. `notify:` → 非停止通知（見「通知」），loop 照常：`new-pending N` → 讀 STATUS 的等你清單，在摘要下列出新增的項目（標題「新增等你的事」）並推播一則；`streak N` → 推播 `[<repo>] 連續 N 個非產品切片，看一下 PLAN 順序`；`denials N` → 連續 N 輪有指令被擋，讀該輪 `.json` 的 `permission_denials` 抄幾條給使用者看（唯讀指令被擋多半是 repo 自己的 hook，屬 repo 的 TECH 問題），**不要建議改任何 settings**。
4. `title:` → `set_session_title`（`"self"`）。
5. 照 `then:` 做。各動作：

| action | 做什麼 |
|---|---|
| `start` | 背景執行 `bash $RR <role>`，結束 turn，說一句「第 n 輪（<實作\|決策>）進行中：<preview>」。工作者結束時你會被叫醒；在那之前不輪詢、不 sleep |
| `park` | 「停下等使用者」 |
| `stop` | 通知並停：推播、在對話裡說明原因與使用者該做什麼，結束 turn；**不放**停靠標記（上下文超標、連續錯誤、別人的 STOP、skill 已更新這類不是寫一個決定就能解的） |
| `close` | 照「使用者指令」的「收掉」做 |
| `wait-hold` | `/autoloop resolve` 收齊了決定、在等這個空檔寫入：背景執行 `bash $RR wait-hold`，結束 turn |
| `clear-hold` | resolve 沒醒來：`rm -f .autoloop/hold`，留一行摘要，再跑 `next`；不通知、不問（resolve 若其實還活著，寫入前會發現標記不是自己的而重放） |
| `parked` | 停靠標記還在：wait-parked 到期叫醒的就再背景跑一次，否則什麼都不做 |
| `busy` | 已經有輪次在跑：什麼都不做，結束 turn |
| `retry-later` | 等 60 秒再跑 `next` |
| `interrupted` | 是你自己 TaskStop 的 → 照使用者的指令；否則通知並停 |
| `reread` | 照「上下文被壓縮之後」做，再跑 `next` |

`next` 的判斷依據（給要看懂它的人；你不必自己套）：寫在 `$A/next.pl` 開頭與各段註解。上下文門檻是 `ctx=` 的 75%，`ctx=` 以閒置壓縮門檻（`CLAUDE_CODE_IDLE_COMPACT_MIN_TOKENS`，預設 20 萬）為 100%。

## 停下等使用者（停靠標記）

`next` 回 `action=park` 時：放停靠標記並在背景等它消失，這樣不管決定是用 `/autoloop resolve` 寫的、還是在這個對話裡講的，loop 都會自己醒來。

1. 把 `next` 的 `parked:` 那一行寫進 `.autoloop/parked`。
2. 照「通知」發一則、`set_unread` true；在對話裡列出要使用者決定的項目（全停的項目、理由與 supervisor 建議）與其他等使用者的項目。
3. 用 Bash **背景執行** `bash $RR wait-parked`（標記消失回 0；24 小時後還在回 1），然後結束這個 turn。
4. 被叫醒後：結束碼 0（標記被移除）→ `set_unread` false，跑 `bash $RR next`（使用者已在這裡說「繼續」、輪次已在跑的話它回 `busy`）。結束碼 1（24 小時到期、標記還在）→ 不通知、不留摘要，再做一次第 3 步。
5. 標記只由三方移除：resolve 寫完決定後、你在「使用者回答 AUTH 之後」寫完後、使用者說「繼續」或「收掉」時。不要因為別的原因刪它。

## 側欄狀態（讓使用者一眼看出在跑還是停了）

`next` 的 `title:` 就是要設的標題（`set_session_title`，session_id `"self"`，不需核准）：`▶` 輪次進行中、`⏳` 等 resolve 寫入、`⏸` 等你、`⚠` 停下要你看、`■` 已結束。`next` 沒給標題、但你自己停下時（例如寫入決定失敗），照同樣格式寫 `⚠ loop <repo> · <原因>`。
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
3. 用 Read 讀 `.autoloop/main.json`：有 `heldDecision`（輪次進行中收到、還沒寫入的使用者決定，原文）就以它為準，摘要裡記得的版本不算。輪次與各種計數由 `next` 自己讀，不用你記。
4. `bash $RR state compacted=<check 的 compacted>`，之後的 `check` 就回 `reread=no`。
5. 跑 `bash $RR next`（剛才是被輪次結束叫醒的就帶 `--exit <結束碼>`），照它繼續；這一輪的摘要加一句「上下文被壓縮過（第 n 次），已重讀協定」。不通知、不停。

## 使用者回答 AUTH 或插需求之後

使用者在這個對話裡回答，或提出新的需求（見「使用者指令」的「插需求」）。處理前先跑一次 `bash $RR check`（`reread=yes` 先照「上下文被壓縮之後」做）。**輪次正在跑**：`bash $RR state 'heldDecision=<使用者的原話，照抄不改寫>'` 存起來（整個參數用單引號包住，原話裡的 `'` 寫成 `'\''`），回一句「這輪結束後寫入」；被叫醒後以 `.autoloop/main.json` 的 `heldDecision` 為準先寫入，再跑 `bash $RR next --exit <結束碼>`。沒有輪次在跑：照「寫入使用者的決定」（SKILL.md 最後）寫進 repo；**確認寫入成功**（該節第 5 步）之後才 `bash $RR state heldDecision=` 與 `rm -f .autoloop/parked`（若有，各自一個命令），然後跑 `bash $RR next`（下一輪實作輪會把 RESOLVED 套用成 APPLIED；背景的停靠等待會因此醒來一次，那時 `next` 回 `busy`）。**寫入失敗**（「被叫醒後先寫入」的情況也一樣）：STOP 與 `parked` 都留著，不回迴圈、不開輪：通知並停，標題 `⚠ loop <repo> · 寫入決定失敗`，照實說被退回的訊息與還在暫存區的路徑；使用者處理後說「繼續」，你從該節第 4 步重做，成功才刪 STOP 與 `parked`、回迴圈。使用者若已經用 `/autoloop resolve` 寫好決定、叫你「繼續」，就直接跑 `bash $RR next`，以檔案為準，不要重寫。

## 使用者指令

使用者說的任何話，處理前都先跑一次 `bash $RR check`，理由同上一節。

- **「停」**：不開下一輪；有輪次在跑就讓它做完，結束後照 `next` 留摘要與記錄 `state`，但不照它開輪，停下。
- **「立刻停」**：對背景的 run-round 用 TaskStop（它會把工作者整組殺掉並清理），再跑 `bash $RR sweep`，留摘要，停下。
- **「收掉」／「結束」**：立刻停 + sweep + `rm -f .autoloop/main.json .autoloop/parked` + 最後摘要（本次共幾輪、commit 範圍、剩餘 OPEN）。之後不再排任何輪次。
- **「繼續」**：`rm -f .autoloop/parked`（若有），跑 `bash $RR next`。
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
- 等暫停標記只用 `bash $RR wait-hold`（它定義逾時）；只在 `next` 回 `clear-hold` 時清掉它，從不清 STOP、不動工作樹、不刪別人的標記。
- 下一步只照 `bash $RR next` 的輸出做，不自己套判斷；它沒涵蓋的情況停下問使用者。
- 每輪的 Bash 呼叫只有 `bash $RR next …`、`bash $RR check`、`bash $RR state …`、`bash $RR <role>`、`bash $RR wait-hold`／`wait-parked`，都照字面寫、不加前綴，全部落在同一條允許規則內；不自己 grep 進度檔、不另外跑腳本（開場的一次性檢查、寫入決定與收掉時的 `rm`、TaskStop 不在此限）。
- 不替代理把新項目排進 PLAN：提案要使用者核准才進去；大局提醒只通知一次，不停 loop、不改 PLAN 順序。
- 門檻、模型、停滯時間都是 `run-round.sh` 與本協定的參數，不在對話裡臨時改。

