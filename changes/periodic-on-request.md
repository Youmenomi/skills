---
type: minor
tested: 82, 98, 100, 110, 111, 134
untested: 真人 run session 收到 periodic-due、說「完整檢查」「這次不用」（下次 run 時看）；既有 repo（threejs-character、slots-daggers）的指令檔要重跑 init 才改
---
定期完整檢查改成只提醒、使用者說了才跑：新設定 `LOOP_GATE_PERIODIC=<級別>[:<小時>h][:<commit 數>]`，`check` 每次重算 `periodic=`（不是清單上的一行，不會不見或過期）；變成到期時推播一次，之後摘要行帶「完整檢查到期（+N 輪）」、每次停下的推播帶它；使用者說「完整檢查」→ `implement --periodic`（prompt 加 `PERIODIC-GATE:`，只跑那一級），說「這次不用」→ `gates skip`（記進 `.autoloop/gates.skip`，不算 PASS）。工作者不再自己判斷到期；init 把指令檔的舊寫法列成需同意
