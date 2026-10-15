# Changelog

## autoloop 0.0.0 — 開發中，尚未發布

1.0.0 之前的開發版，沒有相容性承諾。版號只在 CI 發布時才動，本機安裝以 `BUILD` 識別區分。目前的內容：

- 架構：主 session 當迴圈（`/autoloop run`），每輪直接呼叫 skill 的 `run-round.sh`，開一個獨立的 `claude -p` 工作者（NEEDS-USER 有 OPEN → Fable 決策輪，否則 Opus 實作輪）；工作者有自己的程序群組、逾時、殘留清理；需要人決定或主 session 上下文超過 30% 時推手機通知並停下。repo 裡不放任何腳本。
- `/autoloop init`：新 repo 建 harness；已有 harness 的瘦身指令檔；寫 `.claude/autoloop.json`（版本與 assets 路徑）、允許規則 `Bash(<assets>/run-round.sh *)`、ignore。模型與強度：`env` 六個值都在時只問「沿用目前設定？」，否則查官方說明後問三題。
- skill 可裝在使用者層或 repo 層；`.claude/autoloop.json` 記 `version`（semver）與 `build`（安裝時產生），`/autoloop run` 開場和 `run-round.sh` 每次開輪都要求兩者與 skill 完全相同（否則結束碼 77、主 session 停下），重新安裝就要重跑 init。
- 在 `tests/loop/harness` 驗證過：正常輪、殘留清理、逾時整組殺、Fable 決策輪（TECH 自決／AUTH 留 OPEN）、STOP、並行拒絕、RESOLVED→APPLIED、背景輪喚醒主 session、TaskStop 中斷、上下文百分比、手機推播。正式 repo（threejs-character）跑了 9 輪。
- 版本機制：semver，單一來源 `skills/autoloop/assets/VERSION`；`changes/` + `tools/release.sh`；main 永遠是已發布狀態。
- 停靠標記 `.autoloop/parked`：主 session「停下等使用者」時放標記並在背景等它消失（24 小時一期），resolve 寫完決定或使用者在主 session 回答後移除，loop 自己醒來；`check` 印 `parked=`；開場看到別的 session 留下的 parked 直接接手；「收掉」「繼續」一併清掉。主迴圈分流：`new=0` 且 `halt>0` 不開輪、直接停靠；`halt`／ASK_USER、`waiting` 且工作樹髒、PLAN 無 TODO 但有等你項目，都改為停靠等使用者。
- 暫停標記的歸屬：resolve 收齊決定才放 `.autoloop/hold`，寫入前與放下 STOP 後都以 `check` 的 `hold-session` 認主，不是自己的就不寫、重放再等；主 session 在輪次空檔只等 10 分鐘，到期而 `stop=no` 就清掉標記繼續，否則通知並停；任何角色不刪別人的 hold 或 STOP；init 不用 hold、不用 STOP。
- STOP 內容一行 `by=resolve|run|decide|supervisor session=<id> at=<ISO> …`（沒有 `by=` 是使用者放的，不認得的值是 `other`）；`check` 印 `build=`、`marker=`、`stop=`、`hold-session=`。
- 工作者的子代理一律前景執行（`claude -p` 回合結束即程序結束）；執行器沒看到狀態行記 `ERROR (no status line …)`，摘要多 `subagents=` 與 `dirty=`；主 session 對沒人記錄的半成品（ERROR／TIMEOUT、`dirty=yes`、`new:0`）直接停靠等使用者。
- 執行器預設關掉工作者的背景功能（`CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1`），`LOOP_BACKGROUND_TASKS=1` 才打開；單次 Bash 最長 10 分鐘，長 gate 要拆。
- 工作者單次前景 Bash 的上限等於 `LOOP_TIMEOUT`（`BASH_MAX_TIMEOUT_MS`），預設 10 分鐘；長 gate 帶 `timeout` 即可。
- SKILL.md 只留用法、角色、子指令索引與共用寫入流程；init／run／resolve 協定在 `assets/init.md`、`run.md`、`resolve.md`，子指令開場整份讀入，主 session 的上下文少背其他子指令的內容。
