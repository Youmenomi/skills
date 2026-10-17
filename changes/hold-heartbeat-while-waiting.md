---
type: patch
tested: （待跑）
untested: 66、59、41、47（要真人開 run／resolve session）
---
暫停標記全程心跳：resolve 等這輪結束的背景迴圈每 20 秒 `touch -c .autoloop/hold`，寫入時的心跳也一律 `touch -c`（標記被清掉後不會重建出沒有主人的空檔）；主 session 等標記時從自己開始等的那一刻起算，`max(標記 mtime, 開始等的時間)` 10 分鐘沒更新才算逾時，不再在輪次剛結束時就把一個放得比一輪還久的標記當成遺棄清掉。
