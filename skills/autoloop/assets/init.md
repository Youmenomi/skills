<!-- 由 SKILL.md 的「子指令」段載入：`/autoloop init` 開始前整份讀進來。共用的「寫入使用者的決定」在 SKILL.md 最後。 -->

# init

init 先做**開場**（自我檢查、平台、模式、選模型），再分三段：**診斷**（唯讀，任何時候都能跑）→ **計畫**（給使用者看一次）→ **執行**（只做能做的）。repo 不乾淨、harness 不相容都不是拒絕的理由；只有下面標「擋」的情況不寫入，其餘照做，做不了的列成「run 之前你要做的事」。**沒有 AskUserQuestion 可用時（headless，例如 `claude -p`）**：沒人能選模型或同意改動，所以 (1) 使用者必須先把設定寫好（見開場第 4 步），沒寫好就在開場停下，不做診斷；(2) 設定齊全時也只做開場檢查、診斷與計畫，任何檔案都不寫、不 commit，「自動」項目也一樣，結尾請使用者在一般 session 重跑以執行。

## 角色與模型需求

這個 skill 不指定模型。下面描述每個角色做什麼、需要什麼能力；選模型時拿它對照**你所在平台**的模型說明與推理強度選項（你知道自己跑在哪個工具裡、有哪些模型），不要套用別家的名稱。

- **init session**：一次性。讀 repo 的規則與進度文件（數百到上千行），交叉比對 git 狀態與停止記錄，判斷指令檔哪些段落可以改，在不破壞使用者規則的前提下改寫；不是 Claude Code 平台時，還要依 `$A/RUNNER.md` 寫出並驗證一支執行器。出錯會改壞使用者的規則或把半成品混進 commit，而且事後不容易發現。需要長文閱讀理解、嚴謹比對、寫程式。
- **run 主 session**：掛好幾個小時。每輪只讀一行摘要、跑 grep 與 git status、照固定的表決定下一步、改標題、發通知；不寫程式、不做取捨，所有判斷都交給工作者。上下文會一直累積，回應快比較重要。需要可靠地照表操作，不需要深度推理。
- **實作輪工作者**（`implement`）：整個 loop 裡最重的工程工作。每輪 30–90 分鐘，無人監督、不能發問，獨立做完一個切片：讀規格與既有程式、設計並修改多個檔、跑測試與 gate、除錯到通過、請子代理審查並修正、寫記錄、commit。品質門檻高：gate 不准放寬、測試不准刪、審查不過要修；做不到時要正確判斷停下並留下停止記錄。一輪做壞要整輪重來，還可能污染後面的切片。需要頂尖的程式與除錯能力、長時間自主使用工具、嚴守協定。
- **決策輪工作者**（`decide`）：整個 loop 裡最難的推理工作。只在 loop 卡住時才跑，處理的是實作輪自己解決不了、留下來的難題：量測方法有爭議、需求互相衝突、每個方案都有代價、證據不完整。要讀背景與證據，依 `decide.md` 的政策判斷這是能自己決定的技術問題，還是必須交給使用者的決定；做取捨並寫出讓人信服的理由。不寫程式。錯判的代價是越權替使用者做了決定，或把能決定的事丟回給使用者讓 loop 停擺。需要最深的推理與判斷力、嚴守政策邊界。

- **驗收輪工作者**（`accept`，標了 `- 里程碑：` 的 PLAN 項目做完後才跑）：黑箱驗收整個產品：只讀規格與使用者的決定，實際啟動並操作成品、走主要流程與邊界操作、截圖交 visual-qa，之後才讀 PLAN 對出哪條驗收漏了；只寫報告與提案。判斷工作且要和 writer 獨立，**不另設模型**：用決策輪的 `LOOP_MODEL_DECIDE`／`LOOP_EFFORT_DECIDE`。
- **resolve session**：使用者在 loop 停下時叫來的顧問兼處理者。讀待決項目的背景、證據、log 與截圖，用白話講清楚發生什麼、為什麼要使用者決定、各選項的後果，給建議；使用者拍板後照 supervisor 流程寫入。工作內容和決策輪相同（判斷取捨、守住政策邊界），再加上要把結論講給人聽；出錯的代價是誤導使用者做錯決定。**不另設模型**：拿決策輪的 `LOOP_MODEL_DECIDE`／`LOOP_EFFORT_DECIDE` 比對。
- **audit session**（`/autoloop audit`，使用者手動叫）：架構審查。不讀開發者的設計推理，從需求、約束、實際程式碼與依賴關係重新判斷架構是否選錯；讀的量大、判斷最難，結論只寫成提案。**不另設模型**：和 resolve 一樣拿決策輪的設定比對。
- **子代理**（工作者在輪中叫的，模型與強度寫在 `.claude/agents/*.md` 的 frontmatter）：預設各等於一個角色——reviewer（唯讀，每個實作輪結尾審一次實際 diff，**每輪都跑**）、decider（唯讀，輪中遇到 TECH 問題才叫）＝決策輪；explorer（唯讀調查）＝實作輪；doc-writer（只寫 docs）＝主 session；visual-qa（唯讀看圖，只有有畫面的 repo 才建立，實作輪改到畫面時叫，見 `$A/visual-qa.md`）＝決策輪：看圖找裁切、變形、重疊是判斷工作，而且要和寫程式的 writer 獨立。所以決策輪的模型每個實作輪都會用到，不是只在卡住時才跑；平台若對最強的模型另設用量上限，大半是 reviewer 用掉的。reviewer 預設用決策輪的模型，是因為和 writer 不同模型才沒有相關盲點（兩邊對同一個 API 有同樣的誤解，writer 寫錯的 reviewer 也看不出來）；改成和實作輪同一個模型時，獨立的 context 仍去掉替自己背書的偏誤，相關盲點只剩 gate 與驗收測試擋。每個子代理可以個別覆寫：`LOOP_MODEL_REVIEWER`／`LOOP_EFFORT_REVIEWER`、`LOOP_MODEL_DECIDER`／`LOOP_EFFORT_DECIDER`、`LOOP_MODEL_EXPLORER`／`LOOP_EFFORT_EXPLORER`、`LOOP_MODEL_DOCWRITER`／`LOOP_EFFORT_DOCWRITER`、`LOOP_MODEL_VISUAL_QA`／`LOOP_EFFORT_VISUAL_QA`；只設其中一半時另一半沿用角色的值，兩個都沒設就是預設對應。

對照方法：**列選項前必須實際讀取平台官方的模型說明與推理強度說明**（Claude Code 上用 WebFetch／WebSearch 讀官方文件的模型總覽與 effort 說明；其他平台讀它自己的官方文件），弄清楚每個模型的定位（例如哪個是為最難的推理而設、哪個是主力程式模型、哪個是輕量快速），以及官方對各強度的建議（哪個是建議預設、哪個只在預設不夠時才用、更高強度的代價）。再拿角色的工作內容去對：模型依工作內容的難度選，不要因為費用或執行次數降級（費用由使用者在選單裡自己權衡）；強度**從官方對這類工作建議的預設起步**，有具體理由才往上加一級，並寫明代價（每輪更久、輸出更冗長）。不要只憑名稱、版本號、記憶或任何腳本裡的值排序。讀到的定位與強度建議各摘一句寫進選項說明（「官方定位：…」）。只有在無法連網或工具被拒時才可以推測，並在選項說明與報告裡標明「未查到官方說明，推測」。

## 0. 開場（讀 repo 之前）

