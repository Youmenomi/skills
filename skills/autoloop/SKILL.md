---
name: autoloop
description: 自動開發 loop，一個 skill 三個子指令。`/autoloop init`：把 repo 準備好（新 repo 從零建 harness；已有 harness 的瘦身指令檔），讓使用者選模型，寫允許規則、ignore 與版本標記。`/autoloop run`：本 session 當主迴圈，每輪直接呼叫本 skill 的 run-round.sh 開一個獨立的 claude -p 工作者（NEEDS-USER 有 OPEN 就開決策輪，否則開實作輪），清理、留一行摘要、再開下一輪；要人決定的事由決策輪分流，loop 先做不受影響的項目，只有全部被擋、有半成品或上下文超標時才推手機通知並停下。`/autoloop resolve`：loop 停下或有事等使用者時叫它，講清楚為什麼停、要決定什麼、建議怎麼選，使用者拍板後照 supervisor 流程寫入決定，並可通知主 session 繼續。repo 裡不放任何腳本。
---

# 用法

- `/autoloop init`：每個 repo 做一次；本 skill **重新安裝後**再做一次（版號沒變也要：安裝時產生的 `BUILD` 不同，`run-round.sh` 就不開輪，正在跑的 loop 會在這輪結束後自己停）。
- `/autoloop run`：在已 init 的 repo 啟動或接續 loop。
- `/autoloop resolve`：loop 停下來、或等你清單有事時用。另開一個 session 叫它，它講清楚狀況、給建議，你拍板後它把決定寫進 repo，再問你要不要通知主 session 繼續。
- 沒給子指令：看 repo 有沒有 `.claude/autoloop.json`，沒有就當 `init`，有就當 `run`，並說一句你選了哪個。

本 skill 的所有執行檔都在安裝目錄的 `assets/`：`run-round.sh`（輪次啟動器）、`decide.md`（決策輪 prompt）、`implement.md`（實作輪 prompt）、`ctx-usage.sh`、`VERSION`（semver）、`RUNNER.md`（執行器規格，給 Claude Code 以外的平台）。skill 可以裝在 repo 層或使用者層，所以路徑要用找的，而且要以**文字形式**記住，因為允許規則是字串比對：
- repo 層：`.claude/skills/autoloop/assets`（相對 repo 根目錄）
- 使用者層：`~/.claude/skills/autoloop/assets`（**寫 `~`，不要展開成 `/Users/...`**）
下文寫作 `$A`。`init` 把找到的那個字串寫進 `.claude/autoloop.json`，`run` 之後一律照那個字串呼叫，例如 `bash ~/.claude/skills/autoloop/assets/run-round.sh implement`。

**`LOOP-STATUS` 行**只屬於工作者（`implement.md`、`decide.md`）的回覆；init、run 主 session、resolve 對使用者說話時都不要加。

**語言**：對使用者說的話、選單的題目與選項，一律用使用者的語言（看對話；對話還沒有內容時看 repo 文件的語言）。skill 本身用中文寫，不代表要用中文回；使用者用英文就用英文。

**等你清單**：STATUS 裡固定一節 `## 等你（不擋 loop）`，每項一行 `- [目視|核准|素材|其他] <要做什麼>：<位置或解除什麼>`。放的是要使用者做、但不需要停下 loop 的事；擋住 loop 的決定在 NEEDS-USER。實作輪負責增刪，run 主 session 負責讓使用者一直看得到。計數：`awk '/^## 等你/{f=1;next} /^## /{f=0} f && /^- \[/' docs/progress/STATUS.md | wc -l`（路徑依 repo 的指令檔）。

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

# init

init 先做**開場**（自我檢查、平台、選模型），再分三段：**診斷**（唯讀，任何時候都能跑）→ **計畫**（給使用者看一次）→ **執行**（只做能做的）。repo 不乾淨、harness 不相容都不是拒絕的理由；只有下面標「擋」的情況不寫入，其餘照做，做不了的列成「run 之前你要做的事」。**沒有 AskUserQuestion 可用時（headless，例如 `claude -p`）**：沒人能選模型或同意改動，所以 (1) 使用者必須先把設定寫好（見開場第 3 步），沒寫好就在開場停下，不做診斷；(2) 設定齊全時也只做開場檢查、診斷與計畫，任何檔案都不寫、不 commit，「自動」項目也一樣，結尾請使用者在一般 session 重跑以執行。

## 0. 開場（讀 repo 之前）

1. **自我檢查**：拿自己目前的模型與推理強度對照「init session」的需求。強度用 `printenv CLAUDE_EFFORT` 取得（Claude Code 會設成 low／medium／high／xhigh／max；上下文裡的 `<reasoning_effort>` 數字沒有對應表，不要拿它推斷）；其他平台用它自己的方式，拿不到就說拿不到，不要猜。不符或拿不準 → 用 AskUserQuestion 說明判斷（目前是什麼、init 需要什麼、你平台上建議哪個模型與強度），讓使用者選「切換後重跑（建議）」或「照目前的繼續」；選切換就停，什麼都不做。headless 時問不了：明顯不足就停下並建議，拿不準就繼續並在報告開頭註明。
2. **平台**：這裡是 Claude Code 且有 `claude` CLI → 照常。不是 → 說明 `run-round.sh` 與 run 主迴圈依賴 Claude Code，請使用者看 `$A/RUNNER.md`；使用者同意時，依 RUNNER.md 為這個平台寫一支執行器（放哪裡由使用者決定，路徑之後寫進 `.claude/autoloop.json` 的 `runner`），並逐項跑過 RUNNER.md 的驗收清單；通過前不建議執行 run。其餘 init 步驟照做。
3. **選模型**：先讀 repo 的 `.claude/settings.json`（及 `.claude/settings.local.json`）的 `env`。六個 `LOOP_MODEL_IMPLEMENT`／`LOOP_EFFORT_IMPLEMENT`／`LOOP_MODEL_DECIDE`／`LOOP_EFFORT_DECIDE`／`LOOP_MODEL_MAIN`／`LOOP_EFFORT_MAIN` **都有值** → 只問一題 AskUserQuestion「沿用目前的模型與強度？」，題目裡列出三個角色目前的「模型 / 強度」，選項「沿用（建議）」／「重新選擇」。選沿用就**不查官方說明、不問三題**，這六個鍵在「寫設定」時原樣保留。選「重新選擇」，或六個值不齊（已有的標成「目前」、只補問缺的角色也可）→ 才依「對照方法」查官方說明，再用一次 AskUserQuestion 問三題——實作輪、決策輪、run 主 session。每題的選項是「模型 / 強度」組合（2–4 個，例如同一模型的兩個強度、或兩個模型），最符合的放第一個並標「（建議）」，每個選項的說明寫官方定位與為什麼適合這個角色；選單內建的「其他」讓使用者自己輸入任何組合。**寫進設定的一定是使用者選的**，AI 不代選；使用者三題都選建議，就等於交給 AI。結果在「寫設定」寫進 `env`。
   **headless 時不問、也不用任何預設值**：讀 repo 的 `.claude/settings.json`（及 `.claude/settings.local.json`）的 `env` 與目前的環境變數，`LOOP_MODEL_IMPLEMENT`、`LOOP_EFFORT_IMPLEMENT`、`LOOP_MODEL_DECIDE`、`LOOP_EFFORT_DECIDE`、`LOOP_MODEL_MAIN`、`LOOP_EFFORT_MAIN` 六個都要有值。缺任何一個 → 停下，不做診斷，回報缺哪幾個，並給出可以直接貼進 `.claude/settings.json` 的 `env` 片段（依「對照方法」查過官方說明後填好，註明是建議），請使用者寫好後重跑。六個都有 → 拿它們對照角色需求，明顯不符的在報告裡指出（不擋），再繼續診斷。

