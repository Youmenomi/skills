---
name: autoloop
description: 自動開發 loop（Claude Code 版）。`/autoloop init` 準備 repo 並選模型；`/autoloop run` 讓本 session 當主迴圈，每輪開獨立的 claude -p 工作者做一個切片，要人決定的事分流、不停整個 loop；`/autoloop resolve` 在 loop 停下時講清楚狀況、把你的決定寫進 repo；`/autoloop audit` 手動做架構審查，結論只寫成提案。
---

# 用法

- `/autoloop init`：每個 repo 做一次；本 skill **重新安裝後**再做一次（版號沒變也要：安裝時產生的 `BUILD` 不同，`run-round.sh` 就不開輪，正在跑的 loop 會在這輪結束後自己停）。
- `/autoloop run`：在已 init 的 repo 啟動或接續 loop。
- `/autoloop resolve`：loop 停下來、或等你清單有事時用。另開一個 session 叫它，它講清楚狀況、給建議，你拍板後它把決定寫進 repo，再問你要不要通知主 session 繼續。
- `/autoloop audit`：想知道架構本身有沒有選錯時用（milestone、方向感覺不對）。另開 session 叫它，它不讀開發者的設計推理，從需求、約束、程式碼與依賴重新判斷，報告寫在 `.autoloop/audit/`；要採納的提案再帶到 `resolve`。只讀，loop 跑著也可以用。
- **插需求**（loop 跑著時要加新工作或改規則）：想清楚了就直接在主 session 說「插需求：…」；想先評估會不會出問題、怎麼寫比較好，就另開 session 叫 `/autoloop resolve` 討論，拍板後由它寫入。兩邊寫法相同（見最後「寫入使用者的決定」），都在兩輪之間寫進 NEEDS-USER，下一個實作輪套用。
- 沒給子指令：看 repo 有沒有 `.claude/autoloop.json`，沒有就當 `init`，有就當 `run`，並說一句你選了哪個。

本 skill 的所有執行檔都在安裝目錄的 `assets/`：`init.md`／`run.md`（加上開場用的 `run-start.md`）／`resolve.md`（三個子指令的協定，見「子指令」）、`run-round.sh`（輪次啟動器）、`next.pl`（run 主 session 的下一步，`run-round.sh next` 呼叫它）、`audit.md`（`audit` 子指令的協定）、`decide.md`（決策輪 prompt）、`implement.md`（實作輪 prompt）、`reviewer.md`（reviewer 子代理的內文範本，init 抄進 repo）、`visual-qa.md`（看圖檢查子代理的內文範本，只有有畫面的 repo 才抄）、`ctx-usage.sh`、`VERSION`（semver）、`BUILD`（安裝時產生）、`RUNNER.md`（執行器規格，給 Claude Code 以外的平台）。skill 可以裝在 repo 層或使用者層，所以路徑要用找的，而且要以**文字形式**記住，因為允許規則是字串比對：
- repo 層：`.claude/skills/autoloop/assets`（相對 repo 根目錄）
- 使用者層：`~/.claude/skills/autoloop/assets`（**寫 `~`，不要展開成 `/Users/...`**）
下文寫作 `$A`。`init` 把找到的那個字串寫進 `.claude/autoloop.json`，`run` 之後一律照那個字串呼叫，例如 `bash ~/.claude/skills/autoloop/assets/run-round.sh implement`。

**`LOOP-STATUS` 行**只屬於工作者（`implement.md`、`decide.md`）的回覆；init、run 主 session、resolve 對使用者說話時都不要加。

**語言**：對使用者說的話、選單的題目與選項，一律用使用者的語言（看對話；對話還沒有內容時看 repo 文件的語言）。skill 本身用中文寫，不代表要用中文回；使用者用英文就用英文。

**等你清單**：STATUS 裡固定一節 `## 等你（不擋 loop）`，每項一行 `- [目視|核准|素材|其他|決定] <要做什麼>：<位置或解除什麼>`。放的是要使用者做、但不需要停下 loop 的事；擋住 loop 的決定在 NEEDS-USER。實作輪負責增刪，run 主 session 負責讓使用者一直看得到。**代理發現的新工作只能提案**（`- [核准] 提案 <ID> <一句>：<切片記錄路徑>｜提於 <YYYY-MM-DD>`），使用者核准才進 PLAN；放滿 `LOOP_PROPOSAL_TTL` 天（預設 7；用天數不用切片數，切片變小之後十個切片兩小時就過了）沒處理的由實作輪移到 `## 擱置提案`。計數看 `check` 的 `pending=`。

