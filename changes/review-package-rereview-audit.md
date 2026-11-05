---
type: minor
tested: 91（沙盒手動跑）；86（gates-cases.sh 45 項全過，code_tree 改成共用 snapshot_tree）；next-cases.sh 74 項全過
untested: 92（要真的開工作者與 reviewer 子代理，下次跑工作者層時驗）；93 與 init 的「reviewer 範本」相容檢查（session 層，要真人開 `/autoloop audit`、`/autoloop init`）
---
reviewer 的審查檔改由腳本產生、修正後只審修正的部分，並新增手動的架構審查。`run-round.sh review-package [--since <tree>]` 把工作樹相對 HEAD（或相對上次審查的樹）的改動寫成一個檔，writer 只把路徑交給 reviewer；reviewer 的內文改成範本 `assets/reviewer.md`（以 diff 為主、要看 diff 以外先說出具體風險、不重跑 gate、「無法從 diff 驗證」清單、Critical／Important／Minor 分級、複審格式），init 照它寫 `.claude/agents/reviewer.md`，已有 harness 的列成需同意；實作輪需修正時以 `review-package --since` 做範圍複審，最多兩次，仍未處理就寫停止記錄、開 TECH 項目交決策輪，Minor 記進切片記錄。新增 `/autoloop audit`（`assets/audit.md`）：使用者手動叫的架構審查，不讀開發者的設計推理，從需求、約束、程式碼與依賴重新判斷架構是否選錯，報告寫在 `.autoloop/audit/`，結論只寫成提案，要採納的帶到 resolve。
