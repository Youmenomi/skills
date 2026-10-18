---
name: autoloop
description: 自動開發 loop，一個 skill 三個子指令。`/autoloop init`：把 repo 準備好（新 repo 從零建 harness；已有 harness 的瘦身指令檔），讓使用者選模型，寫允許規則、ignore 與版本標記。`/autoloop run`：本 session 當主迴圈，每輪直接呼叫本 skill 的 run-round.sh 開一個獨立的 claude -p 工作者（NEEDS-USER 有 OPEN 就開決策輪，否則開實作輪），清理、留一行摘要、再開下一輪；要人決定的事由決策輪分流，loop 先做不受影響的項目，只有全部被擋、有半成品或上下文超標時才推手機通知並停下。`/autoloop resolve`：loop 停下、有事等使用者、或想插需求先討論時叫它，講清楚為什麼停、要決定什麼、建議怎麼選，使用者拍板後照 supervisor 流程寫入決定，並可通知主 session 繼續。repo 裡不放任何腳本。
---

# 用法

- `/autoloop init`：每個 repo 做一次；本 skill **重新安裝後**再做一次（版號沒變也要：安裝時產生的 `BUILD` 不同，`run-round.sh` 就不開輪，正在跑的 loop 會在這輪結束後自己停）。
- `/autoloop run`：在已 init 的 repo 啟動或接續 loop。
- `/autoloop resolve`：loop 停下來、或等你清單有事時用。另開一個 session 叫它，它講清楚狀況、給建議，你拍板後它把決定寫進 repo，再問你要不要通知主 session 繼續。
- **插需求**（loop 跑著時要加新工作或改規則）：想清楚了就直接在主 session 說「插需求：…」；想先評估會不會出問題、怎麼寫比較好，就另開 session 叫 `/autoloop resolve` 討論，拍板後由它寫入。兩邊寫法相同（見最後「寫入使用者的決定」），都在兩輪之間寫進 NEEDS-USER，下一個實作輪套用。
- 沒給子指令：看 repo 有沒有 `.claude/autoloop.json`，沒有就當 `init`，有就當 `run`，並說一句你選了哪個。

本 skill 的所有執行檔都在安裝目錄的 `assets/`：`init.md`／`run.md`／`resolve.md`（三個子指令的協定，見「子指令」）、`run-round.sh`（輪次啟動器）、`decide.md`（決策輪 prompt）、`implement.md`（實作輪 prompt）、`ctx-usage.sh`、`VERSION`（semver）、`BUILD`（安裝時產生）、`RUNNER.md`（執行器規格，給 Claude Code 以外的平台）。skill 可以裝在 repo 層或使用者層，所以路徑要用找的，而且要以**文字形式**記住，因為允許規則是字串比對：
- repo 層：`.claude/skills/autoloop/assets`（相對 repo 根目錄）
- 使用者層：`~/.claude/skills/autoloop/assets`（**寫 `~`，不要展開成 `/Users/...`**）
下文寫作 `$A`。`init` 把找到的那個字串寫進 `.claude/autoloop.json`，`run` 之後一律照那個字串呼叫，例如 `bash ~/.claude/skills/autoloop/assets/run-round.sh implement`。

**`LOOP-STATUS` 行**只屬於工作者（`implement.md`、`decide.md`）的回覆；init、run 主 session、resolve 對使用者說話時都不要加。

**語言**：對使用者說的話、選單的題目與選項，一律用使用者的語言（看對話；對話還沒有內容時看 repo 文件的語言）。skill 本身用中文寫，不代表要用中文回；使用者用英文就用英文。

**等你清單**：STATUS 裡固定一節 `## 等你（不擋 loop）`，每項一行 `- [目視|核准|素材|其他|決定] <要做什麼>：<位置或解除什麼>`。放的是要使用者做、但不需要停下 loop 的事；擋住 loop 的決定在 NEEDS-USER。實作輪負責增刪，run 主 session 負責讓使用者一直看得到。**代理發現的新工作只能提案**（`- [核准] 提案 <ID> <一句>：<切片記錄路徑>｜提於切片 #N`），使用者核准才進 PLAN；放太久沒處理的由實作輪移到 `## 擱置提案`。計數看 `check` 的 `pending=`。