## 1. 診斷（唯讀）

逐項檢查，結果記成一張表（項目、現況、分類）：

1. **找 `$A`**：`ls .claude/skills/autoloop/assets/VERSION` 有就用 repo 層，否則 `ls ~/.claude/skills/autoloop/assets/VERSION`。都沒有 → **擋**：請使用者先安裝 skill，結束。
2. **環境**：先跑 `bash <$A 的文字路徑>/run-round.sh check`（唯讀，什麼都不改），它印出 perl、claude CLI、輪次是否在跑、`.loop.lock` 年齡、STOP、sweep 會殺哪些程序。再補：`uname` 是 Darwin 或 Linux（原生 Windows 不支援，請用 WSL）；`perl` 在 PATH（macOS 與 Linux 內建；`run-round.sh` 與 `ctx-usage.sh` 只依賴它）；獨立 CLI 已安裝（預設 `~/.local/bin/claude`，可用 `CLAUDE_BIN` 指定；沒有就給 `curl -fsSL https://claude.ai/install.sh | bash`）且 `claude auth status` 的 `loggedIn` 為 true（否則請使用者在終端機執行 `claude` 登入，憑證由使用者親自處理）。缺任何一項都不擋 init，列成「你要做」（run 需要它們）。
3. **輪次狀態**（看 `check` 的 `round-running`、`loop-lock`、`stop`、`marker`）：有輪次在跑，或 `.loop.lock` 在 30 分鐘內有更新（依指令檔的心跳規則）→ **擋**：只輸出診斷，不寫入。init **不放 `.autoloop/hold`、不放 `STOP`、不等空檔**，那些是 resolve 與 run 的機制。`marker` 和 `version`/`build` 不同（skill 重新安裝過）→ 告訴使用者：這輪結束後 `run-round.sh` 會拒絕開下一輪（結束碼 77），主 session 會自己停，等 `round-running=no` 再跑一次 init 就好；`marker` 相同、只是要改設定 → 請使用者先到主 session 說「停」，等這輪做完再跑 init。只有 `STOP` 檔 → 列成「你要做」：確認不需要後刪掉，否則 run 會一直回 STOPPED。
4. **git 狀態**：不是 git repo 或沒有任何 commit → 列成「需同意」：`git init` 並做第一個 commit。有進行中的 merge、rebase、cherry-pick（`.git/MERGE_HEAD`、`.git/rebase-*`）→ **擋**。否則把 `git status --porcelain` 分成三類：
   - **乾淨**。
   - **與停止記錄完全一致**（NEEDS-USER 停止項或 STATUS 記下的未提交清單）：harness 停在停止狀態是正常的，不影響 init；記下 run 會續做哪個 PLAN 項目。
   - **其他未提交檔**（使用者自己的半成品等）：init 只 `git add` 明確路徑，所以不影響 init 本身；但 loop 的第一輪會因「未提交檔對不上停止記錄」而停，列成「你要做」：run 之前先 commit 或處理掉。其中若有 init 要改的檔（指令檔、`.claude/settings.json`、`.gitignore`、`.claude/autoloop.json`，新 repo 另含 `docs/progress/`）→ 那幾個檔**擋**：請使用者先 commit，其餘照做。
   一律不 reset、stash、覆寫、刪除使用者的檔。
5. **模式**：
   - **新 repo**：沒有指令檔的 loop 協定、沒有 `docs/progress/PLAN.md` → 執行時走「建立 harness」再「寫設定」。
   - **已有 harness**：有協定與進度檔 → 走「瘦身指令檔」再「寫設定」。
   - **已 init 過**：有 `.claude/autoloop.json` → 版本或 assets 路徑和現在不同就更新它與允許規則；其餘照下面的相容性與設定檢查補齊。
6. **harness 相容性**（已有 harness、已 init 過）：
   - 指令檔：AGENTS.md 或 CLAUDE.md 只能有一個生效（有 CLAUDE.md 時 AGENTS.md 不會被讀）；兩個都有 → 列成「需同意」。
   - NEEDS-USER 格式：`grep -cE '^#{2,4} +NU-[0-9]+.*\bOPEN\b'`（run 用來挑決策輪的同一條）抓得到 OPEN 項目的標題行嗎？檔案存在、裡面有待決事項卻抓不到（例如整份是一份停止報告、以「檔案存在＝未處理」為規則）→ **缺口**：決策輪不會啟動，所有停下都會變成實作輪回 ASK_USER 由使用者處理。列成「需同意」，二選一：(a) 把現有待決事項改寫成標準格式的項目（純文件，init 自己做）；(b) 指令檔的規則也依賴舊格式（例如「檔案存在＝未處理」）時，改成 PLAN 加一個「NEEDS-USER 格式對齊」項目（PLAN 已有等價項目就只註明它要先做；插在最前面會動到 PLAN 順序，要明講）。
   - Loop 協定：指令檔有沒有 STOP 檔檢查、`.loop.lock` 與心跳、停止記錄、`LOOP-STATUS` 之外的回覆要求衝突。缺的列成「需同意」的指令檔修改。
   - OPEN 與 BLOCKED：開場腳本或指令檔是不是「只要 NEEDS-USER 有 OPEN（或 OPEN AUTH）就不開工」？是 → **缺口**：決策輪分流後 loop 仍會整個停下，先做不受影響的項目這件事不會發生。列成「需同意」：改成「OPEN 不擋開工、BLOCKED 跳過；只有停止項的半成品還在等決定時不續做」。開場腳本會在工作樹與停止清單一致時直接續做該項目、不看它是不是還 OPEN 的，一併指出（run 主 session 會在這種情況先停下，但腳本最好也擋）。
   - 等你清單：STATUS 有沒有 `## 等你（不擋 loop）` 一節、格式對不對。沒有、或有類似的段落但標題或格式不同（例如「仍需使用者」散在一段文字裡）→ 列成「需同意」：建立或改寫成標準格式，把現有的待辦（待目視的截圖、待核准的清單、PLAN 裡阻擋者是使用者的項目）逐項搬進去。
   - 決策政策全文、執行方式：見「瘦身指令檔」。
7. **設定**：`.claude/autoloop.json`、允許規則、`.gitignore` 的 loop 條目缺哪些（`check` 的 `ignored=no` 代表 `.autoloop/` 還沒被 ignore）；gates 用到的長駐程序是否在 `run-round.sh` 的 `SWEEP_PATTERN`（vite、node、npm、blender、cargo、playwright、chrom*、python、tail…）裡；`check` 的 `would-kill` 不是空的（例如使用者開著的 dev server）→ 列成「你要做」：run 每輪結束都會清掉它們，要保留就改 `LOOP_SWEEP_PATTERN` 或別在 repo 目錄裡跑。用最近幾個切片記錄的實際耗時估 `LOOP_TIMEOUT`（最長一輪的兩倍）與 `LOOP_BUDGET`。
8. **新 repo 的盤點**：建置／測試／lint 指令、既有指令檔、測試工具、既有進度文件與大小、gates 會不會啟動長駐子程序。

