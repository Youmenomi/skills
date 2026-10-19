<!-- 由 SKILL.md 的「子指令」段載入：`/claudeloop init` 開始前整份讀進來。 -->

# init

init 先做**開場**（平台、自我檢查、選模型），再分三段：**診斷**（唯讀）→ **計畫**（給使用者看一次）→ **執行**（只做能做的）。repo 不乾淨、harness 不相容都不是拒絕的理由；只有標「擋」的情況不寫入，做不了的列成「run 之前你要做的事」。init 一定在桌面 app 裡跑（有 AskUserQuestion），不處理 headless。

## 角色與模型需求

這個 skill 不指定模型。下面描述每個角色做什麼、需要什麼能力；選模型時拿它對照平台官方的模型說明與推理強度選項。

- **主 session**（run）：掛好幾天。每輪只跑 `loop.sh check`、洗一個 session、送一則訊息、等、讀一行、改標題、發通知；問使用者時只轉述顧問的簡報。不寫程式、不做取捨。**模型的一個未定事項**：`start_session` 的工具說明寫它開出的 session 模型與強度不會高於主 session，但這**沒有實測**（要測得在一個弱模型的 session 裡由使用者親口叫它開強的）。所以 init 建議主 session 用三者中最強的組合當保險，run 開場開完工作者後用 `get_session` 核對實際模型，不同就報告給使用者。已實測的是：這個上限（若存在）不管 session 裡用 Agent 開的子代理（haiku/low 的 session 開得出 opus/high 的子代理），所以 reviewer、decider 用顧問的設定不受工作者的模型影響。
- **工作者**（implement）：最重的工程工作，無人監督做完一個切片：讀規格、改多檔、跑 gate、除錯到過、請子代理審查、寫記錄、commit。做不到要正確停下並留停止記錄。需要頂尖的程式與除錯能力、嚴守協定。
- **顧問**（advise）：最難的推理。只在有 OPEN 項目時跑：讀背景與證據，分 TECH（自己決定）或 AUTH（留給使用者），算出擋住哪些項目，寫一份給人看的簡報（發生什麼、為什麼要你決定、各選項後果、建議）。不寫程式。錯判的代價是越權或讓 loop 白停。
- **init session**：一次性，讀規則與進度文件、改指令檔、寫設定。需要長文閱讀與嚴謹比對。

對照方法：列選項前實際讀平台官方的模型總覽與 effort 說明，依工作內容選，不因費用降級；強度從官方建議的預設起步，有理由才加一級。沒查到就標「推測」。

## 0. 開場

1. **平台**：`ToolSearch` 查 `select:mcp__ccd_session_mgmt__get_session`。查不到 → 不是桌面 app：說明 claudeloop 只支援桌面 app（工作者與顧問是 `start_session` 開的長命 session，每輪 `clear_session` 加 `SendMessage` 派工），結束。有 → `get_session self` 記下自己的模型與強度。
2. **自我檢查**：對照本檔「角色與模型需求」的「init session」。不符 → AskUserQuestion「切換後重跑（建議）」／「照目前的繼續」；選切換就停。
3. **選模型**：讀 repo `.claude/settings.json`（及 `settings.local.json`）的 `env`。六個 `CLOOP_MODEL_IMPLEMENT`／`CLOOP_EFFORT_IMPLEMENT`／`CLOOP_MODEL_ADVISE`／`CLOOP_EFFORT_ADVISE`／`CLOOP_MODEL_MAIN`／`CLOOP_EFFORT_MAIN` 都有值 → 只問一題「沿用目前的模型與強度？」（列出三個角色的值），選沿用就不查官方說明、六個鍵原樣保留。否則依「角色與模型需求」的對照方法查官方說明，一次 AskUserQuestion 問三題（工作者、顧問、主 session），每題 2–4 個「模型 / 強度」組合，最符合的放第一個標「（建議）」，說明寫官方定位與為什麼適合。**主 session 題的建議固定是三者中最強的組合**，題目裡講明理由：`start_session` 的工具說明寫它開出的 session 模型與強度不會高於自己，這沒有實測，先當保險；主 session 每輪只花幾千 token，用最強的不貴；run 開場會用 `get_session` 核對工作者實際拿到的模型，不同會報告。寫進設定的一定是使用者選的。