1. **自我檢查**：拿自己目前的模型與推理強度對照本檔「角色與模型需求」的「init session」。強度用 `printenv CLAUDE_EFFORT` 取得（Claude Code 會設成 low／medium／high／xhigh／max；上下文裡的 `<reasoning_effort>` 數字沒有對應表，不要拿它推斷）；其他平台用它自己的方式，拿不到就說拿不到，不要猜。不符或拿不準 → 用 AskUserQuestion 說明判斷（目前是什麼、init 需要什麼、你平台上建議哪個模型與強度），讓使用者選「切換後重跑（建議）」或「照目前的繼續」；選切換就停，什麼都不做。headless 時問不了：明顯不足就停下並建議，拿不準就繼續並在報告開頭註明。
2. **平台**：這裡是 Claude Code 且有 `claude` CLI → 照常。不是 → 說明 `run-round.sh` 與 run 主迴圈依賴 Claude Code，請使用者看 `$A/RUNNER.md`；使用者同意時，依 RUNNER.md 為這個平台寫一支執行器（放哪裡由使用者決定，路徑之後寫進 `.claude/autoloop.json` 的 `runner`），並逐項跑過 RUNNER.md 的驗收清單；通過前不建議執行 run。其餘 init 步驟照做。
3. **模式**：讀 repo 的 `.claude/settings.json`（及 `.claude/settings.local.json`）的 `env`。`LOOP_PROFILE` 是 `strict` 或 `explore` → 不問，照用（收尾的設定表會列出來，使用者要換就說）。沒有或值不對 → 先用一題 AskUserQuestion 問「這個 repo 用哪種模式？」：「嚴謹（正式開發）」、「探索（實驗、原型）」，依 repo 看起來是什麼把較合適的放第一個標「（建議）」，說明各寫一句差在哪（SKILL.md「模式」：探索模式每輪只跑最快一級的 gate、判準只寫一行、實驗目標內的新工作直接進 PLAN、審查只抓擋路的問題；安全機制兩者相同）。結果在「寫設定」寫進 `env`，兩種都明寫，下次 init 就不再問。headless 時不問：沒設就照嚴謹診斷，報告裡寫明要在 `env` 設 `LOOP_PROFILE`。
4. **選模型**：先讀 repo 的 `.claude/settings.json`（及 `.claude/settings.local.json`）的 `env`。六個 `LOOP_MODEL_IMPLEMENT`／`LOOP_EFFORT_IMPLEMENT`／`LOOP_MODEL_DECIDE`／`LOOP_EFFORT_DECIDE`／`LOOP_MODEL_MAIN`／`LOOP_EFFORT_MAIN` **都有值** → 只問一題 AskUserQuestion「沿用目前的模型與強度？」，題目裡列出三個角色目前的「模型 / 強度」，選項「沿用（建議）」／「重新選擇」。選沿用就**不查官方說明、不問三題**，這六個鍵在「寫設定」時原樣保留。選「重新選擇」，或六個值不齊（已有的標成「目前」、只補問缺的角色也可）→ 才依「對照方法」查官方說明，再用一次 AskUserQuestion 問三題——實作輪、決策輪、run 主 session。每題的選項是「模型 / 強度」組合（2–4 個，例如同一模型的兩個強度、或兩個模型），最符合的放第一個並標「（建議）」，每個選項的說明寫官方定位與為什麼適合這個角色；選單內建的「其他」讓使用者自己輸入任何組合。**寫進設定的一定是使用者選的**，AI 不代選；使用者三題都選建議，就等於交給 AI。結果在「寫設定」寫進 `env`。
   **子代理**：上面那次 AskUserQuestion（「沿用？」那一題或三題的那次）同時多問一題「子代理的模型？」。`env` 沒有任何子代理覆寫鍵 → 選項「跟角色走（建議）」／「個別指定」；有 → 題目列出目前的覆寫，選項「沿用目前的覆寫（建議）」／「全部跟角色走」／「個別指定」。說明寫出預設對應（本檔「角色與模型需求」的「子代理」），並點明 reviewer 每個實作輪都跑、用的是決策輪的模型；探索模式再加一句：reviewer 只抓擋路的問題，換成較輕的模型通常夠用，要換就選「個別指定」。選「個別指定」→ 這次還沒查過官方說明就先依「對照方法」查，再用一次 AskUserQuestion 每個子代理一題（reviewer、decider、explorer、doc-writer；repo 已有或這次會建立 visual-qa 的再加一題，題數超過 4 就拆成兩次）：第一個選項「跟<角色>（<模型 / 強度>）」，其餘 1–3 個是模型／強度組合，說明寫官方定位與為什麼適合這個子代理；reviewer 那題的說明寫出換成實作輪同一個模型的代價（相關盲點）與換到的（最強模型的用量）。一樣由使用者選，AI 不代選。
   **headless 時不問、也不用任何預設值**：讀 repo 的 `.claude/settings.json`（及 `.claude/settings.local.json`）的 `env` 與目前的環境變數，`LOOP_MODEL_IMPLEMENT`、`LOOP_EFFORT_IMPLEMENT`、`LOOP_MODEL_DECIDE`、`LOOP_EFFORT_DECIDE`、`LOOP_MODEL_MAIN`、`LOOP_EFFORT_MAIN` 六個都要有值。缺任何一個 → 停下，不做診斷，回報缺哪幾個，並給出可以直接貼進 `.claude/settings.json` 的 `env` 片段（依「對照方法」查過官方說明後填好，註明是建議），請使用者寫好後重跑。六個都有 → 拿它們對照角色需求，明顯不符的在報告裡指出（不擋），再繼續診斷。子代理覆寫鍵可有可無：有就照用，沒有就是預設對應，headless 不新增也不刪。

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
   - **已 init 過**：有 `.claude/autoloop.json` → 版本或 assets 路徑和現在不同就更新它與允許規則；允許規則不是「寫設定」第 2 步的形式（例如舊版寫的 `Bash(<…>/run-round.sh *)`，少了開頭的 `bash `）也一樣換掉；其餘照下面的相容性與設定檢查補齊。