**提議可證偽**：任何代理寫進 PLAN、NEEDS-USER、ADR 或給使用者的提議（驗收條件、方案、提案、規則修改）都附 `達成判準：…；沒達到：…` 與 `最可能錯在哪：<具體、可查證>` 兩行；寫不出「沒達到」的只能標記錄用。reviewer、決策輪、resolve 審查時核對這兩行。

**判準要做得到、夠輕**（誰寫或抄驗收條件都一樣，含核准提案時抄進 PLAN；實作輪與決策輪的協定裡各有同樣四條）：
- **先確認做得到**：要在某個狀態下驗的（例如免費遊戲中、server 模式、某個錯誤發生時），先查程式（或叫 explorer）確認觸發得出來、用什麼觸發，寫進判準；查不出就不寫成必過條件。同一項的幾條判準要能同時成立（牽涉既有差異的先查改前的值）。
- **只驗這次必要的**：開發中的項目只驗改到的東西改對了沒有；跨版本、多尺寸、多語系的完整矩陣留給需求最後一起驗的那一項與發布前回歸。
- **追不到要有退路**：「零差異」「完全相同」這類判準附退路（門檻、最多重跑幾次、追不到改看圖或記錄用）。
- **畫面看圖**：畫面類判準先看成品截圖再寫，驗收含「看圖確認沒有裁切、變形、重疊、不置中、文字截斷」（有 visual-qa 由它判定），不寫跨版本的像素等式，數字只寫規格本來就有的。

**不做的寫法**：使用者或決策輪決定某個 PLAN 項目不做 → 狀態改 DONE、加一行 `- 結果：不做（<NU ID>：<一句原因>）`，不刪項目（文件檢查只准刪 DONE 項）。**決定後只驗受影響的部分**：BLOCKED 改回 TODO 的項目已有證據時，在驗收加一行 `- 決定後只驗：<受決定影響的部分>；沿用：<證據路徑>`，下一輪不整套重跑。

**排輪**（把項目寫進 PLAN 的人都要做：resolve、run 主 session、套用需求或核准提案的實作輪；工作者不替既有項目改分組）。一輪＝一個切片＝一個工作者、收尾一次 gate、一次審查、一份切片記錄；一輪可以做 PLAN 的好幾個項目，各自保留 ID、驗收與 commit。目的是同一批修改做完再驗一次，不是每個小改動都付一次整套檢查、審查與記錄。適用所有專案，不限多版本：
1. **能一起建置、一起驗的放同一輪**：PLAN 裡相鄰、建置對象與驗證方式相同的小項目合成一輪。每項的針對性驗收（改到了嗎、改對了嗎）各做各的；建置、開瀏覽器或模擬器、整級 gate、審查、記錄這些共用步驟一輪一次，在全部改完的成品上做。
2. **同一個改動要做 N 份**（多版本、多平台、多語言 SDK、多個服務、全 repo 遷移）：先導一項自己一輪，定做法並完整驗；其餘照做法相近分組、每組一輪、只驗該組特有的；最後一項「全部一起驗」（跑既有測試與完整矩陣，不寫新功能），它過了整個需求才算完成。先導那一輪收尾時把各組「只驗哪些」寫進它們的項目（範圍不變的調整）。
3. **高風險路徑單獨一輪、完整驗**（指令檔列的路徑，例如 server、共用核心、資料遷移、引擎補丁）；需求同時碰高風險與其他部分時，高風險部分先自己一輪。
4. **分組寫進 PLAN 時就定**：同輪的每一項加 `- 同輪：<ID>、<ID>`（同組的其他項目；理由寫在後面的全形括號裡），同組必須相鄰、gate 級別與獨占標記相同。工作者不臨場加。一輪放多少由寫 PLAN 的人評估（能一起建置、一起驗，參考相似項目的切片記錄估做不做得完），不設固定數字。工作者做不完（時間、上下文不夠）就直接拆：已做完的照常驗、審、commit，沒做的留在原位置維持 TODO，下一輪自然接著做；一項做到一半的照「拆成連續子項」（範圍不變、留原位）。這不是停止條件：不開 NEEDS-USER、不問人，切片記錄寫明拆了什麼。
5. **合併評估（必做）**：每次新增 PLAN 項目（插需求、核准提案、套用 `需求：` 項目）之前，列出還沒開始的輪（TODO 項目照 `同輪` 分組；`check` 的 `rounds=`），逐個新項目寫明「併進 <ID> 那一輪」或「不併：<理由>」（建置對象或驗證方式不同、高風險、相依順序），寫在該需求的「套用方式」或切片記錄裡。新工作優先併進還沒開始的相關項目（擴大那一項的範圍與驗收，不另開）；DONE 的項目不改，另開。新項目可以放到要併的那一組旁邊；搬動既有項目是改 PLAN 順序，要使用者同意。
6. **里程碑**：新增或併入之後，看這批工作做完產品會不會到一個能整體驗收的狀態（使用者拿得出來用或展示）；會的話建議在那一組最後一項加 `- 里程碑：<名稱>｜完成後：驗收[、audit（範圍：…）]`，使用者同意才寫。里程碑標在項目上、不標在輪次上：輪數事先算不準（停下、重做、決策輪都佔輪）。
7. 實作輪的提案附 `- 可併進：<還沒開始的項目 ID>｜無`，核准時照它併，那一項已經開始了就自己一輪。