## 1. 診斷（唯讀）

1. **找 `$A`**：`ls .claude/skills/claudeloop/assets/VERSION` 有就用 repo 層，否則 `ls ~/.claude/skills/claudeloop/assets/VERSION`。都沒有 → **擋**：請先安裝 skill。
2. **環境**：`bash <$A 的文字路徑>/loop.sh check`（唯讀）：看 `claude=`（`claude agents --json` 要用的 CLI；missing 就給 `curl -fsSL https://claude.ai/install.sh | bash`，列成「你要做」）、`ignored=`、`stop=`、`dirty=`、`open=`、`next=`。`uname` 是 Darwin 或 Linux；`perl` 在 PATH。
3. **loop 狀態**：`.claudeloop/state.json` 的 `worker` 不是 null 且 `check` 的 `worker=[…: busy|idle]`，或 `check` 的 `autoloop=pid …`（同一個 repo 的 autoloop 輪次在跑），或 `loop-lock` 在 30 分鐘內 → 有輪次在跑 → **擋**：只輸出診斷。兩個 skill 可以共存在同一個 repo（各自的標記、狀態資料夾、`env` 前綴 `CLOOP_`／`LOOP_` 都分開，harness 共用），但**同一時間只能跑一個** loop。`marker` 和 `version`/`build` 不同（skill 重裝過）→ 告訴使用者主 session 下次醒來會自己停（開輪前比對），等它停了再 init；只是改設定 → 請先到主 session 說「停」。只有 `STOP` 檔 → 「你要做」：確認不需要後刪掉。
4. **git 狀態**：不是 git repo 或沒 commit → 「需同意」：`git init` 加第一個 commit。進行中的 merge／rebase → **擋**。其餘把 `git status --porcelain` 分三類：乾淨；與停止記錄一致（正常，記下 run 會續做哪項）；其他未提交檔（「你要做」：run 前先 commit；其中若有 init 要改的檔 → 那幾個檔擋）。一律不 reset、stash、覆寫、刪除。
5. **模式**：**新 repo**（沒有 loop 協定、沒有 `docs/progress/PLAN.md`）→ 建立 harness；**已有 harness** → 瘦身指令檔；**已 init 過**（有 `.claude/claudeloop.json`）→ 版本或路徑不同就更新。**從 autoloop 遷移**（有 `.claude/autoloop.json`）→ 當已有 harness 處理，另外列「需同意」：指令檔裡提到 `run-round.sh`、`.autoloop/`、`/autoloop` 的段落改成 claudeloop 的；`.claude/autoloop.json` 與 `.autoloop/` 的 ignore 條目留著不動（使用者可能還要用 autoloop）。
6. **harness 相容性**：
   - 指令檔只能有一個生效（AGENTS.md 與 CLAUDE.md 都有 → 需同意）。
   - NEEDS-USER 格式：`grep -cE '^#{2,4} +NU-[0-9]+.*\bOPEN\b'` 抓得到 OPEN 標題行嗎？抓不到 → 需同意：改寫成標準格式，或 PLAN 加「格式對齊」項目。
   - PLAN 格式：`check` 的 `next=` 抓得到嗎？標題行要有 ID（大寫字母加數字，如 `T-04`、`P2-08`）與 `TODO|DONE|BLOCKED`。抓不到 → 需同意：對齊。**新欄位**（平行用，第一期只有 `前置` 生效）：每項可加 `- 前置：<ID, …>`、`- 獨占：是`，說明寫進 PLAN 規則。
   - OPEN 與 BLOCKED：開場腳本或指令檔是「只要有 OPEN 就不開工」→ 需同意：改成「OPEN 不擋開工、BLOCKED 跳過、前置未 DONE 跳過；只有停止項的半成品還在等決定時不續做」。
   - 等你清單：STATUS 有沒有 `## 等你（不擋 loop）`，格式 `- [目視|核准|素材|其他|決定] …`。沒有 → 需同意：建立並搬入現有待辦。
   - **新項目核准**：指令檔的 PLAN 規則若允許代理自行把新項目插進 PLAN → 缺口：代理發現的工具、量測、清理工作會合法地擠掉產品項目。需同意（建議做）：改成提案制（規則文字照「建立 harness」第 7 章節）。使用者要讓代理自主擴張就選不做，指令檔明寫「新項目不需核准」。
   - **可證偽格式**：PLAN 規則與 NEEDS-USER 格式沒有要求「達成判準（含沒達到）」與「最可能錯在哪」兩行 → 需同意：補進規則（既有項目不回頭補，工作者碰到時補；reviewer 核對）。
   - 決策政策全文、執行方式：見「瘦身指令檔」。
