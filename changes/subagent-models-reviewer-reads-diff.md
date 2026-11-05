---
type: minor
tested: 57、90（沙盒跑 `check` 與 `next`）
untested: 1、4（implement.md 叫 reviewer 的方式改了，要真的開工作者，下次跑工作者層時驗）；init 的子代理選單與 reviewer 獨立性相容檢查（session 層，要真人開 `/autoloop init`）
---
子代理的模型可以個別指定：預設照舊（reviewer、decider 跟決策輪，explorer 跟實作輪，doc-writer 跟主 session），`/autoloop init` 選模型時多問一題，選「個別指定」就寫選填的 `LOOP_MODEL_<子代理>`／`LOOP_EFFORT_<子代理>`（`REVIEWER`、`DECIDER`、`EXPLORER`、`DOCWRITER`），`check` 的 `agents=` 以覆寫為準、`models=` 另列有覆寫的子代理；init 的角色說明寫明 reviewer 每個實作輪都跑、用的是決策輪的模型。reviewer 不再靠 writer 的說明：實作輪叫它時只給切片 ID 與範圍，reviewer 自己讀實際 diff、未追蹤檔、驗收條件與記錄草稿，writer 的「已驗證」只當待查證的主張；init 對已有 harness 檢查 reviewer 檔與指令檔是否照這個做。