可調參數都放 repo 的 `.claude/settings.json` 的 `env`，不碰全域設定：`LOOP_MODEL_IMPLEMENT`／`LOOP_EFFORT_IMPLEMENT`／`LOOP_MODEL_DECIDE`／`LOOP_EFFORT_DECIDE`／`LOOP_MODEL_MAIN`／`LOOP_EFFORT_MAIN`（開場選的）、`LOOP_TIMEOUT`（秒，預設 5400）、`LOOP_BUDGET`（美元，預設 20）、`LOOP_SWEEP_PATTERN`、`LOOP_CTX_WINDOW`（主 session 的上下文視窗 token 數，`ctx-usage.sh` 猜不準時設）、`LOOP_NOTIFY_CMD`（非桌面 app 環境的通知指令）、`LOOP_BACKGROUND_TASKS`（預設不設：工作者沒有背景子代理與背景指令，Bash 一律前景、單次上限等於 `LOOP_TIMEOUT`；只有確定需要背景時才設 `1`）。

## 2. 計畫（給使用者看一次）

把診斷結果整理成一張表，每個要做的事標一類：
- **自動**：init 自己做、不改使用者規則的事——`.claude/autoloop.json`、允許規則、`.gitignore` 條目、開場選好的模型與強度寫進 `env`、`check` 試跑。
- **需同意**：改指令檔（瘦身、補協定、相容性缺口）、PLAN 加項目、`git init`、`env` 參數建議。每項寫三件事：改哪裡（白話，例如「AGENTS.md 第 9、10 節」）、改了會怎樣、不改會怎樣；標出建議做或不做與一句理由。要改的段落原文與替換文字放在表下面，給想細看的人。
- **你要做**：只有使用者能做的——登入、刪 STOP、commit 自己的半成品、AUTH 決定。
- **擋**：哪些檔或哪個步驟這次不能做、為什麼。

新 repo 另外一次問三件事：指令檔用哪個檔名；哪些檢查每切片必跑、哪些 milestone 才跑、哪些定期跑；允不允許 push，以及這個 repo **額外**要問人的動作（`decide.md` 已涵蓋刪已追蹤檔、遠端操作、放寬 gate、改驗收或方向、改 PLAN 順序、改寫 history、付費、核准 ADR）。

確認「需同意」的項目分兩步，讓不想細看的人一鍵完成：
1. 先在對話裡貼出上面那張表，然後一題 AskUserQuestion（單選）：「照建議做（建議）」——做所有標建議的項目；「逐項選」；「需同意的都不做」——只做自動項目。選項說明寫清楚各自會做哪幾項。
2. 選「逐項選」才再問一次（多選）：每個需同意的項目一個選項，標籤寫白話（例如「精簡 AGENTS.md 的決策規則」，不要只寫節號），建議做的標「（建議）」，說明寫改了會怎樣。超過 4 項就拆成多題。
表裡沒有任何需同意的事（例如已是最新）就不用問，直接說並執行自動項目。

## 3. 執行

只做「自動」與使用者同意的項目，跳過「擋」的檔。新 repo 依序走「建立 harness」→「寫設定」；已有 harness 走「瘦身指令檔」→「寫設定」。

### 建立 harness（新 repo）

指令檔 200 行內，用一般 Markdown 連結指向其他文件，不用 @ 匯入。章節固定：

1. **邊界與工程規範**：從既有文件濃縮，不複製整份規格。
2. **Gates 分級**：每切片／milestone／定期三級，各列實際指令。不得為綠燈刪測試、放寬 tolerance、重跑到綠。pre-commit 只檢查變動檔；完整掃描留在完整 CI。
3. **Loop 協定**：開場先跑開場腳本（`npm run loop:start` 或等價，結束碼 0＝有工作且已建 lock、3＝停止條件、4＝STOP 檔或另一輪進行中），讀 STATUS、PLAN、NEEDS-USER，必要時讀 CODEMAP；有 RESOLVED 的 NEEDS-USER 項目先套用再開工。NEEDS-USER 有 OPEN 項目本身不是停止條件（決策輪會把它擋住的 PLAN 項目標 BLOCKED）；工作樹有停止項的半成品、而該項還是 OPEN 時不續做。中間只做 PLAN 最上面一個 TODO（BLOCKED 跳過）；每個長步驟前 `touch .loop.lock`；中途發現 STOP 只回報不改檔。結尾跑適用 gates、請 reviewer 子代理看實際 diff、commit、寫切片記錄 `docs/progress/log/<切片ID>.md`、更新 STATUS 與驗收狀態、RESOLVED 改 APPLIED、`rm -f .loop.lock`。
4. **定期完整檢查**：距上次完整 CI 超過 24 小時或已完成 5 個實作切片時，該輪只跑完整 CI；失敗寫 NEEDS-USER 並停止。
5. **停止條件與停止記錄**：STOP 檔；同一切片連續兩輪 gates 不過；需要人決定；工作樹的未提交檔與停止項清單不一致；STATUS 起點核對不符；PLAN 無 TODO。停止時只提交 NEEDS-USER 與 STATUS 的停止記錄，`git status --porcelain` 原樣寫進該項。例外（可帶著 BLOCKED 提交）的三個條件同時成立才適用，且不得把驗收項改 PASS。
6. **單一 writer**：同一時間只有一個代理寫 working tree；子代理只做調查與審查；supervisor（決策輪）寫入前建 STOP、寫完移除。
7. **PLAN 規則**：順序由使用者決定；代理可拆分項目、標 DONE、把新項目插在最後一項之前；每項含 ID、目標、驗收條件與驗證指令、狀態；200 行內。
8. **NEEDS-USER 格式與本 repo 的補充**：每項 `### ID 標題 — OPEN|RESOLVED|APPLIED — TECH|AUTH`，含背景、選項、建議、擋住的 PLAN 項目、使用者決定、套用方式。寫一句：「決策政策（哪些可由 supervisor 決定、例外、寫入流程）見 autoloop 的 `decide.md`；本 repo 額外必須問使用者的動作：…」。writer 在輪中遇到 TECH 問題可交 `decider` 子代理，ESCALATE 才寫 NEEDS-USER。
9. **ADR 規則**：架構決定以 PROPOSED 提交並寫 NEEDS-USER，核准前不做依賴它的切片。
10. **腳本規則**：`scripts/harness/*.sh` 一律 `set -eu`；有逾時的 gate 逾時要終止整個程序群組並清暫存；每輪結尾不得留下背景程序。
11. **Git 規則**：小而完整的 commit，Conventional Commits；不 push、不開 PR、不改全域設定。
12. **環境備註**：機器、工具版本、已知的環境坑。
13. **執行方式**：「用 `/autoloop run` 驅動，每輪由 autoloop 的 `run-round.sh` 啟動獨立工作者；逾時與費用上限可在 `.claude/settings.json` 的 `env` 設 `LOOP_TIMEOUT`、`LOOP_BUDGET`；log 在 `.autoloop/logs/`；版本標記在 `.claude/autoloop.json`。」

