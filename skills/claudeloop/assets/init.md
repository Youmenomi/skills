<!-- 由 SKILL.md 的「子指令」段載入：`/claudeloop init` 開始前整份讀進來。 -->

# init

init 先做**開場**（平台、自我檢查、選模型），再分三段：**診斷**（唯讀）→ **計畫**（給使用者看一次）→ **執行**（只做能做的）。repo 不乾淨、harness 不相容都不是拒絕的理由；只有標「擋」的情況不寫入，做不了的列成「run 之前你要做的事」。init 一定在桌面 app 裡跑（有 AskUserQuestion），不處理 headless。

## 0. 開場

1. **平台**：`ToolSearch` 查 `select:mcp__ccd_session_mgmt__get_session`。查不到 → 不是桌面 app：說明 claudeloop 只支援桌面 app（工作者用 `start_session` 開），結束。有 → `get_session self` 記下自己的模型與強度。
2. **自我檢查**：對照 SKILL.md「init session」的需求。不符 → AskUserQuestion「切換後重跑（建議）」／「照目前的繼續」；選切換就停。
3. **選模型**：讀 repo `.claude/settings.json`（及 `settings.local.json`）的 `env`。六個 `CLOOP_MODEL_IMPLEMENT`／`CLOOP_EFFORT_IMPLEMENT`／`CLOOP_MODEL_ADVISE`／`CLOOP_EFFORT_ADVISE`／`CLOOP_MODEL_MAIN`／`CLOOP_EFFORT_MAIN` 都有值 → 只問一題「沿用目前的模型與強度？」（列出三個角色的值），選沿用就不查官方說明、六個鍵原樣保留。否則依 SKILL.md「對照方法」查官方說明，一次 AskUserQuestion 問三題（工作者、顧問、主 session），每題 2–4 個「模型 / 強度」組合，最符合的放第一個標「（建議）」，說明寫官方定位與為什麼適合。**硬限制要在題目裡講明**：主 session 的模型與強度不能低於工作者與顧問（`start_session` 開不出比自己高的），所以主 session 題的建議是三者中最高的那個組合。寫進設定的一定是使用者選的。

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
   - 決策政策全文、執行方式：見「瘦身指令檔」。
7. **設定**：`.claude/claudeloop.json`、允許規則、`.gitignore` 的 `.claudeloop/`；gates 用到的長駐程序是否在 `loop.sh` 的 sweep 名單（vite、node、npm、blender、cargo、playwright、chrom*、python、tail…）；用最近幾個切片記錄估 `CLOOP_TOKENS`（最貴一輪的兩倍，看切片記錄或主 session 摘要的 tok）；gates 裡有長時間不吃 CPU 的等待就把 `CLOOP_STALL` 調到比它長。
8. **新 repo 的盤點**：建置／測試／lint 指令、既有指令檔、測試工具、既有進度文件與大小、gates 會不會啟動長駐子程序。

可調參數都放 repo `.claude/settings.json` 的 `env`，不碰全域：六個模型／強度、`CLOOP_STALL`（1800）、`CLOOP_TOKENS`（0）、`CLOOP_CTX_MAX`（30）、`CLOOP_SWEEP_PATTERN`、`CLOOP_NEEDS_USER`／`CLOOP_STATUS_FILE`／`CLOOP_PLAN`。

## 2. 計畫（給使用者看一次）

一張表，每件事標一類：**自動**（`.claude/claudeloop.json`、允許規則、ignore、模型寫進 env、`check` 試跑）、**需同意**（改指令檔、PLAN 加項目或欄位、`git init`、env 參數建議；每項寫改哪裡、改了會怎樣、不改會怎樣、建議與理由；替換文字放表下面）、**你要做**（登入、刪 STOP、commit 半成品、AUTH 決定）、**擋**。

新 repo 另外問三件事：指令檔檔名；哪些檢查每切片必跑、哪些 milestone 才跑、哪些定期跑；允不允許 push，以及本 repo **額外**要問人的動作。

確認「需同意」分兩步：先一題單選「照建議做（建議）」／「逐項選」／「需同意的都不做」；選逐項才再問多選（每項一個選項，白話標籤，超過 4 項拆題）。沒有需同意的事就直接執行自動項目。

## 3. 執行

### 建立 harness（新 repo）

指令檔 200 行內，一般 Markdown 連結指向其他文件。章節固定：

