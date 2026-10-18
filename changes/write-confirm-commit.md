---
type: patch
tested: 無（純協定文字；只跑了 tools/check.sh）
untested: 67（工作者層，改到 decide.md，發布前要在沙盒跑）；68、4（68 要真人開 run／resolve session；4 是決策輪正常路徑的回歸，和 67 一起跑）
---
寫入決定時先確認 commit 成功才拆標記：「寫入使用者的決定」（run 與 resolve 共用）與決策輪的寫入，commit 後要結束碼 0、HEAD 變了、自己 add 的路徑已不在暫存區，三項成立才 `rm STOP`；被 hook 以訊息格式退回就在 STOP 保護下改訊息重試，其他原因或重試仍失敗就留著 STOP（工作者因此不在只 staged、沒 commit 的文件上開工），resolve 與主 session 也不刪 `parked`、不叫 loop 繼續，照實回報；主 session 自己寫入失敗時不回迴圈、通知並停。所有 writer 改狀態的步驟（commit、刪 STOP／hold／parked）一步一個命令、各看結束碼，不串成一段腳本、不靠 `set -e`。