6. **harness 相容性**（已有 harness、已 init 過）：
   - 指令檔：AGENTS.md 或 CLAUDE.md 只能有一個生效（有 CLAUDE.md 時 AGENTS.md 不會被讀）；兩個都有 → 列成「需同意」。
   - NEEDS-USER 格式：`check` 的 `open=` 數到的 OPEN 項目，和 `grep -nE '^#{2,4} +NU-[0-9]+'` 列出的標題行對得上嗎（run 用 `open=` 挑決策輪；狀態是標題裡括號以外最後一個 OPEN／RESOLVED／APPLIED）？`check` 印 `open=[missing]` 代表檔案不存在：repo 的協定是「沒項目就沒檔」就正常；協定說檔案一直在、或檔案放在別處 → 設 `LOOP_NEEDS_USER`。檔案存在、裡面有待決事項卻抓不到（例如整份是一份停止報告、以「檔案存在＝未處理」為規則）→ **缺口**：決策輪不會啟動，所有停下都會變成實作輪回 ASK_USER 由使用者處理。列成「需同意」，二選一：(a) 把現有待決事項改寫成標準格式的項目（純文件，init 自己做）；(b) 指令檔的規則也依賴舊格式（例如「檔案存在＝未處理」）時，改成 PLAN 加一個「NEEDS-USER 格式對齊」項目（PLAN 已有等價項目就只註明它要先做；插在最前面會動到 PLAN 順序，要明講）。
   - Loop 協定：指令檔有沒有 STOP 檔檢查、`.loop.lock` 與心跳、停止記錄、`LOOP-STATUS` 之外的回覆要求衝突。缺的列成「需同意」的指令檔修改。
   - OPEN 與 BLOCKED：開場腳本或指令檔是不是「只要 NEEDS-USER 有 OPEN（或 OPEN AUTH）就不開工」？是 → **缺口**：決策輪分流後 loop 仍會整個停下，先做不受影響的項目這件事不會發生。列成「需同意」：改成「OPEN 不擋開工、BLOCKED 跳過；只有停止項的半成品還在等決定時不續做」。開場腳本會在工作樹與停止清單一致時直接續做該項目、不看它是不是還 OPEN 的，一併指出（run 主 session 會在這種情況先停下，但腳本最好也擋）。
   - 等你清單：STATUS 有沒有 `## 等你（不擋 loop）` 一節、格式對不對。沒有、或有類似的段落但標題或格式不同（例如「仍需使用者」散在一段文字裡）→ 列成「需同意」：建立或改寫成標準格式，把現有的待辦（待目視的截圖、待核准的清單、PLAN 裡阻擋者是使用者的項目）逐項搬進去。
   - **新項目核准**：指令檔的 PLAN 規則若允許代理自行把新項目插進 PLAN → **缺口**：代理發現的工具、量測、清理工作會合法地擠掉產品項目。列成「需同意」（建議做）：改成提案制（規則文字照「建立 harness」第 7 章節）。使用者要讓代理自主擴張（例如 repo 本身就是工具）就選不做，指令檔明寫「新項目不需核准」。
   - **可證偽格式**：PLAN 規則與 NEEDS-USER 格式有沒有要求「達成判準（含沒達到長什麼樣）」與「最可能錯在哪」兩行 → 沒有就列成「需同意」：補進規則（既有項目不回頭補，之後工作者碰到時補；reviewer 核對）。PLAN 規則沒有「判準要做得到、夠輕」、「輪次怎麼分」（第 7 章節那兩句）或「不做的寫法」也一起補；repo 自己已有等價的分組寫法（例如另一個欄位名）就沿用它、只補缺的部分，並在報告說明 `check` 的 `rounds=` 只認 `- 同輪：`；PLAN 現有的 TODO 項目若在開發中就要求跨版本、多尺寸、多語系的完整矩陣，或有「零差異」卻沒有退路，報告裡列出來，不自己改（改驗收是使用者的決定）。
   - **reviewer 範本**：`.claude/agents/reviewer.md` 的內文和 `$A/reviewer.md` 不同（沒有 `review-package`、問題分級、複審格式，或 repo 自己的版本）；指令檔叫 reviewer 的句子要 writer 附改動摘要、重點或「已確認」的結論，或寫「只審一次」而沒有修正後的複審。有任一項 → 列成「需同意」（建議做）：reviewer 檔的內文換成範本（repo 自己加的、範本沒有的段落保留在範本之後；和範本衝突的列出來問），指令檔改成第 3 章節的審查寫法。不改的話 reviewer 審的是 writer 描述的改動、修正沒人審，`implement.md` 的審查步驟和 reviewer 檔也對不上。
   - **畫面檢查**（repo 有畫面時：網頁、遊戲、App、有 UI 的工具；看原始碼與 PLAN 有沒有畫面類項目或驗收，例如版面、截圖、多語系、視窗大小）：沒有畫面就整項略過，不建 visual-qa。有畫面時逐項看，缺的列成「需同意」（建議做），一起問：
     - `.claude/agents/visual-qa.md` 不存在 → 建立（內文整份照 `$A/visual-qa.md`，frontmatter 照「建立 harness」的子代理規格）；存在但內文和範本不同（沒有「只給一個看圖清單檔路徑」、讀程式或 diff、工具不只 Read）→ 換成範本，repo 自己加的、範本沒有的段落保留在後面，衝突的列出來問。說明：不建的話實作輪沒有人看圖，畫面問題只能等使用者自己發現；`.claude/` 只有 init 能改，loop 與 resolve 都補不了。
     - 指令檔沒有「畫面檢查」章節 → 補（寫法照「建立 harness」第 14 章節）：畫面相關路徑、產生看圖清單檔的指令（repo 還沒有截圖與機械檢查工具就寫「無，呼叫者自己截圖並寫清單檔」）、檢查清單文件路徑、每批張數（預設 8，變了的全部要看）。PLAN 規則補「畫面類項目的驗收含看圖確認」一句（第 7 章節）。
     - 檢查清單文件（例如 `docs/visual-qa.md`）不存在 → init 寫一份骨架（問題類別與判斷方式照 `$A/visual-qa.md`「怎麼看」、已知例外一節留空），純文件。
     - repo 沒有截圖、基準圖比對、通用機械檢查的工具 → 不擋：visual-qa 照樣能用，由呼叫者截圖寫清單檔；建議在 PLAN 加一個工具項目（「畫面檢查工具：截圖矩陣、基準圖指紋、通用機械檢查，輸出看圖清單檔」，附達成判準與最可能錯在哪），屬「PLAN 加項目」，要明講插在哪。
     - STATUS 等你清單有 `[目視]` 項目 → 報告裡指出：建好 visual-qa 之後這類項目由實作輪先交給它看，只有它看不清楚或屬於好不好看的主觀判斷才留給使用者。
   - **里程碑驗收**：指令檔沒有「驗收」章節（第 15 章節：怎麼啟動與操作成品、主要流程、涵蓋範圍）→ 列成「需同意」（建議做）：從 README、規格與既有的測試／截圖工具整理一份（只寫怎麼用，不抄驗收條件），寫不出來的（例如沒有自動操作的工具）列在章節裡當「驗收輪做不到的」。PLAN 沒有任何 `- 里程碑：` → 列成「需同意」：照 PLAN 的內容建議切幾個里程碑（一組做完使用者拿得出來用或展示的狀態，標在那組最後一項；已經 DONE 的不補，免得一開始就連跑好幾輪驗收），每個寫明完成後要不要建議 audit。不切的話驗收輪永遠不會跑，只剩每個切片各自的驗收。
   - **探索模式**（`LOOP_PROFILE=explore`，或開場選了探索）：上面的「新項目核准」、「可證偽格式」、「畫面檢查」、「里程碑驗收」與第 7 項的定期完整檢查到期、`LOOP_GATE_EXCLUSIVE` 建議都不列（使用者另外要哪一項就照嚴謹的做法列）；改查三件，缺的列成「需同意」：指令檔有沒有「實驗目標」一節（第 16 章節）；PLAN 規則有沒有探索的寫法（第 7 章節的探索版）；gate 分級有沒有寫明探索模式每輪跑哪一級（沒寫就是每切片級，最慢的那級太慢時建議補一個快的）。**換模式**：嚴謹換探索，既有的嚴謹規則不刪，只補探索需要的；探索換嚴謹，就是照嚴謹把上面全部檢查一遍，另外把 PLAN 裡只寫一行 `- 有效：` 的 TODO 項目列在報告裡，建議補成完整判準（改驗收是使用者的決定，init 不自己補），並提醒 reviewer 若換成了較輕的模型要不要換回來。
   - 決策政策全文、執行方式：見「瘦身指令檔」。
