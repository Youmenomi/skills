# 待辦與設計記錄

1.0.0 之前的待辦，以及已討論過的結論。做完的項目刪掉，結論併進 README 或 SKILL.md。

## Windows 原生支援（Git Bash + Job Object）

結論（2026-10-13）：理論上可達到與 macOS／Linux 相同的效果，需要在真的 Windows 上實測微調。做在 macOS 流程穩定之後、第一次發布之前。

- 前提：Claude Code 在 Windows 上需要 Git for Windows，它附的 MSYS2 環境已有 bash 與 perl（Git 本身的部分指令就是 shell／perl 寫的），所以使用者不必另外安裝 WSL。WSL 仍然支援。
- 只用 Git Bash 不夠：Windows 沒有 Unix 訊號，`run-round.sh` 被強制結束（TaskStop、「立刻停」）時 trap 不會執行，工作者會變成孤兒繼續寫檔，違反單一 writer。`taskkill /T` 依親子關係殺樹，中間父程序已結束時孫程序會漏。
- 做法：`run-round.sh` 加 Windows 分支，搭配一支小的 PowerShell 輔助腳本（內嵌 C# 呼叫 Job Object API，約 60–80 行）。工作者放進 Job，設 `KILL_ON_JOB_CLOSE`：持有者不管怎麼結束，Job 裡的程序都會跟著結束；逾時與每輪清理也改成關閉 Job。Windows 專屬程式碼合計約 150 行。
- sweep：拿不到原生程序的工作目錄；工作者生出的程序由 Job 收掉，不必依 cwd 找。
- 其他小改：通知改 Windows toast；`ctx-usage.sh` 的 transcript 路徑編碼；`check` 模式的 Windows 輸出。
- 要實測的未知數：Claude Code 在 Windows 上怎麼停止背景工作；允許規則的 `~` 路徑能否匹配；CLI 預設路徑（`claude.exe`）；Git 附的 perl 有沒有 `JSON::PP`；transcript 資料夾命名。
- 測試環境：Mac 上用 UTM 或 Parallels 跑 Windows 11 ARM，跑 `tests/loop/CASES.md` 全部情境。

## 發布流程與 CI

已決定：
- 版本維持 0.0.0 直到滿意；保留 VERSION、`changes/`、CHANGELOG、`release.sh`。本機安裝用 `BUILD`（`install.sh` 寫入）區分，重裝就要重跑 init，版號不動。
- 本機 `main` 等 CI 發布流程決定後再從 `dev` 建立。
- 開發期間 dev 上只放一個 change 檔；`check.sh` 的 change 檔規則只在 CI、推到 main 時檢查。
- 發布：合併 dev 到 main 後由 CI 跑發布（升版、CHANGELOG、刪 change 檔、tag、推 main，並把 main 同步回 dev）。
- 公開之前：強推 dev、刪掉遠端 main。

還沒決定：
- dev 合併進 main 的方式（fast-forward、merge commit 或 rebase；不能 squash，否則 dev 同步不回去）。
- main 的保護規則（要 PR 的話 `GITHUB_TOKEN` 推不上去，要 bypass 或 deploy key）。
- 刪遠端 main 前要先把預設分支改成 dev；這段期間 `npx skills add` 會裝到 dev，`install.sh` 的 curl 安裝會 404。
- 發布前人工測試的提醒（PR 模板勾選清單或不加）。
- 要不要建 GitHub Release 頁面。

## 測試

- 本機沙盒：`tests/loop/sandbox.sh`，情境在 `tests/loop/CASES.md`。
- #23 init 互動流程（AskUserQuestion 確認後執行）還沒實測：第一次在真的 repo 跑 `/autoloop init` 時驗證。
- 之後：先把腳本層情境（CASES.md 分層表：2、18、30、38、43、45、49）寫成 `tests/loop/run-script-cases.sh`，讓 `release.sh` 直接呼叫；再用假 `claude`（`CLAUDE_BIN`）把工作者層的機制情境寫成自動測試，接進 CI。
- 發布前必跑沙盒的規則在 `changes/README.md` 與 `release.sh` 的 `tested:` 門檻，在別的資料夾改本 repo 時也一樣（只跑 `check.sh` 不夠）。

## 跨 repo 的輪次排隊（已做：整機槽位，2026-10-27）

做法在 `skills/autoloop/assets/RUNNER.md`「整機槽位」：`run-round.sh implement` 用 `~/.cache/autoloop/slot` 的 flock（共用 `LOCK_SH`、獨占 `LOCK_EX`，執行器程序持有到工作者結束；`waiting/<pid>` 票決定嚴格先來先跑）；預設共用，只有 PLAN 標題標 `[獨占]` 的項目那一輪獨占（`[共用]`、`LOOP_QUEUE_MODE` 可覆寫，`off` 不排）；決策輪不排。測試 `tests/loop/slot-cases.sh`（情境 74–78）。