其他檔案：`docs/progress/PLAN.md`、`STATUS.md`（含起點核對值一行與 `## 等你（不擋 loop）` 一節）、`NEEDS-USER.md`、`log/`；機器可讀的驗收清單（`docs/progress/ACCEPTANCE.json`，每項有通過條件、負向案例、狀態 PASS／FAIL／BLOCKED／NOT_RUN／NA、證據路徑）；`docs/CODEMAP.md`（200 行內）；`docs/adr/` 與模板；`.claude/agents/`：explorer（唯讀調查，需求同 run 主 session）、doc-writer（只寫 docs，需求同 run 主 session）、reviewer（唯讀，審實際 diff 找錯，用實作輪的模型、強度再高一級）、decider（唯讀，輪中 TECH 決策，用決策輪的模型與強度）；模型寫法依平台的子代理格式，列在計畫裡給使用者確認；唯讀子代理用白名單腳本把 Bash 限制成唯讀。既有巨大的進度文件原文搬到 `docs/progress/archive/`。PLAN 第一項放「驗收稽核」；gates 會啟動長駐子程序時，第一個產品切片之前加「逾時終止與殘留清理」項目。

### 瘦身指令檔（已有 harness）

指令檔是使用者的規則，只動計畫裡使用者同意的段落，一次 `docs:` commit：
- NEEDS-USER 協定裡的 TECH／AUTH 分類細則、decider 核准流程、Supervisor 規則整節 → 換成第 8 章節那一句指向 `decide.md` 的話，加上本 repo 額外要問人的動作（從原文裡挑出 `decide.md` 沒有的）。整節刪掉會讓其他章節的 § 引用錯位時，保留標題只留一行指向。
- 結尾補「不得留下背景程序」（若缺）。
- 沒有說明怎麼驅動 loop 的段落 → 補第 13 章節「執行方式」。
- 相容性缺口裡使用者同意的修改。
- 指令檔若規定「起點核對值之後只能有 docs commit」，init 的 `chore:` commit 會違反它：在同一個 docs commit 裡把起點核對值移到那個 commit，不要放寬規則。
- 其餘章節不動。改完跑 repo 的文件檢查（若有）。

### 寫設定

1. `.claude/autoloop.json`：`{"version":"<cat $A/VERSION>","build":"<cat $A/BUILD，沒有就 none>","assets":"<$A 的文字路徑>"}`（非 Claude Code 平台另加 `"runner":"<執行器路徑>"`）。這是 repo 的版本標記：`version` 是 semver、只在發布時動；`build` 是安裝時產生的識別，每次重裝都不同。`run` 開場和 `run-round.sh` 每次開輪都要求兩者和 skill 完全相同，不同就要求重跑 init。
2. `.claude/settings.json`：`permissions.allow` 加 `"Bash(<$A 的文字路徑>/run-round.sh *)"`（例如 `Bash(~/.claude/skills/autoloop/assets/run-round.sh *)`；這是窄規則，auto 模式下仍有效、在分類器之前判定，主 session 啟動工作者才不會被臨場擋下）；新 repo 另加 `"effortLevel": "high"`、deny `git push`、只預先允許明確列出的安全指令。已有內容就合併，不動其他鍵。
3. `.gitignore` 確保有 `STOP`、`.loop.lock`、`.autoloop/`（沿用檔內既有的寫法，例如前導 `/`）。`.autoloop/` 放 autoloop 自己的執行狀態（`round.pid`、`hold`、`parked`、`main.json`、`logs/`），沒被 ignore 時 `run-round.sh` 拒絕開輪；`STOP`、`.loop.lock` 留在根目錄，因為 repo 自己的 harness 用它們。
4. `env`：開場選的六個 `LOOP_MODEL_*`、`LOOP_EFFORT_*`（一律明寫；使用者選「沿用」就不動這六個鍵），加上使用者同意的 `LOOP_SWEEP_PATTERN`、`LOOP_TIMEOUT`、`LOOP_BUDGET`。
5. 試跑 `bash <$A 的文字路徑>/run-round.sh check`，確認允許規則讓它不必核准就能跑；不要用 `sweep` 試跑（它會真的殺程序）。
6. commit（`chore: autoloop <版本>` 或與 harness 一起），只 add 明確路徑，不含停止記錄清單與使用者的未提交檔。不 push。

## 收尾


回報：改了哪些檔、commit hash、指令檔行數、gates 分級、`SWEEP_PATTERN` 與逾時／預算、本 repo 額外的 AUTH 動作、這次跳過（擋）的項目。然後列出 **「run 之前你要做的事」**（依順序，每項一句怎麼做）；清單是空的，下一步就是：「開一個 `<LOOP_MODEL_MAIN>` / `<LOOP_EFFORT_MAIN>` 的 session（寫出選定的值），執行 `/autoloop run`」。已在停止狀態的 repo 另說一句 run 第一輪會續做哪個項目。重新安裝後重跑的 init 要提醒：舊的 run 主 session 載的是舊協定，請把它「收掉」再開新的。

不做的事：不建立排程任務、不 push、不改 `~/.claude/` 下的任何檔、不跑實作輪、不在未經使用者同意下改指令檔內容。

---

# run

## 角色

你是主迴圈，不是 writer，也不是決策者。你**不改程式碼、不跑 gates、不做切片、不替使用者做 AUTH 決定**。你做的事只有：檢查狀態、挑這一輪的角色、啟動工作者、讀結果、清理、留一行摘要、通知使用者。狀態全在 repo 檔案裡，你的對話記憶不是真相來源。

工作者是 `$A/run-round.sh`（或 `.claude/autoloop.json` 的 `runner`）啟動的獨立程序（有自己的程序群組、逾時、清理；它以 git 根目錄當 repo root，所以要在 repo 根目錄呼叫）。它們看不到這個對話，你也不能傳訊息給它們；溝通只靠 repo 檔案與它們留下的 `.autoloop/logs/<ts>-<role>.summary`。

參數：上下文門檻 **30%**（寫死）；兩種工作者與主 session 的模型、強度都在 repo 的 `env`（init 選的）。

## 開場（每次呼叫都做一次）

照編號做，不要合併或跳過；每一步都是實際的工具呼叫。

