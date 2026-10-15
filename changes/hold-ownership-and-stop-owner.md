---
type: minor
---
resolve 收齊所有決定後才放暫停標記，寫入前與放下 STOP 後都以 `check` 的 `hold-session` 確認標記還是自己的，不是就不寫、重放再等；主 session 在輪次空檔看到標記只等固定 10 分鐘（不再用 `LOOP_TIMEOUT`），到期而 STOP 不是 resolve 放的就清掉標記繼續、不通知，STOP 是 resolve 的就通知並停；STOP 內容改寫一行 `by=resolve|run|decide|supervisor session=<id> at=<ISO> …`（空檔視為使用者放的），`check` 的 `stop=` 改印 `no|user|resolve|run|decide|supervisor`，並多印 `hold-session=`。