7. **設定**：`.claude/autoloop.json`、允許規則、`.gitignore` 的 loop 條目缺哪些；既有的允許規則是舊形式（沒有 `bash ` 前綴，或路徑和 `assets` 不同）就列進計畫表的自動項目「把允許規則換成新形式」，報告裡說明原本那條從來沒有匹配過，開輪一直是分類器臨場放行（`check` 的 `ignored=no` 代表 `.autoloop/` 還沒被 ignore）；gates 用到的長駐程序是否在 `run-round.sh` 的 `SWEEP_PATTERN`（vite、node、npm、blender、cargo、playwright、chrom*、python、tail…）裡；`check` 的 `would-kill` 不是空的（例如使用者開著的 dev server）→ 列成「你要做」：run 每輪結束都會清掉它們，要保留就改 `LOOP_SWEEP_PATTERN` 或別在 repo 目錄裡跑。用最近幾個切片記錄估 `LOOP_BUDGET`（最貴一輪的兩倍）；看 PLAN 的 TODO 項目哪些驗收含效能、時間、首幀之類對負載敏感的量測，有就列成「需同意」：在那些項目的標題加 `[獨占]`（repo 的驗證器把標題整行當 ID 或限制標題格式時，改加欄位 `- 獨占：是`；那一輪整機只跑它，同機別的 repo 的實作輪等它做完；沒標的項目和別的 repo 的實作輪並行）；驗收要用到同時只能給一輪用的裝置（實機手機、模擬器、外接硬體），而且同機有別的 repo 也會用它的，建議在那些項目加 `[獨占:<裝置名>]`（例如 `[獨占:手機]`，或欄位 `- 獨占：手機`）：只鎖那個裝置，整機照樣共用，不會擋到只在建置的 repo；同時對負載敏感就兩個都標（`[獨占] [獨占:手機]`，欄位寫 `- 獨占：整機、手機`）；只有這個 repo 用那個裝置就不必標（同一個 repo 本來一次只跑一輪）。並確認指令檔的 PLAN 規則有「驗收含對負載敏感量測（效能、時間、首幀，也包括有逾時門檻的測試）的項目標題加 `[獨占]`（或欄位 `- 獨占：是`）」這一句，沒有就補；指令檔若有「負載高就停」的開場門檻，建議改成看 `LOOP_MACHINE_SLOT`（`exclusive` 時高負載一定來自 loop 以外）並改成等待重試而不是停；gates 或開場腳本裡有長時間不吃 CPU 的等待（等負載下降、下載、外部服務、裝置）就列成「需同意」：讓等待迴圈每次等之前寫一行到 `$LOOP_WAIT_BEAT`（例如 `[ -n "${LOOP_WAIT_BEAT:-}" ] && echo "等負載 $l" > "$LOOP_WAIT_BEAT"`），否則等超過 `LOOP_STALL` 整輪會被當停滯殺掉；等待的上限要小於 `LOOP_WAIT_MAX`（預設 7200 秒），不然有心跳也會被殺；改不了腳本時才調高 `LOOP_STALL`。`check` 的 `waits=` 不是 `ok`（例如 `LOOP_LOAD_WAIT=1800≥stall:1800`）一定要列出來，連同上面的做法。**Gate 重複**（實作輪靠 `run-round.sh gates` 讓同一份程式碼每級只跑一次，見 `implement.md` 第 4 點）：建議 `LOOP_GATE_IGNORE`＝gate 不當輸入讀、只有文件與 gate 寫出的證據的路徑（例如 `docs artifacts`；預設只有 `docs`），列成「需同意」，說明列多了會沿用到過期的 PASS、列少了只是少沿用；指令檔的 gate 章節缺下列任一項就列成「需同意」補上：「純文件」級（只改文件的切片只跑文件檢查）、各級的包含關係（例如「較高級包含較低級」）、定期完整 CI 沿用同一棵樹的 PASS、沿用時驗證記錄的寫法（repo 的文件檢查會核對驗證表時，連同它要接受的寫法一起改）；指令檔有「已觸發的層級不得略過」之類的句子，補一句「沿用同一份程式碼的 PASS 不算略過」；**對負載敏感的 gate 級別**：指令檔哪一級含效能量測或有逾時門檻的測試（定期完整檢查最常見），而 `env` 沒有對應的 `LOOP_GATE_EXCLUSIVE` 項目 → 列成「需同意」：設 `LOOP_GATE_EXCLUSIVE=<級別>[:<小時>h][:<切片數>]`（門檻照指令檔定期檢查那組數字，例如 `full:24h`），說明定期檢查不是 PLAN 項目、標不到 `[獨占]`，不設的話那一輪的槽位會跟著當輪最上面的 PLAN 項目走，量測可能在別的 repo 建置時誤判；只有 lint＋測試、不量測時間的級別不要宣告（`check` 的 `machine=[… gate:…]` 看得出目前判成什麼）；同一級裡同一套測試跑兩次（例如單獨跑測試又跑會重跑全部測試的 coverage）也列成「需同意」，說明改了省多少、會不會少驗什麼。**定期完整檢查的到期**：指令檔或開場腳本用切片數、commit 數或輪數判斷到期，或只看時間、程式沒改也照跑 → 列成「需同意」：改成第 4 章節的 `gates due <級別> 24h`（程式有改而且滿 24 小時才到期，發布前另跑），說明一輪多項之後 commit 數會變多、數 commit 會更常到期。**高風險路徑的完整測試**：指令檔列了高風險路徑（或 PLAN 規則的「輪次怎麼分」列了），但 gate 分級沒有「改到 <路徑> → 加跑 <指令>」→ 列成「需同意」：補進分級表（gate 腳本能自己判斷的建議讓腳本做）。**子代理設定**：政策是每個子代理預設等於三個角色之一——reviewer、decider、visual-qa＝決策輪；explorer＝實作輪；doc-writer＝主 session（visual-qa 是選配，沒有這個檔不算不符）；`env` 有該子代理的覆寫鍵時，那一半以覆寫為準（見「角色與模型需求」的「子代理」）。`check` 的 `agents=` 比的是 session 啟動時的 `env`，開場若重新選了模型或子代理就不能信它：把選定的六個值與子代理覆寫鍵行內帶進去再跑（`LOOP_MODEL_IMPLEMENT=… LOOP_EFFORT_IMPLEMENT=… LOOP_MODEL_DECIDE=… LOOP_EFFORT_DECIDE=… LOOP_MODEL_MAIN=… LOOP_EFFORT_MAIN=… [LOOP_MODEL_REVIEWER=… …] bash <$A>/run-round.sh check`；要刪掉的覆寫鍵帶成空值，例如 `LOOP_MODEL_REVIEWER=`）。結果不是 `ok` → 列成「需同意」：對齊 agents 檔（改 frontmatter 的 `model`／`effort`，指令檔裡寫出子代理模型與強度的表或句子一併改成同樣的值，同一個 docs commit）；`none`（已有 harness 但沒有 `.claude/agents/`）→ 列成「需同意」：建立四個子代理檔（有畫面的 repo 連 visual-qa 共五個；規格同「建立 harness」），否則實作輪叫 reviewer 時只會拿到通用的子代理。**產品 ID**：看 PLAN 的 ID 前綴分出哪些是產品項目、哪些是工具／流程（例如 `P1-`、`F-` 對 `OPS-`、`WF-`），建議 `LOOP_PRODUCT_IDS`（對整個 ID 比對的 regex，例如 `^(P[0-9]+|F)-`）；分不出就不設、說明不設就沒有大局提醒。
8. **新 repo 的盤點**：建置／測試／lint 指令、既有指令檔、測試工具、既有進度文件與大小、gates 會不會啟動長駐子程序。

