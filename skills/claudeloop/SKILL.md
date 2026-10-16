---
name: claudeloop
description: 自動開發 loop 的桌面 app 版（autoloop 的後繼，試作中）。`/claudeloop init`：把 repo 準備好（harness、模型、允許規則、ignore、版本標記）。`/claudeloop run`：本 session 是你的窗口兼總調度：開場開好一個工作者 session 與一個顧問 session，之後每輪先洗掉工作者的對話再用訊息派工（做 PLAN 最上面可做的一項），用看門狗盯它、收摘要、再派下一輪；要人決定的事先派顧問讀證據寫簡報，再由主 session 問你、寫入決定；只擋相依的項目，不擋整個 loop；上下文到門檻就請你開新 session 接手。要插需求、要問狀況、要停，都直接在主 session 說。repo 裡不放任何腳本。
---

# 用法

- `/claudeloop init`：每個 repo 做一次；本 skill 重新安裝後再做一次（`BUILD` 不同，run 不啟動）。
- `/claudeloop run`：在已 init 的 repo 啟動或接手 loop。**這個 session 就是你的窗口**：問狀況、插需求、回答問題、說「停」「繼續」「收掉」都在這裡；它不寫程式、不讀大文件，所有重活都開別的 session 做。
- 沒給子指令：repo 有 `.claude/claudeloop.json` 就當 `run`，沒有就當 `init`，並說一句你選了哪個。

**平台**：只支援 Claude 桌面 app 的 Code tab（工作者與顧問是 `start_session` 開的長命 session，每輪用 `clear_session` 洗掉對話、用 `SendMessage` 派工；看門狗用 `claude agents --json` 看它們）。純 CLI 不支援，開場查不到 app 工具就直接說明並結束。

**路徑**：本 skill 的執行檔都在安裝目錄的 `assets/`（下文 `$A`）：`init.md`／`run.md`（兩個子指令的協定）、`implement.md`（工作者 prompt）、`advise.md`（顧問 prompt）、`loop.sh`（唯一的 shell 工具：check、find、watch、status、usage、sweep）、`VERSION`、`BUILD`（安裝時產生）。skill 可以裝在 repo 層或使用者層，路徑要用找的，而且以**文字形式**記住（允許規則是字串比對）：repo 層 `.claude/skills/claudeloop/assets`，使用者層 `~/.claude/skills/claudeloop/assets`（寫 `~`，不要展開）。init 把找到的字串寫進 `.claude/claudeloop.json` 的 `assets`，run 之後一律照那個字串呼叫，例如 `bash ~/.claude/skills/claudeloop/assets/loop.sh check`。

**語言**：對使用者說的話、選單題目與選項，一律用使用者的語言（看對話；沒有就看 repo 文件）。skill 本身用中文寫不代表要用中文回。

**`LOOP-STATUS` 行**只屬於工作者與顧問的最後回覆；主 session 對使用者說話時不加。

# 原則

