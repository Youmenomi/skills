---
type: patch
tested: 82（next-cases.sh 新增 9 個檢查：等使用者行的第一個詞、NEEDS-USER 與 PLAN 標題裡標題文字或括號註記中的狀態字、摘要行被殺指令裡的 ` | `；改前其中 5 個失敗）；74–78、89、86（slot-cases.sh、gates-cases.sh 全部）
untested: 67（工作者層，decide.md 改了分流措辭與「格式不對的等使用者行重新分流」，發布前要在沙盒跑）
---
關鍵字只在格式規定的位置才算數，不再是整行任何地方出現就算。`check` 的 `open=`：「等使用者」那一行只看冒號後第一個詞，`全停` 是 halt、`擋住` 是 waiting，其他算 new 交給下一個決策輪改寫；以前「擋住 UI-4（…不全停：OPS-9 可做）」被當成全停，主 session 停靠約 5 小時（web-games NU-017）。NEEDS-USER 項目的狀態改取標題裡括號以外最後一個 OPEN／RESOLVED／APPLIED，標題文字有 OPEN（例如 `需求：OPEN API 文件 — RESOLVED`）不再算 OPEN；PLAN 標題的狀態字同樣不算括號裡的註記（`— TODO（原 BLOCKED）` 是 TODO）。`next` 讀摘要行時在 ` | LOOP-STATUS:` 切開、欄位取第一次出現，被殺程序的指令含 ` | ` 或 `exit=` 時不再錯位。decide.md 規定冒號後第一個詞必須是擋住或全停、說明不再用「全停」兩字；RUNNER.md、init.md、resolve.md 同步。
