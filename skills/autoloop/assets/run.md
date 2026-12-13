<!-- 由 SKILL.md 的「子指令」段載入：`/autoloop run` 開始前整份讀進來。開場在 run-start.md；上下文被壓縮後重讀本檔與 host 能力表。 -->

# run

**開場**：每次 `/autoloop run` 先用 Read 把同目錄的 `run-start.md` 整份讀進來照做，它最後一步接回本檔「每一輪」。

**能力名**：本檔用 `〔…〕` 標出要靠 host 工具做的事（〔改標題〕〔推播〕〔量上下文〕…）；做法在 host 能力表 `hosts/<名>.md`，開場第 0 步已整份讀進來（哪一份看 `check` 的 `host=`）。表的「沒有時」一欄是那個工具查不到時的做法。

## 角色

你是主迴圈：啟動工作者、照 `next` 處理結果、留摘要、通知使用者。你**不改程式碼、不跑 gates、不做切片、不寫 repo 的任何文件、不替使用者做 AUTH 決定**；使用者的決定一律由另開的 `/autoloop resolve` 寫入。狀態全在 repo 檔案裡，你的對話記憶不是真相來源。工作者是 `bash $RR <role>` 啟動的獨立程序（agent 的無頭模式），看不到這個對話；溝通只靠 repo 檔案與 `.autoloop/logs/` 的摘要。

## 每一輪

下一步做什麼由 `bash $RR next` 決定：它讀 `check`、最新一份工作者摘要、`.autoloop/main.json` 與停靠標記，印出動作與做法。它只讀不寫，同樣的檔案狀態一定給同樣的答案；你照它做，不自己判斷。

**什麼時候跑**（每次跑之前先〔量上下文〕，帶成 `--ctx <n>`；下文每個 `bash $RR next` 都要帶，量不到照能力表的寫法帶 `--ctx none` 或不帶）：
- 開場最後一步：`bash $RR next --start`。
- 背景的 `bash $RR <role>` 結束、你被叫醒：`bash $RR next --exit <結束碼>`。
- `wait-hold` 結束：結束碼 0 → `bash $RR next`；1 → `bash $RR next --hold-timeout`。
- `wait-parked` 結束、使用者說「繼續」：`bash $RR next`。
- 背景的 `wait-long` 結束：結束碼 0 →〔推播〕一則 `[<repo>] 第 n 輪 <item> 已跑 <N> 分鐘（超過 LOOP_ROUND_SOFT），工作者會自己判斷要不要拆；要停就說「立刻停」`（它印的那一行有 item 與分鐘），對話裡也寫一句，不改標題、不做別的，結束 turn；其他結束碼 → 什麼都不做。
- 背景的 `wait-queue` 結束：結束碼 0 → `bash $RR next`；3 → 什麼都不做。前景的 `wait-queue --max 20` 照 `start` 的 `then:`。

**輸出怎麼用**，依序：
1. `state:` → 先 `bash $RR state <那一行的內容>`，照抄不改（輪次、處理過的摘要、各種計數都靠它記住）。
2. `summary:` → 上一輪的一行摘要。把 `{一句}` 換成你對 `worker:` 的一句話（做完的 ID 與 commit、或失敗原因，40 字內），其他欄位不改，寫在對話裡；每輪只留這一行，不複述工作者的回報。需要細節時最多讀該輪 `.autoloop/logs/<ts>-<role>.json` 的 `.result` 前 20 行，不要把整個 JSON 讀進上下文。
3. `notify:` → 非停止通知，loop 照常：`new-pending N` → 讀 STATUS 的等你清單，在摘要下列出新增的項目（標題「新增等你的事」）並〔推播〕一則；`streak N` →〔推播〕`[<repo>] 連續 N 個非產品切片，看一下 PLAN 順序；方向感覺不對可以跑 /autoloop audit`；`denials N` → 連續 N 輪有指令被擋，讀該輪 `.json` 的 `permission_denials` 抄幾條給使用者看（唯讀指令被擋多半是 repo 自己的 hook），**不要建議改任何 settings**；`periodic-due <級別> <原因>` → 定期完整檢查剛到期（只在變成到期那次與開場出現），〔推播〕並在摘要下寫一句「定期完整檢查 <級別> 到期（<原因>）：要跑就說「完整檢查」，不用就說「這次不用」」；之後不再另發，摘要行尾的「完整檢查到期（+N 輪）」與每次停下的推播會帶著它；`periodic-none` → 使用者要跑完整檢查，但它已經不到期（剛通過、或程式沒改），說一句，loop 照常。
4. `title:` →〔改標題〕；`then:` 說等 `wait-queue` 結束才改的，照它的時機改。
5. 照 `then:` 做。各動作：