原則：狀態在 repo 不在對話；一輪一個切片，做完就結束；驗收狀態只有一個來源；需要人決定的事寫進檔案等人，不硬做。**決策政策（TECH／AUTH 分類、例外、supervisor 寫入流程）只存在 `$A/decide.md`，指令檔不抄全文**，只放 repo 專屬的補充。

# 角色與模型需求

這個 skill 不指定模型。四個角色（init session、run 主 session、實作輪、決策輪；resolve 用決策輪的設定）各做什麼、需要什麼能力，以及選模型時怎麼對照平台官方說明，寫在 `$A/init.md` 的「角色與模型需求」，只有 init 選模型時要讀。

三個長期角色的模型與強度記在 repo 的 `.claude/settings.json` 的 `env`，init 開場讓使用者選、一律明寫：`LOOP_MODEL_IMPLEMENT`／`LOOP_EFFORT_IMPLEMENT`（實作輪）、`LOOP_MODEL_DECIDE`／`LOOP_EFFORT_DECIDE`（決策輪）、`LOOP_MODEL_MAIN`／`LOOP_EFFORT_MAIN`（run 主 session）。`run-round.sh` **沒有後備預設**，工作者的值沒設就拒絕啟動；主 session 不能改自己的模型，所以 run 只拿它比對、不符時請使用者確認。子代理（`.claude/agents/` 的 reviewer、decider、explorer、doc-writer，有畫面的 repo 另有 visual-qa）預設跟某個角色同一組，init 時可選「個別指定」，寫成選填的 `LOOP_MODEL_<子代理>`／`LOOP_EFFORT_<子代理>`（見 `$A/init.md`「角色與模型需求」）。init session 只用一次，不存設定，靠開場自我檢查。

**平台**：`run-round.sh` 用 Claude Code 的 `claude -p` 啟動工作者；run 主迴圈也用到 Claude Code 的背景執行與完成喚醒、TaskStop、AskUserQuestion，以及桌面 app 的標題與推播（缺後兩者時有降級規則）。其他平台見 `$A/RUNNER.md`：它寫明執行器必須保證的行為、主迴圈需要的平台能力與替代做法、驗收清單，讓該平台的 AI 寫出自己的執行器。

---

# 子指令

每個子指令的協定在本 skill 目錄的 `assets/` 下。開始前先用 Read 把對應的檔案**整份讀進來**，再照它做；不要憑記憶、不要只讀一段：

- `init` → `assets/init.md`
- `run` → `assets/run.md`（它開頭會叫你先讀 `assets/run-start.md`）
- `resolve` → `assets/resolve.md`
- `audit` → `assets/audit.md`

**上下文被壓縮之後**：Claude Code 會把長對話換成摘要（閒置約 1 小時、上下文達 20 萬時的閒置壓縮最常見，run 主 session 最容易遇到）。壓縮後本檔原文還在，但上面讀進來的協定只剩檔名，摘要裡的流程會漏細節。所以只要看到對話開頭是「This session is being continued from a previous conversation」的摘要，或 `check` 印出 `reread=yes`，就先停下手上的事：把你這個子指令的協定整份重讀（run 照 `run.md` 的「上下文被壓縮之後」恢復狀態），再繼續；不要照摘要裡記得的流程做。桌面 app 工具（`set_session_title`、`set_unread`、`get_session`）的 `session_id` 一律是字串 `"self"`，不是 `CLAUDE_CODE_SESSION_ID`。