還沒做、看需要再做：
- 排隊上限或等太久的通知（原建議：不設上限，等超過約 2 小時通知使用者）。目前主 session 看摘要的 `queued=` 才知道。
- 側欄標題看不出「排隊中」：等待發生在執行器裡，主 session 只看到這輪比較久。要顯示得加結束碼或讓主 session 讀 `check` 的 `machine=`。
- 決策輪與 `claude -p` 啟動本身的尖峰沒排；各 repo「負載高就停」的開場門檻要自己改成看 `LOOP_MACHINE_SLOT` 並等待重試（init 會建議）。
- 效能政策（每切片成本只記錄、成本翻倍才擋…）屬各 repo 的驗收條件，由使用者在該 repo 決定。

## 執行器換成 `claude --bg`（實驗記錄 2026-10-19）

問題：`claude -p` 回合結束程序就退出，工作者的背景子代理與背景指令跟著死，所以現在關背景、拉高 Bash 上限、要求全前景。`--bg` 是沒有終端機的完整 session，文件說背景工作會留著。在 skills repo 用 haiku/low 實測三個 `--bg` 工作者，結果：

- **背景指令會留著，而且列表看得出來**：工作者把 `sleep 45` 丟背景後結束回合，`claude agents --json` 在那 45 秒內一直是 `state=working status=busy`，sleep 結束、工作者被叫醒做完後才變 `done/idle`。和桌面 app 的 session 不同（app 的 session 丟背景後立刻顯示 idle）。執行器可以直接用 `state=done` 當「這輪結束」，不必再靠 LOOP-STATUS 行判斷有沒有做完（狀態行仍要取，當結果）。
- **參數**：`--model`、`--effort`、`--permission-mode auto` 生效（banner 顯示 Haiku 5.5 with low effort、auto mode on）；`--permission-prompts none`、`--max-budget-usd` 不報錯但看不出有沒有生效；`--session-id` **被忽略**（印 warning），改用 `claude agents --json` 回的 `sessionId`（前 8 碼就是 `--bg` 印的 id）找 transcript。工作者環境裡 `CLAUDE_EFFORT` 是空的（`-p` 有設），只影響靠它偵測強度的地方。
- **費用看不到**：transcript、`agents --json`、`~/.claude/jobs/` 都沒有任何 cost 欄位；只有 transcript 每則回覆的 usage（token 數），`claude logs` 是終端機畫面的 ANSI 傾印，不能解析。`-p` 的 `total_cost_usd` 本來就是用 token 乘單價算的，執行器自己加總 usage 乘單價即可，被拒次數與子代理統計則拿不到。
- **程序**：工作者是預先 spawn 的 `claude bg-spare` 程序被認領，pgid 等於自己的 pid，所以群組 kill 可用。Bash 工具的指令在另一個群組（和 `-p`、app session 一樣）。
- **`claude stop`**：殺掉 claude 程序本身，**不殺**它背景留下的指令（`tail -f /dev/null` 活著），sweep 仍然必要。`claude rm` 對 done 與 stopped 的 session 都能刪，`~/.claude/jobs/<id>` 一起清掉。做完的 session 在 rm 之前一直留在列表。
- 需要 workspace trusted（repo 本來就是）。agent view 是 research preview。

換法（協定一字不動，只改 run-round.sh）：啟動改 `claude --bg --name <角色-時間戳> --model --effort --permission-mode auto`，從輸出取 id；等待迴圈改成每 30 秒查 `agents --json` 的 `state`（working 就繼續，順便做停滯偵測；done/failed/stopped 就收）；結果從 transcript 取最後一行 LOOP-STATUS 與 usage 加總；收尾 `claude stop`、群組 kill、sweep、`claude rm`。implement.md、decide.md 裡「子代理一律前景」那段可以刪。待驗：`--max-budget-usd` 是否生效（不生效就用 usage 加總自己擋）、`state=blocked` 加 `waitingFor` 在卡權限時的樣子、連續多輪的穩定性。

## 其他平台

- 不提供各家的執行器；`skills/autoloop/assets/RUNNER.md` 寫明執行器規格、主迴圈需要的平台能力與替代做法、驗收清單，非 Claude Code 平台由 init 請該平台的 AI 依它寫出自己的執行器。
- 尚未在任何其他平台實際走過一次，第一次有人用時要回頭修 RUNNER.md 不清楚的地方。

## 其他

- `run-round.sh sweep` 會無條件刪掉 `.loop.lock`；主 session 開場的 sweep 若遇到別的程序（不是 run-round 啟動的）持有的新 lock 也會刪。確認是否要改成只刪過期的 lock。
