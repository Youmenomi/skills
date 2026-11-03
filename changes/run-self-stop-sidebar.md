---
type: patch
tested: 82（next-cases.sh 74 項全過；next.pl 只改 `then:` 措辭，判斷沒動）
untested: 88（session 層，要真人開 `/autoloop run` 讓 `next` 跑不起來）
---
主 session 自己停下時不再漏改側欄：`bash $RR next` 跑不起來（例如磁碟滿 ENOSPC）時，主 session 只推播、在對話裡說明，標題停在 `▶ … 進行中`、也沒 `set_unread`。規則原本只寫在離動作表很遠的「側欄與通知」。run.md 的 `stop`、`interrupted` 兩列寫明標題（`title:`，沒給就自己寫 `⚠ loop <repo> · <原因>`）與 `set_unread` true；藍點改成每次停下都設；鐵律新增「自己決定停下前依序做完四件事：改標題、`set_unread` true、推播、在對話裡說明」；「側欄與通知」新增「`next` 跑不起來時」：常見原因、不自己刪檔騰空間或改權限、使用者說「繼續」後重跑原本那一次 `next --exit <結束碼>`。RUNNER.md 的平台能力表註明每種停下都要改標題、未讀與推播。`next.pl` 的 `stop`（含 skill 已更新）與 `interrupted` 的 `then:` 也加上 `set_unread true`，和 park 一致。
