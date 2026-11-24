---
type: minor
tested: 105、106（rounds-cases.sh 新增，29 項全過）；74–78、82、86、89、94–98、100、102、103（四組既有自動腳本全過）
untested: 1、3、4（實作輪真的照一輪多項做：items save／commit／drop、退出與做不完；決策輪讀整組的停滯案）——要開工作者；web-games 用自己的 patch 流程實跑過三、四項一輪，這裡把它做成指令，還沒在真的工作者上跑
---
執行器認得一輪多項：PLAN 的 `- 同輪：<ID>、<ID>`（雙向認，同組要相鄰；DONE／BLOCKED 成員跳過）讓 `check` 的 `next=` 列整組（`A+B`）、新增 `rounds=[N: …]` 列出還沒開始的輪；`item=`、停滯計數、整機模式與資源都看整組（任一項獨占就獨占、資源取聯集）。新增 `run-round.sh items save|drop|list|commit|reset`：審查前每項改動存成 patch 並暫存，審查通過後逐項 commit；退出的項目反向套用、patch 留在 `.autoloop/items/dropped/`（還原不乾淨就什麼都不改）。implement.md 寫明一輪多項的做法、退出與做不完（不問人、留給下一輪）。