可調參數都放 repo 的 `.claude/settings.json` 的 `env`，不碰全域設定：`LOOP_MODEL_IMPLEMENT`／`LOOP_EFFORT_IMPLEMENT`／`LOOP_MODEL_DECIDE`／`LOOP_EFFORT_DECIDE`／`LOOP_MODEL_MAIN`／`LOOP_EFFORT_MAIN`（開場選的）、`LOOP_MODEL_<子代理>`／`LOOP_EFFORT_<子代理>`（`REVIEWER`、`DECIDER`、`EXPLORER`、`DOCWRITER`、`VISUAL_QA`；開場選「個別指定」才有，沒設就跟角色走）、`LOOP_STALL`（秒，預設 1800：工作者這麼久沒進展才終止，沒有總時間上限；gate 裡有長時間不吃 CPU 的等待先讓它寫 `$LOOP_WAIT_BEAT`，改不了才調高）、`LOOP_WAIT_MAX`（秒，預設 7200：只有等待心跳、沒有真正進展最多撐多久）、`LOOP_BUDGET`（美元，預設 20：忙著卻做不完的工作者唯一的上限）、`LOOP_BASH_MAX`（秒，預設 7200：單次指令上限）、`LOOP_SWEEP_PATTERN`、`LOOP_CTX_WINDOW`（一般不設：上下文視窗的 token 數。純 CLI 的主 session 靠它算百分比；工作者那邊執行器會從上一輪的結果自動記下各模型的視窗大小，設了就一律用設的值，所以工作者與主 session 用不同模型時不要設；桌面 app 的主 session 由 `get_usage` 直接給百分比，不看它）、`LOOP_WORKER_CTX`（百分比，預設 40：工作者的上下文超過視窗的這個比例，就不再開始新的項目，做完的提交、剩下的留給下一輪）、`LOOP_NOTIFY_CMD`（非桌面 app 環境的通知指令）、`LOOP_BACKGROUND_TASKS`（預設不設：工作者沒有背景子代理與背景指令，Bash 一律前景、單次上限等於 `LOOP_BASH_MAX`；只有確定需要背景時才設 `1`）、`LOOP_PRODUCT_IDS`（regex，哪些切片 ID 是產品項目；設了 `check` 才會算連續非產品切片數、主 session 才會發大局提醒）、`LOOP_PROPOSAL_TTL`（天數，預設 7：提案在等你清單放這麼多天沒處理就移到擱置）、`LOOP_ROUND_SOFT`（分鐘，預設 60，0 關掉：一輪跑到這麼久，工作者停下判斷值不值得繼續追、主 session 推播一則）、`LOOP_ROUND_MAX`（分鐘，預設不設：單輪硬上限，到了當成停滯殺掉；一般不設，只靠 SOFT）、`LOOP_GATE_IGNORE`（以空白分隔的 pathspec，預設 `docs`：算程式碼樹時扣掉的路徑；只放 gate 不當輸入讀的文件與證據）、`LOOP_GATE_REUSE_MAX`（小時，預設 24：PASS 沿用多久）、`LOOP_GATE_EXCLUSIVE`（哪些 gate 級別對負載敏感、到期那輪要獨占整機，每項 `<級別>[:<小時>h][:<切片數>]`，空白或逗號分隔，例如 `full:24h`；一般只有定期完整檢查需要，沒有對負載敏感的檢查就不設）、`LOOP_LOG_DIR`（切片記錄目錄，預設 `docs/progress/log`）、`LOOP_ACCEPT_DIR`（里程碑驗收報告目錄，預設 `docs/progress/accept`；報告存在＝那個里程碑驗過了）、`LOOP_NEEDS_USER`／`LOOP_STATUS_FILE`／`LOOP_PLAN_FILE`（進度檔不在 `docs/progress/` 的預設檔名時設，`check` 解析 `open`、`pending`、`next` 用）、`LOOP_QUEUE_MODE`（整機槽位，一般不設：同一台機器上各 repo 的實作輪預設共用整機並行，只有 PLAN 標題標 `[獨占]` 的項目那一輪獨占；`off`＝這個 repo 不排（也不鎖裝置）、`exclusive`＝每一輪都獨占；工作者看 `LOOP_MACHINE_SLOT` 得知這輪拿到的是哪種）、`LOOP_QUEUE_RES`（一般不設：這個 repo 每一輪都要用的裝置，逗號分隔，例如 `手機`；PLAN 項目標了 `[獨占:…]` 就以項目的為準；工作者看 `LOOP_MACHINE_RES` 得知這輪鎖了哪些）、`LOOP_MACHINE_DIR`（槽位目錄，預設 `~/.cache/autoloop`，所有要一起排隊的 repo 要一樣，必須在本機磁碟）。

## 2. 計畫（給使用者看一次）

把診斷結果整理成一張表，每個要做的事標一類：
- **自動**：init 自己做、不改使用者規則的事——`.claude/autoloop.json`、允許規則、`.gitignore` 條目、開場選好的模型與強度寫進 `env`、`check` 試跑。
- **需同意**：改指令檔（瘦身、補協定、相容性缺口）、PLAN 加項目、`git init`、`env` 參數建議。每項寫三件事：改哪裡（白話，例如「AGENTS.md 第 9、10 節」）、改了會怎樣、不改會怎樣；標出建議做或不做與一句理由。要改的段落原文與替換文字放在表下面，給想細看的人。
- **你要做**：只有使用者能做的——登入、刪 STOP、commit 自己的半成品、AUTH 決定。
- **擋**：哪些檔或哪個步驟這次不能做、為什麼。

新 repo 另外一次問五件事：指令檔用哪個檔名；哪些檢查每切片必跑、哪些 milestone 才跑、哪些定期跑、只改文件的切片跑什麼；允不允許 push，以及這個 repo **額外**要問人的動作（`decide.md` 已涵蓋刪已追蹤檔、遠端操作、放寬 gate、改驗收或方向、改 PLAN 順序、改寫 history、付費、核准 ADR）；哪些路徑屬於高風險（改到就單獨一輪、完整驗，例如 server、共用核心、資料遷移、引擎補丁；寫進 PLAN 規則的「輪次怎麼分」）；代理發現的新工作要不要經使用者核准才進 PLAN（「要（建議）」：提案制；「不要」：指令檔明寫「新項目不需核准」，適合 repo 本身就是工具、想讓代理自主擴張的情況）。探索模式不問最後一件（實驗目標內的新工作直接進 PLAN），改問**實驗目標**：要驗證什麼、做到什麼程度就算有結果、哪些明確不做。

確認「需同意」的項目分兩步，讓不想細看的人一鍵完成：
1. 先在對話裡貼出上面那張表，然後一題 AskUserQuestion（單選）：「照建議做（建議）」——做所有標建議的項目；「逐項選」；「需同意的都不做」——只做自動項目。選項說明寫清楚各自會做哪幾項。
2. 選「逐項選」才再問一次（多選）：每個需同意的項目一個選項，標籤寫白話（例如「精簡 AGENTS.md 的決策規則」，不要只寫節號），建議做的標「（建議）」，說明寫改了會怎樣。超過 4 項就拆成多題。
表裡沒有任何需同意的事（例如已是最新）就不用問，直接說並執行自動項目。

## 3. 執行

只做「自動」與使用者同意的項目，跳過「擋」的檔。新 repo 依序走「建立 harness」→「寫設定」；已有 harness 走「瘦身指令檔」→「寫設定」。

### 建立 harness（新 repo）

指令檔 200 行內，用一般 Markdown 連結指向其他文件，不用 @ 匯入。章節固定：