本 skill 目錄就是載入時系統訊息寫的「Base directory for this skill」（repo 層 `.claude/skills/autoloop`，或使用者層 `~/.claude/skills/autoloop`）。「寫入使用者的決定」是 run 與 resolve 共用的流程，留在本檔最後。

**`run-round.sh` 認的是呼叫當下目錄的 git 根目錄**（`check` 印成 `root=`）。三個子指令一律在 repo 根目錄呼叫它，同一個命令裡 `cd` 到別處（例如 scratchpad 的 clone）之後就不要再呼叫；篩 `check` 的欄位時一定連 `root=` 一起留著看，`root=` 不是這個 repo 就整筆作廢、回到 repo 根目錄重跑，不拿它判斷有沒有輪次在跑。

---

# 寫入使用者的決定（run 與 resolve 共用）

誰可以寫：**resolve**（靠 `.autoloop/hold` 佔住兩輪之間的空檔；標記從放下到拆掉全程要有心跳，等輪次結束的期間也要，一律 `touch -c`，和 `.loop.lock` 同一套規則，見 resolve「寫入」）與 **run 主 session**（它自己就是開輪的人，沒有輪次在跑時直接寫，不需要 hold）。**init 不走這段**：它不在 loop 跑著的時候寫。所有 writer 共同的規矩：**不刪別人的標記**：`.autoloop/hold` 只有 `hold-session` 是自己時才刪，`STOP` 只有 `stop=` 是自己的角色時才刪；看到別人的就停下來講清楚，不接手。**改狀態的步驟一步一個命令**：commit、`rm STOP`、刪 hold、刪 parked 各自單獨執行並看結束碼，前一步確認成功才做下一步；不串在同一段腳本或 `&&`／`;` 鏈裡，不靠 `set -e`。**只寫純文件**：NEEDS-USER、PLAN、STATUS、ADR 狀態、使用者核准的指令檔措辭、LICENSE／NOTICE 這類純文字；程式碼、測試、腳本、`.claude/` 設定與 agents 檔一律不碰，寫成 RESOLVED 的 `需求：` 項目交實作輪，實作輪也碰不到的：子代理檔的建立與對齊建議重跑 `/autoloop init`，其餘（`.claude/` 其他設定、指令檔的規則）列給使用者自己改。