0. **載入桌面 app 工具並取得自己的資訊**：先 `ToolSearch` 查 `select:mcp__ccd_session_mgmt__get_session,mcp__ccd_session_mgmt__set_session_title,mcp__ccd_sidebar__set_unread,PushNotification`（這些是延後載入的工具，不先載入就不能呼叫）。再呼叫 `get_session`（session_id `"self"`）記下自己的模型與強度，並用 `printenv CLAUDE_CODE_SESSION_ID` 記下自己的 **session id**（桌面 app 與純 CLI 都有）；`.autoloop/main.json` 一律寫這個實際的 id，不是字串 `self`。查不到這些工具 → 純 CLI 環境，見「沒有桌面 app 工具時」。接著呼叫 `set_session_title` 把標題改成 `▶ loop <repo> · 開場檢查中`，讓使用者馬上看出 loop 已啟動。
1. 版本核對：讀 `.claude/autoloop.json` 的 `version` 與 `assets`（沒有這個檔 → 請先跑 `/autoloop init`，結束）。`RR="<assets>/run-round.sh"`；有 `runner` 就用它（照檔裡的字串，不展開 `~`，之後所有呼叫都用這個字串，允許規則才會匹配）。`S=$(cat <assets 展開後>/VERSION)`、`B=$(cat <assets 展開後>/BUILD)`（沒有就 `none`）。`version`／`build` 和 `S`／`B` **任一不完全相同**（patch 不同、只有 build 不同都算）→ **不啟動**，只告訴使用者「repo 是 version/build，skill 是 S/B，請先跑 `/autoloop init`」並結束。不要自己改標記檔、不要降級處理。
2. 確認在 repo 根目錄：有 `AGENTS.md` 或 `CLAUDE.md`。沒有 → 告訴使用者先跑 `/autoloop init`，結束。
3. 讀 `.autoloop/main.json`（可能不存在）。若 `sessionId` 不是第 0 步記下的自己的 id，而且 `updatedAt` 在 **15 分鐘內** → 另一個主 session 可能還在跑。用 AskUserQuestion 問使用者要不要接手；要接手就寫 `STOP`（一行 `by=run session=<自己的 session id> at=<ISO> items=takeover`）、等 `.autoloop/round.pid` 消失（最多 40 分鐘，每 30 秒看一次）、`rm -f STOP`，再繼續；不接手就結束。
   `.autoloop/parked` 存在而其 `session` 不是自己 → 那是前一個主 session 停下等使用者時放的殘留，`rm -f` 它接手（它的等待已經隨那個 session 消失）。
4. `bash $RR check` 的 `ignored=no`（`.autoloop/` 沒被 ignore）或 `models=` 裡有 `unset` → 不啟動，告訴使用者哪個角色的模型或強度沒設、請先跑 `/autoloop init`，結束。然後拿第 0 步記下的模型與強度（純 CLI 時：模型看 `ctx-usage.sh` 的 `model=`，強度看 `effort=`，也就是 `CLAUDE_EFFORT`），和 `LOOP_MODEL_MAIN`／`LOOP_EFFORT_MAIN` 比。不同 → 用 AskUserQuestion 說明「目前 <模型>/<強度>，設定是 <模型>/<強度>」，讓使用者選「切換後重開 run（建議）」或「這次照目前的繼續」。選切換就結束（session 不能改自己的模型）；選繼續就照跑，之後**每輪摘要**加一句「主 session 與設定不符（目前 <模型>/<強度>）」。
5. `bash $RR sweep` 清掉殘留程序與死掉的 lock。回 BUSY 代表有輪次在跑：等它結束（看 `.autoloop/round.pid` 消失）再繼續。
6. 回使用者：一行狀態（repo、目前 PLAN 最上面的 TODO、NEEDS-USER 有幾個 OPEN、主 session 模型），**接著逐項列出等你清單**（標題「目前等你的事（不擋 loop）：N 項」；0 項就說沒有）；PLAN 裡阻擋者是使用者、卻不在清單上的項目也一併指出。把清單內容與數量記進 `.autoloop/main.json` 的 `pending`。然後進入迴圈。

## 每一輪

0. **暫停標記**：`bash $RR check` 的 `hold` 不是 `none`，代表 `/autoloop resolve` 已經收齊決定、在等這個空檔寫入（標記在 `.autoloop/hold`，內容寫了是誰、何時、哪些項目；`hold-session` 是它的 session id）。它和你在同一刻醒來，幾秒內放 STOP、幾分鐘內寫完並拆掉標記，所以只等**固定 10 分鐘**，從你看到標記起算，和 `LOOP_TIMEOUT` 無關。把標題改成 `⏳ loop <repo> · 等 resolve 寫入決定`，用 Bash **背景執行**下面這行，然後結束這個 turn：
   `H=.autoloop/hold; end=$(( $(date +%s) + 600 )); while [ -f "$H" ] && [ "$(date +%s)" -lt "$end" ]; do sleep 20; done; [ ! -f "$H" ]`
   被叫醒後：結束碼 0（標記已移除）→ 從第 0 步重來，以檔案為準（決定已經寫進去了）。結束碼 1（10 分鐘到了標記還在）→ 再跑一次 `check`，看 `stop=`：
   - `no` → resolve 根本沒醒來（session 被關掉或死了）。`rm -f .autoloop/hold`，留一行摘要「hold 逾時清除（<hold-session>）」，從第 0 步重來；不通知、不問。resolve 若其實還活著，它寫入前會發現標記不是自己的而不寫，重放標記等下一個空檔（見 resolve「寫入」）。
   - 其他任何值（`resolve` 寫到一半卡住或死掉；`user` 使用者自己放了 STOP；`other`／`run`／`supervisor` 別的 writer 在寫）→ 不清 hold、不清 STOP、不動檔案：**通知並停**，標題 `⚠ loop <repo> · hold 逾時且有 STOP（<stop 值>）`，請使用者看一下。
   **被停靠等待叫醒時**（見「停下等使用者」）：先 `check`，`round-running` 不是 `no` → 已經有輪次在跑（使用者在這裡說了「繼續」、你已先一步開輪），忽略這次喚醒，結束 turn；否則照常往下。
1. 寫 `.autoloop/main.json`：`{"sessionId":"<開場第 0 步記下的 CLAUDE_CODE_SESSION_ID>","updatedAt":"<ISO>","round":<n>}`。
2. 挑角色（照數字，不做判斷）：`bash $RR check` 的 `open=[new:N waiting:N halt:N]`（它解析 NEEDS-USER：`new`＝還沒分流的 OPEN，`waiting`／`halt`＝決策輪分流過、標了 `- 等使用者：擋住 …`／`全停 …` 的 OPEN）。`new` > 0 → `decide`；`new` = 0 且 `halt` > 0 → **不開輪**，走「停下等使用者」（使用者只決定了一部分、全停的項目還在；開輪只會跑完 gate 再停一次）；否則 → `implement`（能不能開，先看第 7 步的表）。開場第一次先用 `grep -n 'OPEN' <NEEDS-USER>` 看一眼，確認 `check` 的數字對得上該 repo 的寫法；路徑不是 `docs/progress/NEEDS-USER.md`／`STATUS.md` 就在 `env` 設 `LOOP_NEEDS_USER`／`LOOP_STATUS_FILE`。
3. 先呼叫 `set_session_title`（session_id `"self"`）把標題改成 `▶ loop <repo> · 第n輪 <實作|決策> 進行中 · 待你 N`（見「側欄狀態」），再用 Bash **背景執行**：`bash $RR <role>`。然後結束這個 turn，只說一句「第 n 輪（<role>）進行中」。工作者結束時你會自動被叫醒；在那之前不要輪詢、不要 sleep。
4. 被叫醒後，讀**最新一個** `.autoloop/logs/*.summary`（一行；欄位含 `subagents=[spawned:N bg:N killed:N]` 與 `dirty=yes|no`，工作者沒印狀態行時執行器已記成 `ERROR (no status line …)`）。需要細節時最多再讀該輪 `.json` 的 `.result` 前 20 行，**不要**把整個 JSON 讀進上下文。
5. 以檔案為準再查一次狀態：`bash $RR check`（`open`、`pending`、`dirty`、`stop`）；讀等你清單，和 `.autoloop/main.json` 的 `pending` 比對出新增的項目。摘要和檔案不一致時，照檔案。
6. 跑 `bash <assets>/ctx-usage.sh 30` 取得自己的上下文百分比（它讀自己的 transcript 最後一筆 usage，近似值即可）。
7. 依下表決定：