- **狀態在 repo 不在對話**：PLAN、STATUS、NEEDS-USER 是真相；主 session 自己的狀態在 `.claudeloop/state.json`（gitignore）。任何一個 session 死掉，下一個照檔案接手。
- **訊息只是叫醒，內容在檔案**：app 的「session 結束回合」通知只引最後回覆的前 400 字，推播 200 字。所以工作者最後一行固定格式、細節寫進切片記錄；主 session 被叫醒後以 `loop.sh` 讀檔案為準。
- **回合結束不等於做完**：工作者把指令丟到背景、結束回合，app 一樣會通知主 session、列表也顯示 idle（實測）。主 session 只認最後回覆裡的 `LOOP-STATUS` 行；沒有就是還在做，繼續等看門狗。
- **session 只在使用者開口的回合能開**：app 把 `start_session` 限制在使用者親口說話的回合，被事件、背景指令或別的 session 叫醒的回合一律被拒（實測）。所以工作者與顧問在 `run` 那一回合開好、長期留著；每輪靠 `clear_session`（洗成空白對話，等於新 session，CLI session id 會換、標題不變）加 `SendMessage`（派工，對方的回合立刻開始）。換代也因此要使用者開新 session。
- **一個 repo 同時一個工作者**（第一期）。PLAN 格式從現在起就照平行設計（每項可寫 `- 前置：<IDs>`、`- 獨占：是`），第二期把「同時一個」改成 N 個，各在自己的 worktree。
- **只擋相依的項目**：一個 OPEN 問題擋住的是它「擋住」欄列的項目與相依它們的項目，其他照做；全部都被擋才停。
- **主 session 是唯一的輪間寫入者**：使用者的決定、插的需求，都由主 session 在沒有工作者跑的空檔寫進 repo。顧問只讀、只寫簡報與 NEEDS-USER 的分流行（它跑的時候沒有工作者）。
- **新項目要使用者核准**：工作者發現的新工作只能寫成提案（切片記錄 `## 提案` 加等你清單的 `[核准]` 行），核准才進 PLAN；放太久沒處理的移到 `## 擱置提案`。例外只有拆分既有項目、使用者決定建立的項目，以及指令檔明寫「新項目不需核准」的 repo。
- **提議可證偽**：任何代理寫進 PLAN、NEEDS-USER、ADR 或簡報的提議都附 `達成判準：…；沒達到：…` 與 `最可能錯在哪：<具體、可查證>`；寫不出「沒達到」的只能標記錄用。reviewer 與顧問審查時核對。
- 不替使用者做 AUTH 決定；不放寬 gate、不為綠燈刪測試；不 push、不建排程、不改任何 settings。

# 角色與模型需求

這個 skill 不指定模型。init 開場讀平台官方的模型與強度說明，依下面的工作內容列選項讓使用者選。三個長期角色記在 repo `.claude/settings.json` 的 `env`：`CLOOP_MODEL_IMPLEMENT`／`CLOOP_EFFORT_IMPLEMENT`、`CLOOP_MODEL_ADVISE`／`CLOOP_EFFORT_ADVISE`、`CLOOP_MODEL_MAIN`／`CLOOP_EFFORT_MAIN`。

- **主 session**（run）：掛好幾天。每輪只跑 `loop.sh check`、洗一個 session、送一則訊息、等、讀一行、改標題、發通知；問使用者時只轉述顧問的簡報。不寫程式、不做取捨。**模型的一個未定事項**：`start_session` 的工具說明寫它開出的 session 模型與強度不會高於主 session，但這**沒有實測**（要測得在一個弱模型的 session 裡由使用者親口叫它開強的）。所以 init 建議主 session 用三者中最強的組合當保險，run 開場開完工作者後用 `get_session` 核對實際模型，不同就報告給使用者。已實測的是：這個上限（若存在）不管 session 裡用 Agent 開的子代理（haiku/low 的 session 開得出 opus/high 的子代理），所以 reviewer、decider 用顧問的設定不受工作者的模型影響。
- **工作者**（implement）：最重的工程工作，無人監督做完一個切片：讀規格、改多檔、跑 gate、除錯到過、請子代理審查、寫記錄、commit。做不到要正確停下並留停止記錄。需要頂尖的程式與除錯能力、嚴守協定。
- **顧問**（advise）：最難的推理。只在有 OPEN 項目時跑：讀背景與證據，分 TECH（自己決定）或 AUTH（留給使用者），算出擋住哪些項目，寫一份給人看的簡報（發生什麼、為什麼要你決定、各選項後果、建議）。不寫程式。錯判的代價是越權或讓 loop 白停。
- **init session**：一次性，讀規則與進度文件、改指令檔、寫設定。需要長文閱讀與嚴謹比對。

對照方法：列選項前實際讀平台官方的模型總覽與 effort 說明，依工作內容選，不因費用降級；強度從官方建議的預設起步，有理由才加一級。沒查到就標「推測」。

# 子指令

協定在 `assets/`，開始前用 Read **整份**讀進來再照做：

- `init` → `assets/init.md`
- `run` → `assets/run.md`

本 skill 目錄就是載入時系統訊息寫的「Base directory for this skill」。