1. **邊界與工程規範**：從既有文件濃縮，不複製整份規格。
2. **Gates 分級**：純文件／每切片／milestone／定期四級，各列實際指令與包含關係（較高級包含較低級，同一級不重複跑同一套測試）。**依路徑加跑**：高風險路徑（server、共用核心、gateway、資料遷移、引擎補丁…）的完整測試不靠寫 PLAN 的人記得放進驗收，在分級表寫成「改到 <路徑> → 加跑 <指令>」，實作輪收尾照改動路徑加跑（最好由 gate 腳本自己看 `git diff --name-only HEAD` 與未追蹤檔判斷）。哪一級含對負載敏感的檢查（效能量測、有逾時門檻的測試）要寫明，並在 `env` 的 `LOOP_GATE_EXCLUSIVE` 宣告（例如 `full:24h`，門檻照下面第 4 點）：那一級到期的那一輪會自己拿整機獨占，不必也不能靠 PLAN 項目的 `[獨占]`（定期檢查不是 PLAN 項目）。只有 lint＋測試、不量測時間的級別不要宣告，宣告了只會讓同機其他 repo 白等。純文件級只跑文件檢查，適用於只改 `LOOP_GATE_IGNORE` 內路徑的切片。文件檢查以外的 gate 指令，實作輪都經由 `run-round.sh gates run <級別> -- <指令>` 跑，同一份程式碼已有同級或更高級的 PASS 就自動沿用、不重跑，驗證記錄註明「沿用」與那次的證據；文件檢查每次都跑。不得為綠燈刪測試、放寬 tolerance、重跑到綠。pre-commit 只檢查變動檔；完整掃描留在完整 CI。
3. **Loop 協定**：開場先跑開場腳本（`npm run loop:start` 或等價，結束碼 0＝有工作且已建 lock、3＝停止條件、4＝STOP 檔或另一輪進行中），讀 STATUS、PLAN、NEEDS-USER，必要時讀 CODEMAP；有 RESOLVED 的 NEEDS-USER 項目先套用再開工；開場腳本只因 PLAN 沒有 TODO 而擋、卻有 RESOLVED 時，先套用並 commit 再跑一次，仍沒有 TODO 就回 CONTINUE，不寫停止記錄。NEEDS-USER 有 OPEN 項目本身不是停止條件（決策輪會把它擋住的 PLAN 項目標 BLOCKED）；工作樹有停止項的半成品、而該項還是 OPEN 時不續做。中間只做這一輪的項目：PLAN 最上面一個 TODO（BLOCKED 跳過），有 `- 同輪：` 時連同緊接在後的同組項目（一輪多項的做法、退出與做不完見 autoloop 的 `implement.md`）；每個長步驟前 `touch .loop.lock`；中途發現 STOP 只回報不改檔。結尾：跑適用 gates；有第 14 章節且改到畫面相關路徑時做畫面檢查（visual-qa）；寫切片記錄草稿 `docs/progress/log/<切片ID>.md`（含 `## 提案`）、PLAN／NEEDS-USER 的修改與驗收狀態變更；審查：跑 autoloop 的 `review-package`，叫 reviewer 子代理時**只給切片 ID 與審查檔路徑**（reviewer 自己讀實際改動與驗收條件，不靠 writer 的說明；程式碼與這些文件一起，完整審查只做一次）；需修正就修，再以 `review-package --since` 做只看修正的複審，最多兩次，仍未處理就寫停止記錄、開 TECH 項目交決策輪；Minor 記進切片記錄；commit；記錄補 commit hash、更新 STATUS、RESOLVED 改 APPLIED，以 docs commit 提交（這段只有機械內容，由文件檢查腳本把關，不再審）；`rm -f .loop.lock`。
4. **定期完整檢查**：每輪開場跑 `bash <autoloop>/run-round.sh gates due <完整檢查的級別> 24h`，結束碼 0（從沒跑過，或程式有改而且距上次 PASS 超過 24 小時）才到期，該輪只跑完整 CI；程式沒改就不到期，再久都不重跑同一份程式碼；不數切片或 commit（一輪多項有好幾個 commit）；發布前回歸另外跑全套。門檻要和 `env` 的 `LOOP_GATE_EXCLUSIVE`（若該級對負載敏感）寫成同一組數字（`full:24h`），執行器才知道哪一輪該獨占；完整 CI 也經由 `gates run` 跑，同一份程式碼在 `LOOP_GATE_REUSE_MAX` 內已有完整 CI 的 PASS（例如 milestone 剛跑過）就沿用、從那次起重新計算；失敗寫 NEEDS-USER 並停止。
5. **停止條件與停止記錄**：STOP 檔；同一切片連續兩輪 gates 不過；需要人決定；工作樹的未提交檔與停止項清單不一致；STATUS 起點核對不符；PLAN 無 TODO（有 RESOLVED 時照第 3 章節先套用，不算停止）。停止時只提交 NEEDS-USER 與 STATUS 的停止記錄，`git status --porcelain` 原樣寫進該項。例外（可帶著 BLOCKED 提交）的三個條件同時成立才適用，且不得把驗收項改 PASS。
6. **單一 writer**：同一時間只有一個代理寫 working tree；子代理只做調查與審查；supervisor（決策輪）寫入前建 STOP、寫完移除。
7. **PLAN 規則**：順序由使用者決定；代理可拆分正在做的項目（範圍不變、留原位置）、標 DONE；**新項目只能提案**（寫進切片記錄 `## 提案`、等你清單加 `[核准]` 行，使用者核准才進 PLAN；使用者在開場選「不要核准」的 repo 改寫成「代理可把新項目插在最後一項之前，不需使用者核准」）；每項含 ID、目標、驗收條件與驗證指令、狀態，驗收含效能、時間、首幀之類對負載敏感的量測（含有逾時門檻的測試）就在標題加 `[獨占]`，或加欄位 `- 獨占：是`（整機只跑這一輪，同機別的 repo 的實作輪等它；沒標的並行）；要用同機別的 repo 也會用的裝置（實機手機、模擬器）就加 `[獨占:<裝置名>]` 或欄位 `- 獨占：<裝置名>`（只鎖那個裝置，整機照樣共用），驗收條件附 `- 達成判準：…；沒達到：…` 與 `- 最可能錯在哪：…`（寫不出「沒達到」的標 `記錄用`，不當驗收）；**輪次怎麼分**照 autoloop 的「排輪」（SKILL.md）：一輪可做好幾個相鄰項目（欄位 `- 同輪：<ID>、<ID>`，同組相鄰、gate 級別與獨占相同，寫 PLAN 的人定，工作者不臨場加）、每項各自驗收與 commit；新增項目前必做合併評估；同一改動做 N 份照「先導 → 分組 → 最後一起驗」；本 repo 的高風險路徑（單獨一輪、完整驗）：…；工作者做不完就把剩下的留原位給下一輪，不問人；里程碑用欄位 `- 里程碑：<名稱>｜完成後：驗收[、audit（範圍）]`，標在項目上。驗收條件照 autoloop 的「判準要做得到、夠輕」（先確認狀態觸發得出來、開發中只驗必要的、零差異附退路；完整矩陣留給最後一起驗與發布前）；不做的項目改 DONE 加 `- 結果：不做（…）`，不刪；有畫面的 repo：畫面類項目的驗收一律含「看圖確認沒有裁切、變形、重疊、不置中、文字截斷」（visual-qa 通過），寫畫面類判準的人（實作輪、決策輪、resolve）先看過成品截圖再寫，數字判準只補充、不取代看圖；200 行內。**探索版**（`LOOP_PROFILE=explore`）：順序仍由使用者決定；每項只寫 ID、目標、`- 有效：<做完怎麼看出有效>`、驗證指令、狀態，`[獨占]`、`- 同輪：`、`- 里程碑：` 的寫法照上面；實驗目標（第 16 章節）範圍內的新工作代理可直接加進 PLAN（排輪照 SKILL.md，等你清單記 `[知會]` 行），範圍外的照提案；不做的寫法照上面。
8. **NEEDS-USER 格式與本 repo 的補充**：每項 `### ID 標題 — OPEN|RESOLVED|APPLIED — TECH|AUTH`，含背景、選項（每個選項附達成判準／沒達到與最可能錯在哪）、建議、擋住的 PLAN 項目、使用者決定、套用方式。寫一句：「決策政策（哪些可由 supervisor 決定、例外、寫入流程）見 autoloop 的 `decide.md`；本 repo 額外必須問使用者的動作：…」。writer 在輪中遇到 TECH 問題可交 `decider` 子代理，ESCALATE 才寫 NEEDS-USER。gate 或測試失敗涉及環境（負載、別的程序、螢幕鎖定、磁碟、網路）時，先把證據寫進 NEEDS-USER 討論，不自行新增優化或量測項目。
9. **ADR 規則**：架構決定以 PROPOSED 提交並寫 NEEDS-USER，核准前不做依賴它的切片。
10. **腳本規則**：`scripts/harness/*.sh` 一律 `set -eu`；有逾時的 gate 逾時要終止整個程序群組並清暫存；每輪結尾不得留下背景程序；文件檢查腳本要守記錄 commit 的機械規則（驗收狀態改 PASS 必須附存在的證據路徑、PLAN 只刪 DONE 項、RESOLVED 改 APPLIED 時決定已抄進記錄），這些不交 reviewer；驗證器要核對模型、強度等設定時從 `.claude/settings.json` 的 `env` 讀，不把常數寫死在程式裡（改設定不該變成改程式）；harness 的測試不要每個案例複製整份 repo（用暫存目錄只放需要的檔，或共用一份 fixture）。
11. **Git 規則**：小而完整的 commit，Conventional Commits；不 push、不開 PR、不改全域設定。
12. **環境備註**：機器、工具版本、已知的環境坑。
13. **執行方式**：「用 `/autoloop run` 驅動，每輪由 autoloop 的 `run-round.sh` 啟動獨立工作者；停滯判定與費用上限可在 `.claude/settings.json` 的 `env` 設 `LOOP_STALL`、`LOOP_BUDGET`（輪次沒有總時間上限）；log 在 `.autoloop/logs/`；版本標記在 `.claude/autoloop.json`。」
14. **畫面檢查**（只有有畫面的 repo）：流程在 autoloop 的 `implement.md` 第 4 點，這一章只放 repo 專屬的值：
    - **畫面相關路徑**：哪些路徑改到就要做畫面檢查（例如樣式、版面、元件、圖片素材、語系字串）。
    - **準備指令**：產生看圖清單檔的指令（截圖、和進版控的基準圖比對指紋、跑通用機械檢查：文字超出框、同層元件重疊、圖片比例不對、元件超出父框、該置中的沒置中；只列指紋變了的畫面，附原尺寸放大裁圖，機械檢查標出的排前面；超過每批張數就分成幾份清單檔）；還沒有工具就寫「無」，由呼叫者自己截圖並照同一格式寫清單檔。
    - **看圖清單檔格式**：`要看的圖`（路徑，機械檢查標出的註明，有改前改後就兩組）、`機械檢查報告`（路徑或「無」）、`檢查清單`（例如 `docs/visual-qa.md`）、`沒看的`。清單檔只放這些，不放切片 ID、改動說明或任何結論。
    - **每批張數**：一次交給 visual-qa 幾張（預設 8；分批是為了每張看得一樣仔細，不是上限：變了的畫面全部要看）。要縮小範圍（例如某組只看大廳與說明頁）由寫 PLAN 的人寫在項目裡。
    - **其他時機**（寫成 gate 級別或 PLAN 項目，不是每切片的事；里程碑驗收輪的畫面也照這一章的格式交 visual-qa）：定期完整檢查跑全部版本的機械檢查與多版本並排、不看圖；發布前回歸看多版本拼圖 × 主要狀態 × 各語系；工具建好後一次的基線巡檢全部看一遍再建立基準圖（分批看、抽查，免得把既有問題寫進基準）。