1. **邊界與工程規範**：從既有文件濃縮。
2. **Gates 分級**：每切片／milestone／定期三級，各列實際指令。不得為綠燈刪測試、放寬 tolerance、重跑到綠。
3. **Loop 協定**：開場先跑開場腳本（`npm run loop:start` 或等價，結束碼 0＝有工作且已建 lock、3＝停止條件、4＝STOP 檔或另一輪進行中），讀 STATUS、PLAN、NEEDS-USER；有 RESOLVED 的先套用再開工。OPEN 不擋開工；BLOCKED 跳過；`前置` 未全 DONE 跳過；工作樹有停止項半成品而該項還 OPEN 時不續做。只做 PLAN 最上面一個可做的 TODO；每個長步驟前 `touch .loop.lock`；中途發現 STOP 只回報。結尾跑 gates、reviewer 子代理看 diff、commit、寫切片記錄 `docs/progress/log/<ID>.md`、更新 STATUS 與驗收狀態、RESOLVED 改 APPLIED、`rm -f .loop.lock`。
4. **定期完整檢查**：距上次完整 CI 超過 24 小時或已完成 5 個切片時，該輪只跑完整 CI。
5. **停止條件與停止記錄**：STOP 檔；同一切片連續兩輪 gates 不過；需要人決定；未提交檔與停止項清單不一致；起點核對不符；PLAN 無可做 TODO。停止時只提交 NEEDS-USER 與 STATUS 的停止記錄，`git status --porcelain` 原樣寫進該項。
6. **單一 writer**：同一時間只有一個代理寫 working tree；子代理只調查與審查；顧問與主 session 寫入前建 STOP、寫完移除。
7. **PLAN 規則**：順序由使用者決定；代理可拆分、標 DONE、把新項目插在最後一項之前；每項含 ID、目標、驗收條件與驗證指令、狀態，可選 `- 前置：<IDs>`、`- 獨占：是`；200 行內。
8. **NEEDS-USER 格式與本 repo 補充**：每項 `### ID 標題 — OPEN|RESOLVED|APPLIED — TECH|AUTH`，含背景、選項、建議、擋住的 PLAN 項目、使用者決定、套用方式。一句：「決策政策見 claudeloop 的 `advise.md`；本 repo 額外必須問使用者的動作：…」。
9. **ADR 規則**、10. **腳本規則**（`set -eu`、逾時終止整個程序群組、每輪結尾不留背景程序）、11. **Git 規則**（小 commit、Conventional Commits、不 push）、12. **環境備註**。
13. **執行方式**：「用 `/claudeloop run` 驅動：主 session 每輪用 `start_session` 開一個工作者 session；看門狗用 claudeloop 的 `loop.sh watch`；`CLOOP_STALL`、`CLOOP_TOKENS`、`CLOOP_CTX_MAX` 在 `.claude/settings.json` 的 `env`；主 session 狀態在 `.claudeloop/state.json`；版本標記在 `.claude/claudeloop.json`。」

其他檔案與 autoloop 相同：`docs/progress/PLAN.md`、`STATUS.md`（含起點核對值與 `## 等你（不擋 loop）`）、`NEEDS-USER.md`、`log/`、`ACCEPTANCE.json`、`docs/CODEMAP.md`、`docs/adr/`、`.claude/agents/`（explorer、doc-writer、reviewer、decider；唯讀子代理用白名單腳本限制 Bash）。PLAN 第一項放「驗收稽核」。

### 瘦身指令檔（已有 harness）

只動使用者同意的段落，一次 `docs:` commit：NEEDS-USER 協定裡的 TECH／AUTH 細則與 Supervisor 規則整節 → 換成第 8 章節那一句指向 `advise.md` 的話加本 repo 額外動作；補「不得留下背景程序」；補或改第 13 章節「執行方式」；PLAN 規則補 `前置`／`獨占` 欄位；相容性缺口裡同意的修改；從 autoloop 遷移的段落替換。其餘不動。改完跑 repo 的文件檢查（若有）。

### 寫設定

1. `.claude/claudeloop.json`：`{"version":"<cat $A/VERSION>","build":"<cat $A/BUILD，沒有就 none>","assets":"<$A 的文字路徑>"}`。
2. `.claude/settings.json`：`permissions.allow` 加 `"Bash(<$A 的文字路徑>/loop.sh *)"`（例如 `Bash(~/.claude/skills/claudeloop/assets/loop.sh *)`）；新 repo 另加 deny `git push`。已有內容就合併。
3. `.gitignore` 確保有 `STOP`、`.loop.lock`、`.claudeloop/`（沿用檔內寫法）。
4. `env`：六個模型／強度（沿用就不動），加上同意的 `CLOOP_STALL`、`CLOOP_TOKENS`、`CLOOP_CTX_MAX`、`CLOOP_SWEEP_PATTERN`。
5. 試跑 `bash <$A 的文字路徑>/loop.sh check`，確認允許規則讓它不必核准；不要試跑 `sweep`。
6. commit（`chore: claudeloop <版本>` 或與 harness 一起），只 add 明確路徑。不 push。

## 收尾

回報：改了哪些檔、commit hash、指令檔行數、gates 分級、sweep 名單與停滯時間／token 上限、本 repo 額外的 AUTH 動作、這次擋的項目。然後列「run 之前你要做的事」；清單空的，下一步就是：「開一個 `<CLOOP_MODEL_MAIN>` / `<CLOOP_EFFORT_MAIN>` 的 session，執行 `/claudeloop run`」。已在停止狀態的 repo 另說 run 第一輪會續做哪項。重裝後重跑的 init 要提醒：舊的主 session 載的是舊協定，請先「收掉」再開新的。

不做的事：不建排程、不 push、不改 `~/.claude/` 下任何檔、不跑工作者、不在未經同意下改指令檔內容。