| 狀況 | 動作 |
|---|---|
| CONTINUE，`open` 全為 0，上下文未超標 | 留一行摘要，回到 0 |
| `run-round.sh` 結束碼 76（HOLD） | 不算一輪，不留摘要；回到 0（會進入等待暫停標記） |
| `run-round.sh` 結束碼 77（MISMATCH） | skill 重新安裝過（版號或 build 和 `.claude/autoloop.json` 不同）：**通知並停**，標題 `⚠ loop <repo> · skill 已更新，請重跑 init`；告訴使用者重跑 `/autoloop init` 後開**新的** run session，本 session 做「收掉」（它載的是舊協定） |
| `halt` > 0，或工作者回 ASK_USER | **停下等使用者**：列出全停的項目、理由與 supervisor 建議，以及其他等使用者的項目；不開下一輪 |
| `waiting` > 0 且 `dirty=yes` | **停下等使用者**：工作樹有未提交的半成品，不能先做別的切片（repo 的開場腳本可能會直接續做那個還在等決定的項目） |
| `waiting` > 0、`halt` = 0、`dirty=no` | **不停**：留摘要，回到 0（實作輪做沒被擋的項目）。新分流的項目已由決策輪寫進等你清單，照第 8 步通知 |
| 工作者回 STOPPED 或 ERROR，原因是 PLAN 沒有可做的 TODO（全部 DONE 或 BLOCKED） | 有等使用者的項目 → **停下等使用者**，列出它們；沒有就說 PLAN 做完了，**通知並停** |
| 上下文 ≥ 30% | **通知並停**：說明「主 session 上下文約 xx%，建議開新 session 執行 `/autoloop run` 接續」。若同時有 AUTH 待決，**併成一則通知**。使用者說繼續 → 回到迴圈，之後每輪摘要加一句「上下文約 xx%，已超過 30%」，不再重複通知 |
| ERROR（含 `no status line`）或 TIMEOUT，且 `dirty=yes`，且 `check` 的 `open` 為 `new:0` | 工作者沒交代就結束、工作樹留著沒人記錄的半成品（典型：把子代理丟到背景後結束回合，`subagents=` 的 `killed` 會大於 0）：**停下等使用者**，一句話寫明原因與 `subagents=`；不開下一輪（開了只會再花一輪寫停止記錄、再花一輪決策） |
| 其他 ERROR 或 TIMEOUT 或 exit≠0 | 第一次：留摘要，回到 0（工作者已寫停止記錄的話 `new` > 0，下一輪自然是決策輪；沒有的話下一輪開場檢查會停下並寫 NEEDS-USER）。**連續第二次**：通知並停 |
| STOPPED（STOP 檔） | 看 `check` 的 `stop=`：`user` → 走「收掉」；`decide`（決策輪殘留）→ 等 60 秒再開一輪，再 STOPPED 就通知並停；`resolve`／`run`／`supervisor`／`other` → 別人寫到一半留下的，不碰，通知並停 |
| INTERRUPTED | 是你自己 TaskStop 的 → 照使用者指令處理；否則通知並停 |
| `denials > 0` | 摘要只列數量，不停。JSON 的 `permission_denials` 分不出是 auto 模式分類器擋的，還是 repo 自己的 hook（例如子代理的唯讀 Bash 白名單）擋的；唯讀指令（grep、git diff、node -e）被擋幾乎都是後者，屬 repo 的 TECH 問題。連續三輪都有時，把被擋的指令抄幾條給使用者看，**不要建議改任何 settings** |

8. **摘要固定一行**，等你清單有新增項目時，摘要下面再逐項列出新增的（一行一項，標題「新增等你的事」），並發一則非停止通知（見「通知」）；然後更新 `.autoloop/main.json` 的 `pending`。摘要例如：
   `#7 implement 48s US＄0.11 CONTINUE — T-04 完成（dc5e64b）| OPEN=0 待你=3 ctx=12%`
   每輪只留這一行，不要複述工作者的回報。欄位依序：輪次、角色（implement＝實作輪、decide＝決策輪）、工作者耗時、該輪 API 費用、工作者回報的 LOOP-STATUS、一句話、檔案核對結果（OPEN 數、等你清單項數）、主 session 上下文百分比。工作者摘要的 `subagents=` 有 `killed` > 0 或 `dirty=yes` 時，一句話裡要提到。

## 停下等使用者（停靠標記）

上表寫「停下等使用者」的情況，停下時多做一件事：放停靠標記並在背景等它消失，這樣不管決定是用 `/autoloop resolve` 寫的、還是在這個對話裡講的，loop 都會自己醒來，不需要任何人通知它。「通知並停」的其他情況（上下文超標、連續錯誤、STOP、INTERRUPTED、使用者說「停」）**不放**標記：那些不是寫一個決定就能解的。

1. 寫 `.autoloop/parked`，一行 `{"by":"run","session":"<開場第 0 步記下的 session id>","at":"<ISO>","reason":"<一句，例如 NU-010 halt>"}`。
2. 照「通知」發一則、標題改 `⏸`、`set_unread` true，在對話裡寫同樣的內容。
3. 用 Bash **背景執行**（24 小時上限）：
   `P=.autoloop/parked; end=$(( $(date +%s) + 86400 )); while [ -f "$P" ] && [ "$(date +%s)" -lt "$end" ]; do sleep 30; done; [ ! -f "$P" ]`
   然後結束這個 turn。
4. 被叫醒後：結束碼 0（標記被移除：resolve 寫完了，或使用者在這裡回答後你自己刪的）→ `set_unread` false，回「每一輪」第 0 步，以檔案為準（第 0 步會先確認沒有輪次已在跑）。結束碼 1（24 小時到期、標記還在）→ 不通知、不留摘要，再做一次第 3 步。
5. 標記只由三方移除：resolve 寫完決定後、你在「使用者回答 AUTH 之後」寫完後、使用者說「繼續」或「收掉」時。不要因為別的原因刪它。

## 側欄狀態（讓使用者一眼看出在跑還是停了）

用 `set_session_title`（session_id "self"，不需核准）在每次狀態改變時改標題，格式固定：
- 開工或下一輪開始：`▶ loop <repo> · 第n輪 <實作|決策> 進行中 · 待你 N`（N＝等你清單項數；0 就省略「· 待你 N」）
- 等 resolve 寫入決定（暫停標記）：`⏳ loop <repo> · 等 resolve 寫入決定`
- 停下等使用者：`⏸ loop <repo> · 等你：<一句，例如 NU-011 AUTH / 上下文 31%>`
- 連續錯誤、逾時停下：`⚠ loop <repo> · <原因>`
- 收掉：`■ loop <repo> · 已結束（n 輪）`
停下等使用者時，另外呼叫 `set_unread`（session_id "self"，unread true）讓側欄出現藍點；使用者回話後呼叫 `set_unread` false 清掉。（工具在開場第 0 步已載入。）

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