15. **驗收**（里程碑驗收輪讀這一章，見 autoloop 的 `accept.md`）：需求規格在哪幾份文件；怎麼啟動成品（建置、開伺服器、開瀏覽器或模擬器的指令，結束怎麼關）；操作工具（例如 Playwright 腳本、測試帳號從哪來）；主要流程清單（使用者一定會走的路）；要涵蓋的版本或平台、語系、視窗大小；每次驗收的流程數與截圖數上限；需要實機或外部服務、驗收輪做不到的部分。驗收輪不讀 PLAN 的驗收條件，所以這一章不要抄驗收條件，只寫「怎麼用」。
16. **實驗目標**（只有探索模式）：要驗證什麼（一兩句）；做到什麼程度就算有結果；範圍內可以自己加的工作（例如前置工具、資料準備、量測）；明確不做的。工作者自己加 PLAN 項目只能在這個範圍內，reviewer 也拿它判斷有沒有跑偏，所以寫具體，不寫「改善效能」這類沒有邊界的話。

其他檔案：`docs/progress/PLAN.md`、`STATUS.md`（含起點核對值一行、`## 等你（不擋 loop）` 與 `## 擱置提案` 兩節）、`NEEDS-USER.md`、`log/`；機器可讀的驗收清單（`docs/progress/ACCEPTANCE.json`，每項有通過條件、負向案例、狀態 PASS／FAIL／BLOCKED／NOT_RUN／NA、證據路徑）；`docs/CODEMAP.md`（200 行內）；`docs/adr/` 與模板；`.claude/agents/`：explorer（唯讀調查，用實作輪的模型與強度：讀程式碼要用寫程式碼的模型）、doc-writer（只寫 docs，用主 session 的：機械工作）、reviewer（唯讀，審實際 diff 找錯並核對提議的兩行判準，用決策輪的：和 writer 不同模型才沒有相關盲點，審查是判斷工作）、decider（唯讀，輪中 TECH 決策，用決策輪的）；有畫面的 repo 另加 visual-qa（唯讀看圖，用決策輪的：判斷工作，而且要和 writer 獨立；內文整份照 `$A/visual-qa.md`，工具**只給 Read**：要看的圖都在清單檔裡，給 Glob／Grep 等於讓它能翻程式碼，就會被寫程式的人的說法帶著走）；沒有加減一級；開場對子代理選了「個別指定」的，用覆寫的值。reviewer 的內文整份照 `$A/reviewer.md`（不靠 writer 的說明、審查範圍、問題分級、複審、回覆格式都在裡面），repo 專屬的補充接在後面。模型與強度寫在各檔 frontmatter 的 `model`／`effort`（`check` 的 `agents=` 之後拿它們和 `env` 比對），寫法依平台的子代理格式，列在計畫裡給使用者確認；唯讀子代理用白名單腳本把 Bash 限制成唯讀。既有巨大的進度文件原文搬到 `docs/progress/archive/`。PLAN 第一項放「驗收稽核」；gates 會啟動長駐子程序時，第一個產品切片之前加「逾時終止與殘留清理」項目。

### 瘦身指令檔（已有 harness）