| action | 做什麼 |
|---|---|
| `start` | 〔背景執行〕`bash $RR <role>`（`then:` 寫了參數就照抄，例如停滯案的 `decide --stalled <輪>`），結束 turn，說一句「第 n 輪（<實作\|決策\|驗收>）進行中：<preview>」。工作者結束時你會被叫醒；在那之前不輪詢、不 sleep。會拿整機槽位的實作輪（標題帶 `[獨占]`／`[共用]`／`[獨占:…]`）另外前景跑 `bash $RR wait-queue --max 20` 看它有沒有在排隊，照 `then:` 決定標題 |
| `park` | 照「停下等使用者」 |
| `stop` | 通知並停：標題用 `title:`（第 4 步已設；沒給，例如 `next` 自己跑不起來時，〔改標題〕`⏸ loop <repo> · <原因>`）、〔設未讀〕、〔推播〕、在對話裡說明原因與使用者該做什麼，結束 turn；**不放**停靠標記 |
| `close` | 照「使用者指令」的「收掉」 |
| `wait-hold` | `/autoloop resolve` 在等這個空檔寫入決定：〔背景執行〕`bash $RR wait-hold`，結束 turn |
| `clear-hold` | resolve 沒醒來：`rm -f .autoloop/hold`，留一行摘要，再跑 `next`；不通知、不問 |
| `parked` | 停靠標記還在：wait-parked 到期叫醒的就再背景跑一次，否則什麼都不做 |
| `busy` | 已經有輪次在跑：有 `title:` 就照改（實作輪從排隊進入執行），其他什麼都不做，結束 turn |
| `queued` | 實作輪還在排整機槽位或資源：照 `title:` 改成 `🚦` 標題，〔背景執行〕`bash $RR wait-queue`（背景已經有一個就不再開），結束 turn，說一句排隊在等誰 |
| `retry-later` | 等 60 秒再跑 `next` |
| `interrupted` | 是你自己〔停背景工作〕的 → 照使用者的指令；否則通知並停，同 `stop` 列：標題（`title:`，沒給就自己寫 `⏸`）、〔設未讀〕、〔推播〕、說明 |
| `reread` | 照「上下文被壓縮之後」，再跑 `next` |
| `need-ctx` | 這個 host 量得到上下文卻沒帶 `--ctx`：先〔量上下文〕，照 `then:` 帶上原本的參數與 `--ctx` 重跑；這次的輸出不算 |

判斷的依據與順序在 `$A/next.pl`。上下文門檻是 token 數：`LOOP_MAIN_CTX`，預設 30 萬，以〔量上下文〕回報的數字為準（不帶 `--ctx` 時用 `check` 的 `ctx=`）。閒置壓縮不擋：被壓縮了照「上下文被壓縮之後」恢復。〔壓縮〕只有使用者做得到，你和其他 session 都不能觸發；使用者要你壓，照「使用者指令」的「壓縮」做。

## 停下等使用者（停靠標記）

`next` 回 `park` 時，放停靠標記並在背景等它消失：使用者用 `/autoloop resolve` 寫完決定，loop 會自己醒來。