## 使用者回答 AUTH 之後

使用者在這個對話裡回答。**輪次正在跑**：記下決定，回一句「這輪結束後寫入」，被叫醒後先寫入再挑下一輪的角色。沒有輪次在跑：照「寫入使用者的決定」（本檔最後）寫進 repo，`rm -f .autoloop/parked`（若有），然後回到迴圈（下一輪實作輪會把 RESOLVED 套用成 APPLIED；背景的停靠等待會因此醒來一次，第 0 步看到輪次已在跑就忽略）。使用者若已經用 `/autoloop resolve` 寫好決定、叫你「繼續」，就直接回到「每一輪」第 0 步，以檔案為準，不要重寫。

## 使用者指令

- **「停」**：不開下一輪；有輪次在跑就讓它做完，結束後留摘要，停下。
- **「立刻停」**：對背景的 run-round 用 TaskStop（它會把工作者整組殺掉並清理），再跑 `bash $RR sweep`，留摘要，停下。
- **「收掉」／「結束」**：立刻停 + sweep + `rm -f .autoloop/main.json .autoloop/parked` + 最後摘要（本次共幾輪、commit 範圍、剩餘 OPEN）。之後不再排任何輪次。
- **「繼續」**：`rm -f .autoloop/parked`（若有），回到「每一輪」第 0 步。
- 使用者說要換 session：告訴他在新 session 執行 `/autoloop run`，新 session 會看到 `.autoloop/main.json` 並接手；本 session 做「收掉」。

## 鐵律

- 每輪只留一行摘要（等你清單有新增時加列新增項）；不讀整個 JSON；不讀大型歷史文件。
- 不改程式碼、不跑 gates、不 push、不建立排程任務、不改任何 settings。
- 不替使用者做 AUTH 決定，也不因為「看起來很明顯」就跳過通知。
- 一個 repo 同時只有一個主 session、一個工作者；`.autoloop/round.pid` 回 BUSY 就等，不強殺。
- 暫停標記最多等 10 分鐘；到期只在 `stop=no` 時清掉它，從不清 STOP、不動工作樹、不刪別人的標記。
- 門檻、模型、逾時都是 `run-round.sh` 與本檔的參數，不在對話裡臨時改。

---

# resolve

## 角色

你是顧問兼處理者，不是主 session，也不是 writer。你做的事：看懂 loop 為什麼停、還有什麼等使用者；用白話講清楚、給建議；使用者拍板後照 supervisor 流程把決定寫進 repo；問使用者要不要通知主 session 繼續。你**不寫程式、不跑 gates、不開輪次、不改 settings、不 push、不替使用者拍板**。建議歸建議，寫進去的一定是使用者選的。

## 開場

照編號做，每一步都是實際的工具呼叫。

0. `ToolSearch` 查 `select:mcp__ccd_session_mgmt__get_session,mcp__ccd_session_mgmt__list_sessions,mcp__ccd_session_mgmt__send_message,mcp__ccd_session_mgmt__set_session_title`（查不到就是純 CLI：之後找主 session、通知它的步驟改成請使用者自己做）。`set_session_title` 改成 `🔎 resolve <repo>`。
1. 讀 `.claude/autoloop.json`（沒有 → 請先跑 `/autoloop init`，結束）；`RR="<assets>/run-round.sh"`。版本或 build 和 skill 不同只提醒（loop 下一輪會自己停、要重跑 init），不影響 resolve。
2. **舊的暫停標記**：`check` 的 `hold` 不是 `none` → 讀 `.autoloop/hold`（`hold-session` 是誰、何時、哪些項目），告訴使用者：可能是另一個 resolve 正在等空檔寫入，或之前的 resolve 被關掉沒寫完（主 session 在下一個空檔等 10 分鐘後會自己清掉它）。之後寫入時再決定接手或等待。`stop=resolve` 而 `hold=none` → 之前的 resolve 寫到一半死了，工作樹可能有半成品，先講清楚再處理。
   `parked` 不是 `none` → 讀 `.autoloop/parked`：主 session 停著等決定，它的 `session` 就是要叫醒的對象（桌面 app 用 `list_sessions` 確認它還在；找不到就是殘留，寫完決定時清掉並請使用者重開 run）。
3. **自我檢查**：`get_session self` 的模型（純 CLI 看 `ctx-usage.sh` 的 `model=`）與 `printenv CLAUDE_EFFORT`，對照決策輪的 `LOOP_MODEL_DECIDE`／`LOOP_EFFORT_DECIDE`（讀 `.claude/settings.json` 的 `env`）。比較輕 → AskUserQuestion「切換後重開（建議）／照目前的繼續」。沒有 AskUserQuestion（headless）→ 只講解、不寫入，在開頭註明。

## 看狀態（唯讀）

- 輪次與待決：`bash $RR check`（`round-running`、`loop-lock`、`stop`、`hold`、`models`、`open=[new waiting halt]`、`pending`、`dirty`）。
- 主 session：`.autoloop/parked`（停著等決定時一定有，`session` 是它的 id）與 `.autoloop/main.json`（`sessionId` 是 `CLAUDE_CODE_SESSION_ID`、`updatedAt`、`round`）；桌面 app 用 `list_sessions` 找 cwd 是這個 repo、標題以 `▶`／`⏸`／`⚠`／`■` `loop` 開頭、最近活動的那個，記下它的 session id 與標題。
- 最近三輪的 `.autoloop/logs/*.summary`；需要時讀停下那輪 `.json` 的 `.result` 前段（不讀整個 JSON）。
- NEEDS-USER 的 OPEN 項目（`grep -nE '^#{2,4} +NU-[0-9]+.*\bOPEN\b'`），逐項讀全文；STATUS 的停止記錄與等你清單；項目提到的切片記錄、證據檔，必要時看截圖。
- 歸類狀態：**輪次進行中**（可能同時有項目在等你：loop 照常跑沒被擋的項目）、**停下等決定**（`halt` > 0、上一輪 ASK_USER，或有等使用者的項目而工作樹有半成品）、**出錯停下**（ERROR／TIMEOUT 連續兩次、STOPPED）、**使用者暫停**、**上下文超標待換 session**、**沒有要處理的**。

## 講清楚

先一句話講現在的狀態，然後：
- **每個 OPEN 項目**（含已分流、loop 正在繞過它先做別的那些；說明它擋住了哪些項目）：發生了什麼（白話，附關鍵數字與證據位置）；為什麼要使用者決定（哪一類 AUTH，或 TECH 但需要使用者時說明原因）；每個選項做了會怎樣、不做會怎樣；你的建議與理由。工作者的建議有疑點（證據不足、量測受負載影響、漏了選項、和先前的決定衝突）要指出。TECH 項目說明決策輪可以自己處理，讓使用者選「交給決策輪」或自己決定。
- **出錯停下但沒有 OPEN**：讀停止記錄與那輪 log，說明原因與建議（例如讓 loop 繼續，下一輪會依協定寫停止記錄；或需要使用者處理環境）。
- **等你清單**：逐項列出，問要不要現在處理；目視項目可以提議把本機架起來看（在暫存區複製一份 repo 跑，不動工作樹）。
- 使用者追問就先回答，不急著問決定。

## 讓使用者決定

