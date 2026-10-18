---
type: patch
tested: 2、18、30、38、43、45、49、50、57、58（腳本層全部）、3、69（修正前 69 在 153 秒被判 STALLED，修正後跑完）
untested: 52、53（工作者層，停滯偵測的其他路徑，這次沒重跑）；`root=` 確認是 session 層的協定文字，要真人開 run／resolve session 才驗得到
---
停滯偵測不再把「每個測試一個短命程序」的 gate 當成沒進度：`run-round.sh` 原本每 30 秒只加總當下活著的子孫程序 CPU，程序一結束它用掉的 CPU 就從總和消失，nextest 這類 gate 在閒著的 cargo／python 底下全速跑也增加不到 1 秒（cloudtick 連跑十次 170 秒的測試被當停滯殺掉）。改成每 2 秒取樣一次、記帳累計每個 pid 比上次多用的 CPU（新 pid 全額計入，pid 被重用時以新程序重算），帳本在 `.autoloop/cpu.<pid>`，輪次結束或被中斷時刪除；判斷規則不變（30 秒內 transcript 有寫或累計 CPU 增加 ≥ 1 秒）。 `run-round.sh` 認的是呼叫當下目錄的 git 根目錄：SKILL.md 規定三個子指令都在 repo 根目錄呼叫它，篩 `check` 欄位時一定連 `root=` 一起看，`root=` 不是這個 repo 就作廢重跑（cloudtick 的 resolve 曾在 `cd` 到 scratchpad 的 clone 後跑 `check`，讀到 `round-running=no`）。
