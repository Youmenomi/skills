# Changelog

## autoloop 0.0.0 — 開發中，尚未發布

1.0.0 之前的開發版，沒有相容性承諾。目前的內容：

- 架構：主 session 當迴圈（`/autoloop run`），每輪直接呼叫 skill 的 `run-round.sh`，開一個獨立的 `claude -p` 工作者（NEEDS-USER 有 OPEN → Fable 決策輪，否則 Opus 實作輪）；工作者有自己的程序群組、逾時、殘留清理；需要人決定或主 session 上下文超過 30% 時推手機通知並停下。repo 裡不放任何腳本。
- `/autoloop init`：新 repo 建 harness；已有 harness 的瘦身指令檔；寫 `.claude/autoloop.json`（版本與 assets 路徑）、允許規則 `Bash(<assets>/run-round.sh *)`、ignore。
- skill 可裝在使用者層或 repo 層；`/autoloop run` 要求 `.claude/autoloop.json` 的版號與 skill 的 `VERSION` 完全相同。
- 在 `tests/loop/harness` 驗證過：正常輪、殘留清理、逾時整組殺、Fable 決策輪（TECH 自決／AUTH 留 OPEN）、STOP、並行拒絕、RESOLVED→APPLIED、背景輪喚醒主 session、TaskStop 中斷、上下文百分比、手機推播。正式 repo（threejs-character）跑了 9 輪。
- 版本機制：semver，單一來源 `skills/autoloop/assets/VERSION`；`changes/` + `tools/release.sh`；main 永遠是已發布狀態。
