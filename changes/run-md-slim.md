---
type: patch
tested: 82（next-cases.sh 57 項，確認 run.md 改寫沒動到 next 的行為）
untested: 83、79、81（session 層：拆檔後主 session 是否照 run-start.md 開場、壓縮後只重讀 run.md，要真人開 `/autoloop run`）
---
run.md 瘦身：開場搬到新的 `assets/run-start.md`（run.md 開頭叫主 session 先讀它），上下文被壓縮後只需重讀 run.md；刪掉寫給維護者的理由與重複段落（標題格式、通知、側欄合成一節「側欄與通知」，鐵律去重）。run.md 約 19.5k → 11.7k 字元，加上 run-start.md 共約 15.5k（`next` 之前約 27.8k）。SKILL.md 的檔案清單補上 `run-start.md` 與 `next.pl`。
