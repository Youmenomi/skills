---
type: minor
tested: 115（rounds-cases.sh 新增 8 項，共 64 項）；gates 70、next 131、stall 48、slot 80 全過
untested: 主 session 在 PLAN 只剩可解除項目時開輪（走 next=，和一般 TODO 相同路徑）
real-run: 沙盒 converge-1125-1037（參考版 A、待對齊 B；T-02 BLOCKED、阻擋只寫 DONE 的 T-01；repo 開場腳本只找 TODO；PLAN 把 resolve 的補充「按鈕不加陰影」寫成使用者決定），claude-opus-5-5 high、reviewer sonnet，一輪 91 秒 0.66 美元：開場看到 `unblock=T-02` 改回 TODO 另一個 docs commit；按鈕內距 14→12、陰影 0→1 照抄 A；標題 2.5 px（行尾空白置中法）核對框、字級、對齊、文字後以邏輯一致通過，`work/known-diffs.txt` 加上限 2.5 px，切片記錄 `## 已知小差` 列出核對的數字；查 NU-001 原話只有選項標籤，判定陰影是 resolve 補充、照判準做並改正 PLAN 的歸屬；沒有提案、沒有 NEEDS-USER；reviewer 通過。沒涵蓋：提案範圍核對、visual-qa（沙盒沒有畫面）
---
`check` 多一欄 `unblock=`：BLOCKED 項目的 `- 阻擋：` 只點名 PLAN 項目、而且都已 DONE、沒有等使用者時列出，`next=`／`rounds=` 把它當 TODO 算；實作輪開場改回 TODO、刪阻擋行，和進度檔一起 commit（repo 開場腳本只因 PLAN 沒有 TODO 而擋時也照這樣做）。點名的 ID 不在 PLAN 裡、或含 NEEDS-USER 項目，一律不解除。之前這種項目要靠 resolve 手動改回（web-games OPS-68）。