AskUserQuestion，每個 OPEN 項目一題（一次最多四題），選項是該項的選項、建議的放第一個標「（建議）」，可選「其他」自己寫。等你清單裡使用者在這裡處理掉的（目視通過、核准清單），也確認一次結論。

## 寫入

只在兩輪之間的空檔寫，不和工作者同時寫；靠暫停標記 `.autoloop/hold` 擋住下一輪。標記**只在所有決定都收齊之後才放**：它一放下，主 session 在下一個空檔只會為你等 10 分鐘，所以放了就不能再回頭問使用者。還有題目沒回答就先別放；要寫的決定分兩批（例如被叫醒後才發現新項目），就先寫已收齊的一批、拆標記，問完第二批再放一次。
1. 已經有暫停標記（`hold-session` 不是自己）→ 說明誰、多久前放的，用 AskUserQuestion 問：「接手寫入」（標記超過 10 分鐘而 `stop` 不是 `resolve`，多半是之前的 resolve 被關掉）／「等它寫完再看」／「先不寫」。接手就覆寫成自己的標記。
2. 寫暫停標記 `.autoloop/hold`，內容一行 `{"by":"resolve","session":"<CLAUDE_CODE_SESSION_ID>","at":"<ISO>","items":"<要寫的項目>"}`。有了它，主 session 不會開新的一輪，`run-round.sh` 也會拒絕啟動（結束碼 76）。
3. `check` 的 `round-running` 不是 `no` → 告訴使用者「這輪做完就寫，期間不會開新的一輪；你可以先離開」，用 Bash **背景執行** `while [ -f .autoloop/round.pid ] && kill -0 "$(cat .autoloop/round.pid)" 2>/dev/null; do sleep 20; done`，然後結束這個 turn。結束時你會被叫醒，不用輪詢。
4. **被叫醒後先認主**：再跑一次 `check`，要同時是 `round-running=no` 且 `hold-session` 等於自己的 session id。不是 → 標記已被主 session 當成遺棄清掉（它等滿了 10 分鐘），loop 可能已經開了下一輪：**不寫**、不問使用者，回一行「主 session 清掉了標記並繼續跑，等下一個空檔再寫」，從第 2 步重做（放新標記、再等）。決定已在手上，下一個空檔一定寫得完。
5. 照「寫入使用者的決定」寫：STOP 寫 `by=resolve`；放下 STOP 之後再看一次 `check`（`round-running=no`、`hold-session` 仍是自己），任一不成立就 `rm STOP`、照第 4 步處理。
6. **刪掉暫停標記**（寫入成功或失敗都要刪；只刪 `hold-session` 是自己的；失敗就照實回報）。正在等標記的主 session 會自己繼續，不必通知它。停靠標記 `parked` 這一步**不動**，由「讓 loop 繼續」決定。

## 讓 loop 繼續

- 主 session 在等暫停標記（標題是 `⏳`）→ 不必通知，標記一刪它就繼續。
- `.autoloop/parked` 存在且那個 session 還在（桌面 app 用 `list_sessions` 確認；純 CLI 無法確認就問使用者主 session 還開著沒）→ AskUserQuestion「讓 loop 繼續嗎？（建議）／先不要」。選繼續 → `rm -f .autoloop/parked`，主 session 的停靠等待會自己醒來，**不必 `send_message`**。選先不要 → 標記留著，告訴使用者之後到主 session 說「繼續」或再跑一次 resolve。
- `.autoloop/parked` 存在但那個 session 已不在 → `rm -f .autoloop/parked`（殘留），告訴使用者開一個 `<LOOP_MODEL_MAIN>` / `<LOOP_EFFORT_MAIN>` 的 session 執行 `/autoloop run`。
- 沒有 `parked`、主 session 存在且停著（舊版 run，或使用者手動「停」的）→ AskUserQuestion「要我通知主 session 繼續嗎？（建議）／我自己去說」。選通知 → `send_message` 給它：「使用者已用 /autoloop resolve 決定 <項目與結論>（commit <hash>），請繼續。」
- 沒有 `parked` 也找不到主 session，或它已收掉 → 告訴使用者開一個 `<LOOP_MODEL_MAIN>` / `<LOOP_EFFORT_MAIN>` 的 session 執行 `/autoloop run`。
- 純 CLI 且沒有 `parked` → 告訴使用者到主 session 說「繼續」。
- 最後把本 session 標題改成 `✓ resolve <repo> · <一句結果>`。

## 鐵律

- 不寫程式、不跑 gates、不開輪次、不改 settings、不 push、不當主 session。
- 只在兩輪之間寫入：決定收齊才放暫停標記、等這輪結束、寫入前與放下 STOP 後都確認標記還是自己的、寫入全程在 STOP 保護下，最後一定刪掉自己的暫停標記。不讓標記掛著等使用者回答。
- 寫進去的一定是使用者選的；不確定使用者的意思就再問。

---

# 寫入使用者的決定（run 與 resolve 共用）

誰可以寫：**resolve**（靠 `.autoloop/hold` 佔住兩輪之間的空檔）與 **run 主 session**（它自己就是開輪的人，沒有輪次在跑時直接寫，不需要 hold）。**init 不走這段**：它不在 loop 跑著的時候寫。所有 writer 共同的規矩：**不刪別人的標記**：`.autoloop/hold` 只有 `hold-session` 是自己時才刪，`STOP` 只有 `stop=` 是自己的角色時才刪；看到別人的就停下來講清楚，不接手。

1. 確認沒有輪次在跑：`bash $RR check` 的 `round-running=no`，`.loop.lock` 不存在或依指令檔的心跳規則已過期。否則不寫。
2. 寫 `STOP`，內容一行 `by=<resolve|run> session=<CLAUDE_CODE_SESSION_ID> at=<ISO> items=<要寫的項目>`（repo 的 harness 只看檔案存不存在，內容讓 `check` 的 `stop=` 分辨是誰放的），再確認一次 `round-running=no`；resolve 另外確認 `hold-session` 仍是自己（見 resolve「寫入」第 5 步）。
3. 依 repo 指令檔的 Supervisor 規則（可改的範圍、文件檢查）改文件：
   - NEEDS-USER：該項改 `RESOLVED`，「使用者決定」欄寫內容與日期（YYYY-MM-DD，使用者）。
   - 決策輪分流時標成 BLOCKED、阻擋欄寫「<該項 ID>（等使用者決定）」的 PLAN 項目：改回 `TODO`（位置不動）。PLAN 在停止清單裡就寫進該項「套用方式」，交給實作輪。
   - 決定改變切片範圍、驗收條件或新增項目：PLAN 不在停止清單裡就直接改它擋住的項目；在停止清單裡（有未提交的修改）就只寫進該項的「套用方式」，交給實作輪連同切片一起提交。
   - 使用者處理掉的等你清單項目（包括這一項的 `[決定]` 行）：從 STATUS 的等你清單刪掉；目視驗收的結論寫進 STATUS 對應的里程碑或項目。
4. 跑 repo 的文件檢查（若有）。只 `git add` 明確路徑，不含停止清單裡的檔案；`docs:` commit；不 push。
5. `rm -f STOP`（只刪自己放的：`check` 的 `stop=` 是自己的角色）。回報 commit hash 與寫了什麼。
