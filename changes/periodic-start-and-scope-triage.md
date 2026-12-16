---
type: minor
tested: 134
untested: 擴大機械檢查範圍那一輪的歸類規則（只改了文字，要等 repo 有這種項目）；既有 repo 的開場腳本要重跑 init 才補上 `LOOP_PERIODIC_GATE`
real-run: 沙盒 p134a、p134b（tests/loop/harness，PLAN 全 DONE，指令檔加第 6 節的 `full` 級、`LOOP_GATE_PERIODIC=full:24h`），claude-haiku-5-5 low。p134a 用舊開場腳本（沒有 TODO 就 exit 3）跑 `implement --periodic`：工作者照例外自己建 lock，只經由 `gates run full` 跑、只 commit `docs/progress/log/full-<日期>.md`，記錄寫明腳本擋了什麼，提案建議重跑 init，CONTINUE，35 秒 $0.02；提案多了一句「定期完整檢查章節要重跑 init 更新」，但這個 repo 的章節已是新寫法（haiku 多套用，不影響行為）。p134b 用新開場腳本與 init 新句子：腳本回 0，同樣只跑 full、只 commit 記錄、沒有多餘提案，28 秒 $0.01。對照：p134b 接著跑不帶 `--periodic` 的一般輪，腳本照舊擋，工作者寫停止記錄、ASK_USER，53 秒 $0.02。
---
web-games 回饋（2026-12-17）兩件。(1) 使用者准許的定期完整檢查輪會被開場腳本的「PLAN 沒有 TODO」擋下（使用者習慣做完一批需求才說「完整檢查」，那時 PLAN 常是空的；上次是工作者自己判斷照跑）：執行器在 `implement --periodic` 輪 export `LOOP_PERIODIC_GATE=<規格>`（一般輪是空值）；init 的開場腳本規格改成這個變數不是空的時沒有 TODO 也回 0、建 lock、不印下一個項目，其餘停止條件照舊，診斷既有 repo 時把缺這條列成「需同意」；`implement.md` 開場第 1 步加例外：有 `PERIODIC-GATE:` 而舊腳本只因沒有 TODO 而擋時照常開工、自己建 lock、提案建議重跑 init。(2) 擴大機械檢查範圍（加畫面、尺寸、狀態或規則）的項目，同一輪要把新範圍報出的問題歸類完才算做完（同一原因算一類；例外限定畫面與元件並附上限；切片記錄寫「未歸類 0」那一行），不再留給下一次完整檢查另開提案補；既有問題清單裡量測工具會重複列出的，同時加進工具的已知差（附上限、處理掉時兩邊一起拿掉）