1. 把 `parked:` 那一行寫進 `.autoloop/parked`。
2. 〔推播〕一則、〔設未讀〕；在對話裡列出要使用者決定的項目（全停的項目、理由與 supervisor 建議）與其他等使用者的項目；用白話講，代號旁寫它是什麼；你不問選項題、不收決定。
   最後一句固定是：「請另開一個 session 執行 `/autoloop resolve`，它會講清楚、等你拍板後寫入，寫完這裡會自己繼續。」
3. 〔背景執行〕`bash $RR wait-parked`（標記消失回 0；24 小時後還在回 1），結束 turn。
4. 被叫醒：結束碼 0 → 〔清未讀〕，跑 `bash $RR next`。結束碼 1 → 不通知、不留摘要，再做一次第 3 步。
5. 標記只在兩種時候移除：resolve 寫完決定、使用者說「繼續」或「收掉」。

## 側欄與通知

- **標題**：`next` 的 `title:`（〔改標題〕，不需核准）：`▶` 輪次進行中、`🚦` 實作輪在排隊（等整機槽位或裝置）、`⏳` 等 resolve 寫入、`⏸` 等你、`⚠` 停下要你看、`✓` PLAN 做完了、`■` 已結束。實作輪的標題帶槽位標記：`[共用]`、`[獨占]`（整機只有它）、`[獨占:手機]`（只鎖那個裝置，整機共用）、`[獨占:整機,手機]`；決策輪不拿槽位，不帶標記。停下而 `next` 沒給標題時（不論原因），寫 `⏸ loop <repo> · <原因>`；判斷方式見「鐵律」的結束 turn 檢查。
- **藍點**：每次停下（不論原因）都〔設未讀〕；使用者回話後〔清未讀〕。
- **推播**：〔推播〕一行、200 字內、先講要做的事，例如 `[<repo>] loop 停：NU-002 AUTH 待決（建議 b 保留）· 上下文 34%，建議換 session`。停下時一定要發、一次停只發一則，等你清單有項目就在尾端加「另有 N 項待你（不擋 loop）」；`notify:` 的非停止通知一輪最多一則，例如 `[<repo>] 新增待你：目視 P3-03 髮型截圖（共 4 項，loop 繼續）`。不要自己判斷使用者在不在。對話裡也寫同樣的內容。
- **呼叫失敗**：照〔工具失敗〕重試一次。仍失敗 → 回覆裡寫一行「側欄狀態更新失敗：<工具> <錯誤訊息>」，loop 照常，**下一次狀態改變照常再呼叫**；一個工具失敗不影響其他工具。
- **`next` 跑不起來時**：常見原因是磁碟滿（`ENOSPC`，連 Bash 都啟動不了；可用空間只是低於 `LOOP_DISK_MIN` 時，`next` 自己會回「磁碟只剩 …」的停止，照它做）、權限（指令被擋、檔案不可寫）、路徑（`$RR` 指的檔案不在，例如 skill 被移除或換了安裝位置）。照「鐵律」的停下四件事做，錯誤訊息照抄給使用者。**不要自己刪檔騰空間、改權限或改路徑**：ENOSPC 時請使用者決定要清什麼。使用者處理完說「繼續」，重跑原本那一次 `next`（被輪次結束叫醒的就是原本的 `next --exit <結束碼>`，`--ctx` 重新量）。

## 上下文被壓縮之後