**提議可證偽**：任何代理寫進 PLAN、NEEDS-USER、ADR 或給使用者的提議（驗收條件、方案、提案、規則修改）都附 `達成判準：…；沒達到：…` 與 `最可能錯在哪：<具體、可查證>` 兩行；寫不出「沒達到」的只能標記錄用。reviewer、決策輪、resolve 審查時核對這兩行。

原則：狀態在 repo 不在對話；一輪一個切片，做完就結束；驗收狀態只有一個來源；需要人決定的事寫進檔案等人，不硬做。**決策政策（TECH／AUTH 分類、例外、supervisor 寫入流程）只存在 `$A/decide.md`，指令檔不抄全文**，只放 repo 專屬的補充。

# 角色與模型需求

這個 skill 不指定模型。下面描述每個角色做什麼、需要什麼能力；選模型時拿它對照**你所在平台**的模型說明與推理強度選項（你知道自己跑在哪個工具裡、有哪些模型），不要套用別家的名稱。

- **init session**：一次性。讀 repo 的規則與進度文件（數百到上千行），交叉比對 git 狀態與停止記錄，判斷指令檔哪些段落可以改，在不破壞使用者規則的前提下改寫；不是 Claude Code 平台時，還要依 `$A/RUNNER.md` 寫出並驗證一支執行器。出錯會改壞使用者的規則或把半成品混進 commit，而且事後不容易發現。需要長文閱讀理解、嚴謹比對、寫程式。
- **run 主 session**：掛好幾個小時。每輪只讀一行摘要、跑 grep 與 git status、照固定的表決定下一步、改標題、發通知；不寫程式、不做取捨，所有判斷都交給工作者。上下文會一直累積，回應快比較重要。需要可靠地照表操作，不需要深度推理。
- **實作輪工作者**（`implement`）：整個 loop 裡最重的工程工作。每輪 30–90 分鐘，無人監督、不能發問，獨立做完一個切片：讀規格與既有程式、設計並修改多個檔、跑測試與 gate、除錯到通過、請子代理審查並修正、寫記錄、commit。品質門檻高：gate 不准放寬、測試不准刪、審查不過要修；做不到時要正確判斷停下並留下停止記錄。一輪做壞要整輪重來，還可能污染後面的切片。需要頂尖的程式與除錯能力、長時間自主使用工具、嚴守協定。
- **決策輪工作者**（`decide`）：整個 loop 裡最難的推理工作。只在 loop 卡住時才跑，處理的是實作輪自己解決不了、留下來的難題：量測方法有爭議、需求互相衝突、每個方案都有代價、證據不完整。要讀背景與證據，依 `decide.md` 的政策判斷這是能自己決定的技術問題，還是必須交給使用者的決定；做取捨並寫出讓人信服的理由。不寫程式。錯判的代價是越權替使用者做了決定，或把能決定的事丟回給使用者讓 loop 停擺。需要最深的推理與判斷力、嚴守政策邊界。

- **resolve session**：使用者在 loop 停下時叫來的顧問兼處理者。讀待決項目的背景、證據、log 與截圖，用白話講清楚發生什麼、為什麼要使用者決定、各選項的後果，給建議；使用者拍板後照 supervisor 流程寫入。工作內容和決策輪相同（判斷取捨、守住政策邊界），再加上要把結論講給人聽；出錯的代價是誤導使用者做錯決定。**不另設模型**：拿決策輪的 `LOOP_MODEL_DECIDE`／`LOOP_EFFORT_DECIDE` 比對。

對照方法：**列選項前必須實際讀取平台官方的模型說明與推理強度說明**（Claude Code 上用 WebFetch／WebSearch 讀官方文件的模型總覽與 effort 說明；其他平台讀它自己的官方文件），弄清楚每個模型的定位（例如哪個是為最難的推理而設、哪個是主力程式模型、哪個是輕量快速），以及官方對各強度的建議（哪個是建議預設、哪個只在預設不夠時才用、更高強度的代價）。再拿角色的工作內容去對：模型依工作內容的難度選，不要因為費用或執行次數降級（費用由使用者在選單裡自己權衡）；強度**從官方對這類工作建議的預設起步**，有具體理由才往上加一級，並寫明代價（每輪更久、輸出更冗長）。不要只憑名稱、版本號、記憶或任何腳本裡的值排序。讀到的定位與強度建議各摘一句寫進選項說明（「官方定位：…」）。只有在無法連網或工具被拒時才可以推測，並在選項說明與報告裡標明「未查到官方說明，推測」。