指令檔是使用者的規則，只動計畫裡使用者同意的段落，一次 `docs:` commit：
- NEEDS-USER 協定裡的 TECH／AUTH 分類細則、decider 核准流程、Supervisor 規則整節 → 換成第 8 章節那一句指向 `decide.md` 的話，加上本 repo 額外要問人的動作（從原文裡挑出 `decide.md` 沒有的）。整節刪掉會讓其他章節的 § 引用錯位時，保留標題只留一行指向。
- 結尾補「不得留下背景程序」（若缺）。
- 沒有說明怎麼驅動 loop 的段落 → 補第 13 章節「執行方式」。
- 相容性缺口裡使用者同意的修改。
- 使用者同意「對齊 agents 檔」時改 `.claude/agents/*.md` frontmatter 的 `model`／`effort`，指令檔裡描述子代理模型與強度的表或句子跟著改（誰改 agents 檔誰同步指令檔，不留給 resolve）；同意「建立子代理檔」時照「建立 harness」的規格建四個檔；同意「里程碑驗收」時補指令檔第 15 章節、在 PLAN 加上使用者同意的 `- 里程碑：` 欄位；同意「畫面檢查」時建或換 visual-qa 檔、補指令檔第 14 章節與 PLAN 規則那一句、寫檢查清單骨架（PLAN 的工具項目照使用者同意的位置插）。改完以選定的六個值與子代理覆寫鍵行內帶入跑 `check`，`agents=` 要是 `ok`。
- 結尾的審查若是兩次完整審查（實作 commit 前一次、記錄 commit 前一次）→ 需同意：改成第 3 章節的寫法（文件草稿寫好後、commit 前一次完整審查，修正只做範圍複審），記錄 commit 的機械規則交文件檢查腳本。
- 指令檔若規定「起點核對值之後只能有 docs commit」，init 的 `chore:` commit 會違反它：在同一個 docs commit 裡把起點核對值移到那個 commit，不要放寬規則。
- 其餘章節不動。改完跑 repo 的文件檢查（若有）。

### 寫設定

1. `.claude/autoloop.json`：`{"version":"<cat $A/VERSION>","build":"<cat $A/BUILD，沒有就 none>","assets":"<$A 的文字路徑>"}`（非 Claude Code 平台另加 `"runner":"<執行器路徑>"`）。這是 repo 的版本標記：`version` 是 semver、只在發布時動；`build` 是安裝時產生的識別，每次重裝都不同。`run` 開場和 `run-round.sh` 每次開輪都要求兩者和 skill 完全相同，不同就要求重跑 init。
2. `.claude/settings.json`：`permissions.allow` 加 `"Bash(bash <$A 的文字路徑>/run-round.sh *)"`（例如 `Bash(bash ~/.claude/skills/autoloop/assets/run-round.sh *)`），有舊形式的（沒有 `bash ` 前綴）就換掉、不要兩條並存。Claude Code 的 Bash 規則是對**整條指令字串做前綴比對**，必須和實際送出的指令開頭一模一樣：run／resolve 一律照字面送 `bash <$A 的文字路徑>/run-round.sh …`（含 `bash `、不展開 `~`），所以規則也要以 `bash ` 開頭。這是窄規則，auto 模式下仍有效、在分類器之前判定；開輪（`implement`／`decide`）、`check`、`sweep`、寫 `.autoloop/main.json` 的 `state`、兩個背景等待 `wait-hold`／`wait-parked` 都是這條規則涵蓋的，主 session 每輪的固定動作因此不必交給分類器臨場判斷；新 repo 另加 `"effortLevel": "high"`、deny `git push`、只預先允許明確列出的安全指令。已有內容就合併，不動其他鍵。
3. `.gitignore` 確保有 `STOP`、`.loop.lock`、`.autoloop/`（沿用檔內既有的寫法，例如前導 `/`）。`.autoloop/` 放 autoloop 自己的執行狀態（`round.pid`、`hold`、`parked`、`main.json`、`logs/`），沒被 ignore 時 `run-round.sh` 拒絕開輪；`STOP`、`.loop.lock` 留在根目錄，因為 repo 自己的 harness 用它們。
4. `env`：`LOOP_PROFILE`（`strict` 或 `explore`，一律明寫，嚴謹也寫，下次 init 才不必再問）；開場選的六個 `LOOP_MODEL_*`、`LOOP_EFFORT_*`（一律明寫；使用者選「沿用」就不動這六個鍵）；子代理：「個別指定」的，和角色不同的那一半寫成 `LOOP_MODEL_<子代理>`／`LOOP_EFFORT_<子代理>`、和角色相同的那一半不寫（已有就刪），「全部跟角色走」刪掉所有子代理覆寫鍵，「跟角色走」「沿用目前的覆寫」不動；加上使用者同意的 `LOOP_SWEEP_PATTERN`、`LOOP_STALL`、`LOOP_BUDGET`、`LOOP_BASH_MAX`、`LOOP_PRODUCT_IDS`、`LOOP_PROPOSAL_TTL`。
5. 先逐字核對：`settings.json` 裡的規則去掉 `Bash(` 與結尾的 ` *)` 之後，必須和你要送的指令開頭 `bash <$A 的文字路徑>/run-round.sh` 完全相同（`bash ` 前綴、`~` 不展開、路徑和 `autoloop.json` 的 `assets` 一致），不一致就修好再往下。auto 模式下試跑通過不代表規則有效（分類器也可能放行），所以這一步不能省。再試跑 `bash <$A 的文字路徑>/run-round.sh check`，確認它不必核准就能跑；不要用 `sweep` 試跑（它會真的殺程序）。`agents=` 要用選定的六個值與子代理覆寫鍵行內帶入再看一次（session 的 `env` 還是舊的）。
6. commit（`chore: autoloop <版本>` 或與 harness 一起），只 add 明確路徑，不含停止記錄清單與使用者的未提交檔。不 push。

## 收尾


回報固定分三段，每次 init 都用同樣的格式與順序，讓使用者能逐項檢查、和上次比對：

1. **設定表**：commit 之後跑 `bash <$A 的文字路徑>/run-round.sh settings`，把它印的表**原樣**貼出來（不改順序、不刪列、不自己重排；它讀的是寫進檔案的值，所以要在寫完之後跑）。這次改過的列在表下用一行列出鍵名（例如「這次改了：LOOP_PROFILE、LOOP_MODEL_REVIEWER」），沒改就寫「這次沒改設定」。
2. **repo 規則表**：固定這幾列、這個順序，每列「項目｜現況｜在哪裡」，沒有的寫「無」不省略：模式與實驗目標（探索模式寫目標一句）、指令檔（檔名與行數）、gate 分級（各級一句與指令）、探索模式每輪跑的 gate 級別（嚴謹寫「不適用」）、依路徑加跑、高風險路徑、定期完整檢查（到期規則）、本 repo 額外要問人的動作、新項目怎麼進 PLAN（提案制／不需核准／探索：實驗目標內直接加）、判準寫法（兩行＋四條／探索一行）、畫面檢查（visual-qa 與章節）、里程碑（PLAN 裡標了幾個）、驗收章節。
3. **這次做了什麼**：改了哪些檔、commit hash、這次跳過（擋）的項目。然後列出 **「run 之前你要做的事」**（依順序，每項一句怎麼做）；清單是空的，下一步就是：「開一個 `<LOOP_MODEL_MAIN>` / `<LOOP_EFFORT_MAIN>` 的 session（寫出選定的值），執行 `/autoloop run`」。已在停止狀態的 repo 另說一句 run 第一輪會續做哪個項目。重新安裝後重跑的 init 要提醒：舊的 run 主 session 載的是舊協定，請把它「收掉」再開新的。

不做的事：不建立排程任務、不 push、不改 `~/.claude/` 下的任何檔、不跑實作輪、不在未經使用者同意下改指令檔內容。