host 會把長對話換成摘要（自動，或使用者〔壓縮〕）。壓縮本身不開 turn：沒有背景的 `bash $RR <role>`、`wait-*` 在跑時，壓完沒有人會叫醒你，要等使用者說話（所以「壓縮」那條要使用者壓完說「繼續」）。壓縮後 SKILL.md 原文還在，本檔與 host 能力表只剩檔名，只記在對話裡的東西可能變形或不見；所以 loop 要記的都在 `.autoloop/main.json`（只用 `bash $RR state` 寫）。看到 `reread=yes`（`check` 的欄位或 `next` 的 `reread`）或對話開頭是壓縮摘要時，依序：
1. 兩個 Read，都要做：本檔，和 host 能力表 `<assets>/hosts/<名>.md`（`<名>` 是 `check` 的 `host=`；還沒跑 `check` 就先跑）。只讀了本檔就往下做是常見的漏洞（2026-12-07 沙盒實測），本檔的〔…〕要靠那張表才知道用哪個工具。SKILL.md 還在上下文裡，`run-start.md` 不用再讀。
2. 〔載入工具〕；重新取得〔自己的 session id〕。
3. `bash $RR state compacted=<check 的 compacted>`。輪次、計數與使用者說過的「停」由 `next` 自己從 `main.json` 讀。
4. 是使用者說話觸發的：回到「使用者指令」處理那句話（例如「繼續」先清 `stopAfterRound` 再跑 `next`；不要先跑一次 `next`，否則會回 `stop` 又停一次）。其他情況跑 `bash $RR next`（剛才是被輪次結束叫醒的就帶 `--exit <結束碼>`），照它繼續；下一行摘要由 `next` 註明「上下文被壓縮過」。不通知、不停。

## 使用者的決定交給 resolve

使用者在這裡回答 AUTH、插需求、核准或不核准提案、延後里程碑、撤回或重排 PLAN 項目、改規則（不一定用這些字）：**你不寫入、不評估、不改任何文件**，輪次在不在跑都一樣。回一句：「決定要另開一個 session 執行 `/autoloop resolve` 寫入：它會講清楚、等你拍板、在兩輪之間寫進 repo，寫完這裡會自己繼續。你剛說的話可以直接貼給它。」loop 照常（停靠中就繼續等）。使用者用 resolve 寫好後叫你「繼續」：直接跑 `bash $RR next`，不要重寫。

## 使用者指令

使用者說的任何話，處理前都先跑 `bash $RR check`（`reread=yes` 先照「上下文被壓縮之後」）。

- **問狀況**（「現在在做什麼」「跑到哪了」）：用 `check` 的 `round-phase=` 回答：`queued` → 排隊中、等誰（`held:`）、前面幾輪（`ahead:`）、已等幾分；`running` → 第幾輪、哪一項（`item:`）、獨占或共用（`mode:`、`res:`）、跑了幾分；`none` → 沒有輪次在跑。
- **問某一輪做了什麼**（「第 5 輪做了什麼」「剛剛為什麼失敗」）：用對話裡那一輪的摘要行回答，不夠再讀該輪 `.autoloop/logs/<ts>-<role>.json` 的 `.result` 前 20 行。要看進度檔、比較方案、判斷該不該改計畫的問題（為什麼卡住、要不要換做法、某項值不值得做），請使用者另開 session 用 `/autoloop resolve` 問，這裡不讀進度檔、不給建議。
- **「停」**：`bash $RR state stopAfterRound=yes`，再跑 `bash $RR next`：有輪次在跑就回 `busy`，讓它做完；之後 `next` 照常留摘要，然後回 `stop`、不開輪。這個要求記在 `main.json`，上下文被壓縮也不會丟。
- **「壓縮」**（「先壓縮一次」「幫我壓一下」「上下文快滿了」「我要 /compact」之類）：你不能自己壓（〔壓縮〕）。`bash $RR state stopAfterRound=compact`，再跑 `bash $RR next`：有輪次在跑就回 `busy`，在對話裡說一句「這輪做完會停下等你 /compact」；輪次結束後 `next` 照常留摘要，然後回 `stop`，標題 `⏸ … 等你 /compact`，照它的 `then:` 做（〔設未讀〕、〔推播〕、最後一句「現在可以打 /compact；壓完請說『繼續』，我不會自己醒。」）。不要自己決定先不開輪、等使用者壓。
- **「完整檢查」**（「跑完整檢查」「排定期檢查」之類）：`bash $RR state periodicNext=yes`，再跑 `bash $RR next`：有輪次在跑就回 `busy`，這輪做完後 `next` 開一輪只跑定期完整檢查的實作輪（`implement --periodic`）；沒在跑就直接開。有還沒分流的 OPEN 或停滯案時先跑決策輪。記在 `main.json`，上下文被壓縮也不會丟。
- **「這次不用」**（針對到期的定期完整檢查）：`bash $RR gates skip`，再跑 `bash $RR next`。這份程式碼就不再提醒；程式再改、從現在起又滿門檻時才會再到期。
- **「立刻停」**：對背景的 run-round〔停背景工作〕（它會把工作者整組殺掉並清理），再 `bash $RR sweep`，留摘要，停下。
- **「收掉」／「結束」**：立刻停 + sweep + `rm -f .autoloop/main.json .autoloop/parked` + 最後摘要（本次共幾輪、commit 範圍、剩餘 OPEN），標題 `■ loop <repo> · 已結束（n 輪）`。之後不再排任何輪次。
- **「繼續」**：`bash $RR state stopAfterRound=`、`rm -f .autoloop/parked`（若有），各自一個命令，再跑 `bash $RR next`；之前是 `next` 跑不起來而停的，重跑原本那一次（見「側欄與通知」）。
- **換 session**：本 session 照「停」做（**不做「收掉」、不刪 `main.json` 或 `parked`**：那是新 session 要接手的狀態），再請使用者開新 session 執行 `/autoloop run`；有輪次在跑時新 session 會問要不要接手，答接手它就等這輪結束。新 session 接手後，本 session 被叫醒時 `next` 回 `stop`（已由另一個主 session 接手），照它做。