三個長期角色的模型與強度記在 repo 的 `.claude/settings.json` 的 `env`，init 開場讓使用者選、一律明寫：`LOOP_MODEL_IMPLEMENT`／`LOOP_EFFORT_IMPLEMENT`（實作輪）、`LOOP_MODEL_DECIDE`／`LOOP_EFFORT_DECIDE`（決策輪）、`LOOP_MODEL_MAIN`／`LOOP_EFFORT_MAIN`（run 主 session）。`run-round.sh` **沒有後備預設**，工作者的值沒設就拒絕啟動；主 session 不能改自己的模型，所以 run 只拿它比對、不符時請使用者確認。init session 只用一次，不存設定，靠開場自我檢查。

**平台**：`run-round.sh` 用 Claude Code 的 `claude -p` 啟動工作者；run 主迴圈也用到 Claude Code 的背景執行與完成喚醒、TaskStop、AskUserQuestion，以及桌面 app 的標題與推播（缺後兩者時有降級規則）。其他平台見 `$A/RUNNER.md`：它寫明執行器必須保證的行為、主迴圈需要的平台能力與替代做法、驗收清單，讓該平台的 AI 寫出自己的執行器。

---

# 子指令

每個子指令的協定在本 skill 目錄的 `assets/` 下。開始前先用 Read 把對應的檔案**整份讀進來**，再照它做；不要憑記憶、不要只讀一段：

- `init` → `assets/init.md`
- `run` → `assets/run.md`
- `resolve` → `assets/resolve.md`

本 skill 目錄就是載入時系統訊息寫的「Base directory for this skill」（repo 層 `.claude/skills/autoloop`，或使用者層 `~/.claude/skills/autoloop`）。「寫入使用者的決定」是 run 與 resolve 共用的流程，留在本檔最後。

**`run-round.sh` 認的是呼叫當下目錄的 git 根目錄**（`check` 印成 `root=`）。三個子指令一律在 repo 根目錄呼叫它，同一個命令裡 `cd` 到別處（例如 scratchpad 的 clone）之後就不要再呼叫；篩 `check` 的欄位時一定連 `root=` 一起留著看，`root=` 不是這個 repo 就整筆作廢、回到 repo 根目錄重跑，不拿它判斷有沒有輪次在跑。

---

# 寫入使用者的決定（run 與 resolve 共用）

誰可以寫：**resolve**（靠 `.autoloop/hold` 佔住兩輪之間的空檔；標記從放下到拆掉全程要有心跳，等輪次結束的期間也要，一律 `touch -c`，和 `.loop.lock` 同一套規則，見 resolve「寫入」）與 **run 主 session**（它自己就是開輪的人，沒有輪次在跑時直接寫，不需要 hold）。**init 不走這段**：它不在 loop 跑著的時候寫。所有 writer 共同的規矩：**不刪別人的標記**：`.autoloop/hold` 只有 `hold-session` 是自己時才刪，`STOP` 只有 `stop=` 是自己的角色時才刪；看到別人的就停下來講清楚，不接手。**改狀態的步驟一步一個命令**：commit、`rm STOP`、刪 hold、刪 parked 各自單獨執行並看結束碼，前一步確認成功才做下一步；不串在同一段腳本或 `&&`／`;` 鏈裡，不靠 `set -e`。**只寫純文件**：NEEDS-USER、PLAN、STATUS、ADR 狀態、使用者核准的指令檔措辭、LICENSE／NOTICE 這類純文字；程式碼、測試、腳本、`.claude/` 設定與 agents 檔一律不碰，寫成 RESOLVED 的 `需求：` 項目交實作輪，實作輪也碰不到的（`.claude/agents/`、指令檔的規則）列給使用者自己改。

