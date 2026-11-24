---
type: minor
tested: 107（gates-cases.sh 新增 7 項，103 段改成「程式沒改不到期」，共 67 項全過）、108（stall-cases.sh 新增 7 項，共 36 項全過）；rounds-cases、next-cases、slot-cases 全過
untested: 1（工作者真的在 LOOP_ROUND_SOFT 停下判斷）；run 主 session 背景跑 wait-long 並推播（session 層）；init 把定期完整檢查改成 `gates due`、補依路徑加跑的相容檢查（session 層）
---
時間與到期（web-games 檢討四-3～四-6）：單輪時間檢查點——`LOOP_ROUND_SOFT`（預設 60 分）傳給工作者，到點後每次要重跑或再追一個判準前先判斷值不值得、照「做不完」拆給下一輪；主 session 背景跑新的 `wait-long`，輪次跑滿就推播；`LOOP_ROUND_MAX`（預設不設）是硬上限，到了當成停滯殺掉。提案過期改用天數（`LOOP_PROPOSAL_TTL` 預設 7 天，等你清單寫「提於 <日期>」）。新增 `gates due <級別> [<小時>h]`：從沒跑過、或程式有改而且滿門檻才到期，程式沒改再久都不重跑；`LOOP_GATE_EXCLUSIVE` 用同一條規則，範本改成 `full:24h`，不再數切片或 commit。高風險路徑的完整測試寫成 gate 分級的「改到 <路徑> → 加跑」，實作輪收尾照改動路徑加跑，init 檢查缺漏。