7. **設定**：`.claude/claudeloop.json`、允許規則、`.gitignore` 的 `.claudeloop/`；gates 用到的長駐程序是否在 `loop.sh` 的 sweep 名單（vite、node、npm、blender、cargo、playwright、chrom*、python、tail…）；用最近幾個切片記錄估 `CLOOP_TOKENS`（最貴一輪的兩倍，看切片記錄或主 session 摘要的 tok）；gates 裡有長時間不吃 CPU 的等待就把 `CLOOP_STALL` 調到比它長。**子代理設定**：政策是每個子代理等於三個角色之一——reviewer、decider＝顧問；explorer＝工作者；doc-writer＝主 session。`check` 的 `agents=` 比的是 session 啟動時的 `env`，開場若重新選了模型就把選定的六個 `CLOOP_*` 值行內帶進去再跑。結果不是 `ok` → 需同意：對齊 agents 檔（改 frontmatter 的 `model`／`effort`，指令檔裡寫出子代理模型與強度的表或句子一併改，同一個 docs commit）；`none`（已有 harness 但沒有 `.claude/agents/`）→ 需同意：建立四個子代理檔（規格同「建立 harness」）。**產品 ID**：看 PLAN 的 ID 前綴分出產品項目與工具／流程項目，建議 `CLOOP_PRODUCT_IDS`（對整個 ID 比對的 regex，例如 `^(P[0-9]+|F)-`）；分不出就不設並說明不設就沒有大局提醒。
8. **新 repo 的盤點**：建置／測試／lint 指令、既有指令檔、測試工具、既有進度文件與大小、gates 會不會啟動長駐子程序。

可調參數都放 repo `.claude/settings.json` 的 `env`，不碰全域：六個模型／強度、`CLOOP_STALL`（1800）、`CLOOP_TOKENS`（0）、`CLOOP_CTX_MAX`（30）、`CLOOP_SWEEP_PATTERN`、`CLOOP_PRODUCT_IDS`、`CLOOP_PROPOSAL_TTL`（10）、`CLOOP_NEEDS_USER`／`CLOOP_STATUS_FILE`／`CLOOP_PLAN`／`CLOOP_LOG_DIR`。

## 2. 計畫（給使用者看一次）

一張表，每件事標一類：**自動**（`.claude/claudeloop.json`、允許規則、ignore、模型寫進 env、`check` 試跑）、**需同意**（改指令檔、PLAN 加項目或欄位、`git init`、env 參數建議；每項寫改哪裡、改了會怎樣、不改會怎樣、建議與理由；替換文字放表下面）、**你要做**（登入、刪 STOP、commit 半成品、AUTH 決定）、**擋**。

新 repo 另外問四件事：指令檔檔名；哪些檢查每切片必跑、哪些 milestone 才跑、哪些定期跑；允不允許 push，以及本 repo **額外**要問人的動作；代理發現的新工作要不要經使用者核准才進 PLAN（「要（建議）」：提案制；「不要」：指令檔明寫「新項目不需核准」，適合 repo 本身就是工具、想讓代理自主擴張的情況）。

確認「需同意」分兩步：先一題單選「照建議做（建議）」／「逐項選」／「需同意的都不做」；選逐項才再問多選（每項一個選項，白話標籤，超過 4 項拆題）。沒有需同意的事就直接執行自動項目。

## 3. 執行

### 建立 harness（新 repo）

指令檔 200 行內，一般 Markdown 連結指向其他文件。章節固定：