1. 確認沒有輪次在跑：`bash $RR check` 的 `round-running=no`，`.loop.lock` 不存在或依指令檔的心跳規則已過期。否則不寫。
2. 寫 `STOP`，內容一行 `by=<resolve|run> session=<CLAUDE_CODE_SESSION_ID> at=<ISO> items=<要寫的項目>`（repo 的 harness 只看檔案存不存在，內容讓 `check` 的 `stop=` 分辨是誰放的），再確認一次 `round-running=no`；resolve 另外確認 `hold-session` 仍是自己（見 resolve「寫入」第 5 步）。
3. 依 repo 指令檔的 Supervisor 規則（可改的範圍、文件檢查）改文件：
   - NEEDS-USER：該項改 `RESOLVED`，「使用者決定」欄寫內容與日期（YYYY-MM-DD，使用者）。
   - 決策輪分流時標成 BLOCKED、阻擋欄寫「<該項 ID>（等使用者決定）」的 PLAN 項目：改回 `TODO`（位置不動）。PLAN 在停止清單裡就寫進該項「套用方式」，交給實作輪。
   - 決定改變切片範圍、驗收條件或新增項目：PLAN 不在停止清單裡就直接改它擋住的項目；在停止清單裡（有未提交的修改）就只寫進該項的「套用方式」，交給實作輪連同切片一起提交。
   - **使用者主動提的需求**（插需求，不是回答既有項目）：在 NEEDS-USER 新增一項，用下一個號碼，標題 `需求：<一句>`（用 repo 文件的語言），狀態直接 `RESOLVED`、類別 `AUTH`（使用者明講的需求本身就是授權）。「使用者決定」欄照抄使用者原話與日期；「套用方式」寫三件事：做什麼（新增 PLAN 項目／改既有 PLAN 項目／改指令檔的規則）、放哪裡（插到最上面＝下一輪就做／排在 <ID> 之後／排最後；改規則不用）、使用者講到的驗收或限制。其餘欄位照 repo 格式填（例如擋住：無）。寫入者**不自己改 PLAN 或指令檔、不替需求補規格**：下一個實作輪開場把它寫成 repo 格式的 PLAN 項目或改規則，再改 APPLIED。**例外**：使用者拍板的內容已經是完整的 PLAN 項目（ID、目標、驗收條件含「達成判準／沒達到」與「最可能錯在哪」、gate、位置），而且不改任何既有項目 → 直接插進 PLAN 指定位置（狀態 TODO），不開 NEEDS-USER 項目。
   - **核准提案**（使用者回應等你清單的 `- [核准] 提案 <ID> …` 行）：核准 → 讀切片記錄 `## 提案` 的那一項，照 repo 的 PLAN 格式插到它建議的位置（使用者另指定位置就照使用者的），狀態 TODO，兩行判準與疑點原樣帶過去；PLAN 在停止清單裡（有未提交修改）就改走 `需求：` 項目的寫法交實作輪。不核准 → 把那一行移到 STATUS 的 `## 擱置提案` 節（沒有就建立，保留記錄路徑）。兩種都從等你清單刪掉該行。
   - 使用者處理掉的等你清單項目（包括這一項的 `[決定]` 行）：從 STATUS 的等你清單刪掉；目視驗收的結論寫進 STATUS 對應的里程碑或項目。
4. 跑 repo 的文件檢查（若有）。記下 `git rev-parse HEAD`。只 `git add` 明確路徑，不含停止清單裡的檔案；`docs:` commit（訊息照 repo 的 commit 規則，例如標題長度）；不 push。
5. **確認寫入成功**，三項都成立才算：commit 的結束碼是 0；`git rev-parse HEAD` 和第 4 步記下的不同；`git diff --cached --quiet -- <你 add 的路徑>` 結束碼 0（只看自己 add 的路徑，停止清單裡本來就 staged 的不算）。commit 被 hook 以訊息本身退回（標題長度、前綴、格式）→ 在 STOP 保護下改訊息重試（resolve 重試前先 `touch -c .autoloop/hold`），不碰任何標記；因為別的原因被擋（文件檢查、內容），或重試後仍不成立 → 寫入失敗。
6. 寫入成功 → `rm -f STOP`（只刪自己放的：`check` 的 `stop=` 是自己的角色），回報 commit hash 與寫了什麼。寫入失敗 → **STOP 留著**：工作者開場看到 STOP 就不開工，主 session 看到 `stop=<你的角色>` 就通知並停，loop 不會在只 staged、沒 commit 的文件上做事；`.autoloop/parked` 不刪、不叫主 session 繼續；暫存區原樣留著，照實回報被退回的訊息、還在暫存區的路徑、STOP 是誰放的。修好後由同一個 writer 從第 4 步再做，成功了才走這一步的成功分支。
