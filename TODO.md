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

## 跨 repo 的輪次排隊（避免效能量測互相干擾）

問題（2026-10-14）：多個 repo 同時跑 loop 時，一邊的建置／測試會干擾另一邊對負載敏感的量測（threejs-character 的髮片成本、整幀、首次載入；NU-015 記錄的波動到 ±50%），造成誤判 FAIL。目前先手動錯開。

結論：做**全機共用的排隊表**，單位是整輪（不是 gate 裡的步驟），所以 AI 臨時跑的指令也涵蓋在內。

- 排隊表在全機共用位置（例如 `~/.cache/autoloop/queue/`），每輪登記：序號、共用／獨占、repo、pid。每筆由該輪程序持有檔案鎖（perl flock），程序結束就自動釋放，看到沒鎖的登記直接清掉。
- 規則：共用＝前面沒有獨占在排或在跑就開始，可與其他共用並行；獨占＝排第一且沒有任何輪次在跑才開始，跑的期間全部等；獨占排隊時後來的共用不能插隊（不會餓死）。
- 協定寫進 RUNNER.md，任何平台的執行器照同一目錄讀寫就能一起排隊。
- 摘要加排隊時間（例如 `queued=12m`）；逾時從開始跑才算。
- 管不到使用者手動指令、其他 session、Codex 等：量效能時照樣記錄系統負載。
- 待決定：(1) 模式怎麼宣告——建議 repo 預設（env `LOOP_QUEUE_MODE`）加 PLAN 項目標記 `[獨占]`／`[共用]` 覆蓋，決策輪一律共用；threejs-character 預設獨占、slots-daggers 預設共用。(2) 排隊上限——建議不設上限，等超過約 2 小時就通知使用者。
- 討論過但不採用：只在 gate 的量測步驟獨占（B 方案）——AI 除錯時直接跑的 `npm test`、`npx` 等不經 gate 腳本，會漏；量測時 SIGSTOP 暫停其他工作者——`claude -p` 的 API 連線與測試計時會出問題。
- 相關：效能政策也可另外調整（每切片成本只記錄、成本翻倍才擋；三角形數、draw call、貼圖記憶體、首次載入大小維持硬性預算；整幀效能集中到 P4-03），這屬於各 repo 的驗收條件，由使用者在該 repo 決定。

## 其他平台

- 不提供各家的執行器；`skills/autoloop/assets/RUNNER.md` 寫明執行器規格、主迴圈需要的平台能力與替代做法、驗收清單，非 Claude Code 平台由 init 請該平台的 AI 依它寫出自己的執行器。
- 尚未在任何其他平台實際走過一次，第一次有人用時要回頭修 RUNNER.md 不清楚的地方。

## 其他

- `run-round.sh sweep` 會無條件刪掉 `.loop.lock`；主 session 開場的 sweep 若遇到別的程序（不是 run-round 啟動的）持有的新 lock 也會刪。確認是否要改成只刪過期的 lock。