1. **邊界與工程規範**：從既有文件濃縮。
2. **Gates 分級**：每切片／milestone／定期三級，各列實際指令。不得為綠燈刪測試、放寬 tolerance、重跑到綠。
3. **Loop 協定**：開場先跑開場腳本（`npm run loop:start` 或等價，結束碼 0＝有工作且已建 lock、3＝停止條件、4＝STOP 檔或另一輪進行中），讀 STATUS、PLAN、NEEDS-USER；有 RESOLVED 的先套用再開工。OPEN 不擋開工；BLOCKED 跳過；`前置` 未全 DONE 跳過；工作樹有停止項半成品而該項還 OPEN 時不續做。只做 PLAN 最上面一個可做的 TODO；每個長步驟前 `touch .loop.lock`；中途發現 STOP 只回報。結尾：跑 gates；寫切片記錄草稿 `docs/progress/log/<ID>.md`（含 `## 提案`）、PLAN／NEEDS-USER 修改與驗收狀態變更；reviewer 子代理看實際 diff（程式碼與文件一起，**只審一次**）；commit；記錄補 hash、更新 STATUS、RESOLVED 改 APPLIED，docs commit（機械內容由文件檢查腳本把關，不再審）；`rm -f .loop.lock`。
4. **定期完整檢查**：距上次完整 CI 超過 24 小時或已完成 5 個切片時，該輪只跑完整 CI。
5. **停止條件與停止記錄**：STOP 檔；同一切片連續兩輪 gates 不過；需要人決定；未提交檔與停止項清單不一致；起點核對不符；PLAN 無可做 TODO。停止時只提交 NEEDS-USER 與 STATUS 的停止記錄，`git status --porcelain` 原樣寫進該項。
6. **單一 writer**：同一時間只有一個代理寫 working tree；子代理只調查與審查；顧問與主 session 寫入前建 STOP、寫完移除。
7. **PLAN 規則**：順序由使用者決定；代理可拆分正在做的項目（範圍不變、留原位置）、標 DONE；**新項目只能提案**（寫進切片記錄 `## 提案`、等你清單加 `[核准]` 行，使用者核准才進 PLAN；開場選「不要核准」的 repo 改寫成「代理可把新項目插在最後一項之前，不需使用者核准」）；每項含 ID、目標、驗收條件與驗證指令、狀態，驗收條件附 `- 達成判準：…；沒達到：…` 與 `- 最可能錯在哪：…`（寫不出「沒達到」的標 `記錄用`，不當驗收），可選 `- 前置：<IDs>`、`- 獨占：是`；200 行內。
8. **NEEDS-USER 格式與本 repo 補充**：每項 `### ID 標題 — OPEN|RESOLVED|APPLIED — TECH|AUTH`，含背景、選項（每個選項附達成判準／沒達到與最可能錯在哪）、建議、擋住的 PLAN 項目、使用者決定、套用方式。一句：「決策政策見 claudeloop 的 `advise.md`；本 repo 額外必須問使用者的動作：…」。gate 或測試失敗涉及環境（負載、別的程序、螢幕鎖定、磁碟、網路）時，先把證據寫進 NEEDS-USER 討論，不自行新增優化或量測項目。
9. **ADR 規則**、10. **腳本規則**（`set -eu`、逾時終止整個程序群組、每輪結尾不留背景程序；文件檢查腳本守記錄 commit 的機械規則：驗收改 PASS 要附存在的證據路徑、PLAN 只刪 DONE 項、RESOLVED 改 APPLIED 時決定已抄進記錄；驗證器要核對模型、強度等設定時從 `.claude/settings.json` 的 `env` 讀，不寫死常數；harness 的測試不要每個案例複製整份 repo）、11. **Git 規則**（小 commit、Conventional Commits、不 push）、12. **環境備註**。
13. **執行方式**：「用 `/claudeloop run` 驅動：主 session 開場開好一個工作者 session 與一個顧問 session，每輪先 `clear_session` 洗掉對話再用 `SendMessage` 派工；看門狗用 claudeloop 的 `loop.sh watch`；`CLOOP_STALL`、`CLOOP_TOKENS`、`CLOOP_CTX_MAX` 在 `.claude/settings.json` 的 `env`；主 session 狀態在 `.claudeloop/state.json`；版本標記在 `.claude/claudeloop.json`。」

