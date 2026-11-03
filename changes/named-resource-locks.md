---
type: minor
tested: 89（新增，slot-cases.sh 的 89 段）；74–78（slot-cases.sh 全部）；82（next-cases.sh）；86（gates-cases.sh）
untested: init 建議加 `[獨占:<裝置>]` 的流程（session 層，要真人重跑 `/autoloop init`）；真工作者在等資源後啟動（工作者層）
---
指名資源鎖：同時只能給一輪用、但幾乎不吃 CPU 的裝置（實機手機、模擬器）不必再用 `[獨占]` 鎖住整台機器。PLAN 項目標題標 `[獨占:手機]`（也接受 `[exclusive:phone]`、多個名稱 `[獨占:手機,模擬器]`），或欄位 `- 獨占：手機`（值不是是／否就是名稱，括號註記不算；`整機` 表示整機也獨占），那一輪只鎖那個裝置，整機照樣共用，和別的 repo 只在建置的實作輪並行；`[獨占]` 與 `[獨占:手機]` 一起標就兩個都鎖。每個資源在 `LOOP_MACHINE_DIR/res/<名稱>/` 有自己的 flock 與排隊票（同整機槽位的先來先跑），等裝置的輪不會擋住只用 CPU 的輪。取鎖順序固定（先資源、依名稱排序，最後整機），不會互等卡死；等裝置時手上沒有整機槽位，不擋後到的獨占輪。`run-round.sh implement` 新增 `--res`（測試用），repo `env` 可設 `LOOP_QUEUE_RES`（每一輪都要的裝置）；`LOOP_QUEUE_MODE=off` 也不鎖資源。啟動行多 `res=`，`check` 多 `res=[…]`（各資源的持有者與等待數，名稱不合規則印 `invalid(…)`），`QUEUED`、`INTERRUPTED`、`STOPPED` 摘要寫明在等哪個資源；工作者環境多 `LOOP_MACHINE_RES`，不繼承資源鎖的描述子；`sweep` 也清各資源的死記錄。init 對要用共用裝置的項目建議加 `[獨占:<裝置>]`（只有一個 repo 用那個裝置時不必標），RUNNER.md 寫明規格。