# 寫入使用者的決定（只有 run 主 session 做）

時機：沒有工作者、沒有顧問在跑（`loop.sh check` 的 `worker=` 是 none 或 gone）。有在跑就先記下，這輪結束再寫。**只寫純文件**：NEEDS-USER、PLAN、STATUS、ADR 狀態、使用者核准的指令檔措辭、LICENSE／NOTICE 這類純文字；程式碼、測試、腳本、`.claude/` 設定與 agents 檔一律不碰，寫成 RESOLVED 的 `需求：` 項目交工作者，工作者也碰不到的（`.claude/agents/`、指令檔的規則）列給使用者自己改。

1. 寫 `STOP`（一行 `by=main session=<CLI session id> at=<ISO> items=<項目>`；repo 的 harness 只看檔案存不存在，內容讓 `check` 分辨是誰放的），再確認一次 `worker=` 沒在跑。
2. 依 repo 指令檔的 Supervisor 規則改文件，只做純文件修改：
   - NEEDS-USER：該項改 `RESOLVED`，「使用者決定」欄寫內容與日期（YYYY-MM-DD，使用者）。
   - 顧問分流時標成 `BLOCKED`、阻擋欄寫「<NU ID>（等使用者決定）」的 PLAN 項目：改回 `TODO`（位置不動）。
   - 決定改變切片範圍、驗收或新增項目：PLAN 不在停止清單裡就直接改它擋住的項目；在停止清單裡（有未提交修改）就只寫進該項「套用方式」，交給工作者。
   - **插需求**（使用者提新工作或改規則）：NEEDS-USER 新增一項，下一個號碼，標題 `需求：<一句>`，狀態 `RESOLVED`、類別 `AUTH`。「使用者決定」欄照抄原話與日期；「套用方式」寫做什麼、放哪裡（最上面＝下一輪就做／<ID> 之後／最後；改規則不用）、使用者講到的驗收或限制。主 session **不自己改 PLAN、不補規格**，下一個工作者開場把它寫成 PLAN 項目或改規則，再改 APPLIED。**例外**：使用者拍板的內容已經是完整的 PLAN 項目（ID、目標、驗收條件含「達成判準／沒達到」與「最可能錯在哪」、gate、位置），而且不改任何既有項目 → 直接插進 PLAN 指定位置（TODO），不開 NEEDS-USER 項目。
   - **核准提案**（使用者回應等你清單的 `- [核准] 提案 <ID> …` 行）：核准 → 讀切片記錄 `## 提案` 的那一項，照 PLAN 格式插到它建議的位置（使用者另指定就照使用者的），狀態 TODO，兩行判準與疑點原樣帶過去；PLAN 在停止清單裡（有未提交修改）就改走 `需求：` 項目交工作者。不核准 → 把那一行移到 STATUS 的 `## 擱置提案`（沒有就建立，保留記錄路徑）。兩種都從等你清單刪掉該行。
   - 使用者處理掉的等你清單項目：從 STATUS 的 `## 等你` 刪掉；目視驗收結論寫進 STATUS 對應項目。
3. 跑 repo 的文件檢查（若有）。只 `git add` 明確路徑；`docs:` commit；不 push。
4. `rm -f STOP`。回報 commit hash 與寫了什麼。

# 第二期（平行）要做的事，第一期先不做

- 工作者各開 worktree（`start_session` 的 `use_worktree: true`，一樣只能在 `run` 那一回合開好 N 個長命工作者），做完由主 session 合併回 dev，衝突交顧問。
- 進度文件所有權反轉：PLAN、STATUS、NEEDS-USER 只有主 session 寫；工作者只寫程式與自己的切片記錄，要開的 NEEDS-USER 項目寫在切片記錄的固定段落，主 session 搬入。
- `獨占：是` 的項目不和任何人同時跑；主 session 依 `前置` 與 `獨占` 排程，同時最多 `CLOOP_PARALLEL` 個。
- 看門狗每個工作者一支，`state.json` 的 `worker` 變成陣列。