其他檔案與 autoloop 相同：`docs/progress/PLAN.md`、`STATUS.md`（含起點核對值、`## 等你（不擋 loop）` 與 `## 擱置提案`）、`NEEDS-USER.md`、`log/`、`ACCEPTANCE.json`、`docs/CODEMAP.md`、`docs/adr/`、`.claude/agents/`（explorer＝工作者的模型與強度：讀程式碼用寫程式碼的模型；doc-writer＝主 session 的：機械工作；reviewer＝顧問的：和 writer 不同模型才沒有相關盲點，審 diff 並核對提議的兩行判準；decider＝顧問的；沒有加減一級。模型與強度寫在 frontmatter 的 `model`／`effort`，`check` 的 `agents=` 拿它們和 `env` 比對；唯讀子代理用白名單腳本限制 Bash）。PLAN 第一項放「驗收稽核」。

### 瘦身指令檔（已有 harness）

只動使用者同意的段落，一次 `docs:` commit：NEEDS-USER 協定裡的 TECH／AUTH 細則與 Supervisor 規則整節 → 換成第 8 章節那一句指向 `advise.md` 的話加本 repo 額外動作；補「不得留下背景程序」；補或改第 13 章節「執行方式」；PLAN 規則補 `前置`／`獨占` 欄位；相容性缺口裡同意的修改；從 autoloop 遷移的段落替換；同意「對齊 agents 檔」時改 `.claude/agents/*.md` frontmatter 的 `model`／`effort` 並同步指令檔裡的子代理模型表述，同意「建立子代理檔」時照「建立 harness」的規格建四個檔，改完以選定的六個值行內帶入跑 `check`，`agents=` 要是 `ok`；結尾審查兩次的指令檔 → 需同意：改成一次（文件草稿寫好後、commit 前），記錄 commit 交文件檢查腳本。其餘不動。改完跑 repo 的文件檢查（若有）。

### 寫設定

1. `.claude/claudeloop.json`：`{"version":"<cat $A/VERSION>","build":"<cat $A/BUILD，沒有就 none>","assets":"<$A 的文字路徑>"}`。
2. `.claude/settings.json`：`permissions.allow` 加 `"Bash(<$A 的文字路徑>/loop.sh *)"`（例如 `Bash(~/.claude/skills/claudeloop/assets/loop.sh *)`）；新 repo 另加 deny `git push`。已有內容就合併。
3. `.gitignore` 確保有 `STOP`、`.loop.lock`、`.claudeloop/`（沿用檔內寫法）。
4. `env`：六個模型／強度（沿用就不動），加上同意的 `CLOOP_STALL`、`CLOOP_TOKENS`、`CLOOP_CTX_MAX`、`CLOOP_SWEEP_PATTERN`、`CLOOP_PRODUCT_IDS`、`CLOOP_PROPOSAL_TTL`。
5. 試跑 `bash <$A 的文字路徑>/loop.sh check`，確認允許規則讓它不必核准；不要試跑 `sweep`。`agents=` 要用選定的六個值行內帶入再看一次（session 的 `env` 還是舊的）。
6. commit（`chore: claudeloop <版本>` 或與 harness 一起），只 add 明確路徑。不 push。

## 收尾

回報：改了哪些檔、commit hash、指令檔行數、gates 分級、sweep 名單與停滯時間／token 上限、本 repo 額外的 AUTH 動作、這次擋的項目。然後列「run 之前你要做的事」；清單空的，下一步就是：「開一個 `<CLOOP_MODEL_MAIN>` / `<CLOOP_EFFORT_MAIN>` 的 session，執行 `/claudeloop run`」。已在停止狀態的 repo 另說 run 第一輪會續做哪項。重裝後重跑的 init 要提醒：舊的主 session 載的是舊協定，請先「收掉」再開新的。

不做的事：不建排程、不 push、不改 `~/.claude/` 下任何檔、不跑工作者、不在未經同意下改指令檔內容。
