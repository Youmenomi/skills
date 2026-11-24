---
type: minor
tested: 110（rounds-cases.sh：`accept=` 解析、沒有可驗的里程碑、`--milestone` 誤用，加上用假工作者實際開一輪驗收，共 39 項全過）、111（next-cases.sh 新增 6 項，共 129 項全過）
untested: 工作者層（真的模型照 accept.md 啟動並操作成品、兩階段順序、寫報告與提案）——要在有畫面、有「驗收」章節的 repo 跑；設計本身的判準（拿 web-games NU-105／106／108 回報前的版本跑一次，黑箱驗收至少找出一半）還沒做；init 的「驗收」章節與里程碑切分建議（session 層）
---
里程碑驗收：PLAN 項目加 `- 里程碑：<名稱>｜完成後：驗收[、audit（範圍）]`，那一項 DONE、`docs/progress/accept/<ID>.md`（`LOOP_ACCEPT_DIR`）還不存在時，`check` 印 `accept=<ID>`，主 session 先開一輪驗收（新角色 `accept`，`accept.md`，用決策輪的模型，和實作輪一樣排整機槽位）。驗收輪兩階段：先只讀規格與使用者決定、照指令檔新的「驗收」章節實際操作成品、截圖交 visual-qa；寫定之後才讀 PLAN 做漏網對照（條件漏寫／量錯／規格沒寫）。產出報告、提案（含防止再犯，優先補 visual-qa 清單與通用機械檢查，不鼓勵專屬量測工具）、嚴重的開 NEEDS-USER，標了 audit 的在等你清單建議跑 `/autoloop audit`；不改程式與 PLAN。驗收輪結束卻沒寫報告就停靠，不會一直重開。init 建議補「驗收」章節與里程碑切分；連續非產品切片的提醒也建議 audit。