1. 確認沒有輪次在跑：`bash $RR check` 的 `round-running=no`，`.loop.lock` 不存在或依指令檔的心跳規則已過期。否則不寫。
2. 寫 `STOP`，內容一行 `by=<resolve|run> session=<CLAUDE_CODE_SESSION_ID> at=<ISO> items=<要寫的項目>`（repo 的 harness 只看檔案存不存在，內容讓 `check` 的 `stop=` 分辨是誰放的），再確認一次 `round-running=no`；resolve 另外確認 `hold-session` 仍是自己（見 resolve「寫入」第 5 步）。
3. 依 repo 指令檔的 Supervisor 規則（可改的範圍、文件檢查）改文件。新項目（NU、PLAN、提案）的號碼到這一步才定：重讀 NEEDS-USER、PLAN、STATUS 與最近的切片記錄，取下一個沒用過的（討論時用暫名，輪次可能在你等空檔時用掉同一個號碼）。
   - NEEDS-USER：該項「使用者決定」欄寫內容與日期（YYYY-MM-DD，使用者）。狀態：決定在這次寫入就全部落地（下面幾條改完 PLAN，沒有留給實作輪的「套用方式」）→ 直接 `APPLIED`；還有要實作輪做的（`需求：` 項目、PLAN 在停止清單裡、改指令檔的規則）→ `RESOLVED`。不要為了記帳留 RESOLVED：PLAN 沒有 TODO 時，只為套用它而開的實作輪可能被 repo 的開場腳本以「PLAN 沒有 TODO」擋下。
   - 決策輪分流時標成 BLOCKED、阻擋欄寫「<該項 ID>（等使用者決定）」的 PLAN 項目：改回 `TODO`（位置不動），已有證據的照上面「決定後只驗受影響的部分」加一行；決定是不做的照「不做的寫法」。PLAN 在停止清單裡就寫進該項「套用方式」，交給實作輪。
   - 決定改變切片範圍、驗收條件或新增項目：PLAN 不在停止清單裡就直接改它擋住的項目；在停止清單裡（有未提交的修改）就只寫進該項的「套用方式」，交給實作輪連同切片一起提交。
   - **使用者主動提的需求**（插需求，不是回答既有項目）：在 NEEDS-USER 新增一項，用下一個號碼，標題 `需求：<一句>`（用 repo 文件的語言），狀態直接 `RESOLVED`、類別 `AUTH`（使用者明講的需求本身就是授權）。「使用者決定」欄照抄使用者原話與日期；「套用方式」寫四件事：做什麼（新增 PLAN 項目／改既有 PLAN 項目／改指令檔的規則）、放哪裡（插到最上面＝下一輪就做／排在 <ID> 之後／排最後；改規則不用）、使用者講到的驗收或限制、「排輪」第 5 點的合併評估（併進哪一輪或不併的理由；要分組的寫出分組；使用者同意的里程碑標記）。其餘欄位照 repo 格式填（例如擋住：無）。寫入者**不自己改 PLAN 或指令檔、不替需求補規格**：下一個實作輪開場把它寫成 repo 格式的 PLAN 項目或改規則，再改 APPLIED。**例外**：使用者拍板的內容已經是完整的 PLAN 項目（ID、目標、驗收條件含「達成判準／沒達到」與「最可能錯在哪」、gate、位置），而且不改任何既有項目 → 直接插進 PLAN 指定位置（狀態 TODO），不開 NEEDS-USER 項目。
   - **核准提案**（使用者回應等你清單的 `- [核准] 提案 <ID> …` 行）：核准 → 讀切片記錄 `## 提案` 的那一項，先照「判準要做得到、夠輕」核對它的判準（不原樣照抄：觸發不出來、互相矛盾、塞了完整矩陣的，問使用者之前就講出來、照使用者的決定改），做「排輪」第 5 點的合併評估（提案的 `可併進` 那一項還沒開始就併進去），再照 repo 的 PLAN 格式插到它建議的位置（使用者另指定位置就照使用者的），狀態 TODO，兩行判準與疑點原樣帶過去，驗收含對負載敏感的量測就在標題加 `[獨占]`（或照 repo 格式加欄位 `- 獨占：是`）；PLAN 在停止清單裡（有未提交修改）就改走 `需求：` 項目的寫法交實作輪。不核准 → 把那一行移到 STATUS 的 `## 擱置提案` 節（沒有就建立，保留記錄路徑）。兩種都從等你清單刪掉該行。
   - 使用者處理掉的等你清單項目（包括這一項的 `[決定]` 行）：從 STATUS 的等你清單刪掉；目視驗收的結論寫進 STATUS 對應的里程碑或項目。
4. 跑 repo 的文件檢查（若有）。記下 `git rev-parse HEAD`。只 `git add` 明確路徑，不含停止清單裡的檔案；`docs:` commit（訊息照 repo 的 commit 規則，例如標題長度）；不 push。
5. **確認寫入成功**，三項都成立才算：commit 的結束碼是 0；`git rev-parse HEAD` 和第 4 步記下的不同；`git diff --cached --quiet -- <你 add 的路徑>` 結束碼 0（只看自己 add 的路徑，停止清單裡本來就 staged 的不算）。commit 被 hook 以訊息本身退回（標題長度、前綴、格式）→ 在 STOP 保護下改訊息重試（resolve 重試前先 `touch -c .autoloop/hold`），不碰任何標記；因為別的原因被擋（文件檢查、內容），或重試後仍不成立 → 寫入失敗。
6. 寫入成功 → `rm -f STOP`（只刪自己放的：`check` 的 `stop=` 是自己的角色），回報 commit hash 與寫了什麼。寫入失敗 → **STOP 留著**：工作者開場看到 STOP 就不開工，主 session 看到 `stop=<你的角色>` 就通知並停，loop 不會在只 staged、沒 commit 的文件上做事；`.autoloop/parked` 不刪、不叫主 session 繼續；暫存區原樣留著，照實回報被退回的訊息、還在暫存區的路徑、STOP 是誰放的。修好後由同一個 writer 從第 4 步再做，成功了才走這一步的成功分支。
