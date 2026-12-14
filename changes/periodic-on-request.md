---
type: minor
tested: 82, 98, 100, 110, 111, 134
untested: 真人 run session 收到 periodic-due、說「完整檢查」「這次不用」（下次 run 時看）；工作者看到舊寫法指令檔時在提案裡建議重跑 init（沒實跑）；既有 repo（threejs-character、slots-daggers）的指令檔要重跑 init 才改
real-run: 沙盒 wa-real，指令檔加新寫法的第 6 節（級別 `full`）、`LOOP_GATE_PERIODIC=full:24h`。`check` 印 `periodic=[tier:full due:never mode:shared]`，`next` 給 `notify: periodic-due full never`，停下的說明尾端附「要跑就說「完整檢查」，不用就說「這次不用」」。`gates skip` 後 `ok`、提醒消失；改了程式、門檻 0h → `due:age=0h`。`state periodicNext=yes` 後（PLAN 已沒有 TODO）`next` 開 `implement --periodic`，標題「第1輪 完整檢查 full [共用]」。haiku-5-5 low 跑那一輪：只經由 `gates run full` 跑指令檔的指令，`gates.log` 記 `full … periodic-full`，只 commit `docs/progress/log/full-<日期>.md`，PLAN 與 `work/` 沒動，摘要 `item=periodic:full`，`CONTINUE`，$0.02；之後 `periodic=ok`。
---
定期完整檢查改成只提醒、使用者說了才跑：新設定 `LOOP_GATE_PERIODIC=<級別>[:<小時>h][:<commit 數>]`，`check` 每次重算 `periodic=`（不是清單上的一行，不會不見或過期）；變成到期時推播一次，之後摘要行帶「完整檢查到期（+N 輪）」、每次停下的推播帶它；使用者說「完整檢查」→ `implement --periodic`（prompt 加 `PERIODIC-GATE:`，只跑那一級），說「這次不用」→ `gates skip`（記進 `.autoloop/gates.skip`，不算 PASS）。工作者不再自己判斷到期；init 把指令檔的舊寫法列成需同意