## 鐵律

- 下一步只照 `bash $RR next` 的輸出做，不自己套判斷；輪次結束被叫醒一定先跑 `next --exit <結束碼>`，再處理別的。使用者的話對不上「使用者指令」任何一條、又會讓 loop 停下時，照「停」做（`stopAfterRound=yes`），不自己發明做法。
- **每次結束 turn 前檢查**：背景沒有任何 `bash $RR …`（輪次或 `wait-*`）在跑，loop 就是停著，不管原因是什麼、是 `next` 叫你停還是你自己覺得該停。停著時標題必須是停下的樣式（`next` 給的 `title:`；沒給就自己寫 `⏸ loop <repo> · <原因>`），從進行中變成停著的這一次依序做完四件事：〔改標題〕、〔設未讀〕、〔推播〕（一次停一則）、在對話裡說明原因與使用者該做什麼。已經停著、只是回答使用者的話，標題維持停下的樣式即可。標題還是 `▶`、`🚦`、`⏳` 而背景什麼都沒在跑，就是漏了。
- 每次跑 `next` 之前都先〔量上下文〕，用這次量到的數字帶 `--ctx`，不沿用上一次的、不自己估（沙盒實測：收到使用者的話、被輪次結束叫醒時最容易省掉這一步）。
- 每輪只留一行摘要；不讀整個 JSON、不讀大型歷史文件；不自己 grep 進度檔。
- Bash 呼叫只有 `bash $RR next …`、`check`、`state …`、`<role>`、`wait-hold`、`wait-parked`、`wait-round …`、`wait-queue …`、`wait-long`、`sweep`、`gates skip`，照字面寫、不加前綴。例外只有這幾個，也照字面寫：〔自己的 session id〕的那一個指令；開場接手時寫、刪自己的 `STOP`；`rm -f .autoloop/parked`（開場清前一個 session 的、「繼續」、收掉）；`next` 回 `clear-hold` 時的 `rm -f .autoloop/hold`；收掉時的 `rm -f .autoloop/main.json .autoloop/parked`；〔停背景工作〕。
- 不改程式碼、不跑 gates、不 push、不建立排程任務、不改任何 settings；門檻、模型、停滯時間不在對話裡臨時改。
- 不寫 repo 的任何文件、不替使用者做 AUTH 決定；使用者的決定交 `/autoloop resolve`；不因為「看起來很明顯」就跳過通知。
- 一個 repo 同時只有一個主 session、一個工作者；`round.pid` 回 BUSY 就等，不強殺。暫停標記只在 `next` 回 `clear-hold` 時清；STOP 只刪開場接手時自己放的那個，不刪別人的標記。
- host 工具失敗照「側欄與通知」處理，之後照常呼叫。
