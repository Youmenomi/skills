---
type: minor
tested: 109（rounds-cases.sh 新增，共 31 項全過）；next-cases 122 項全過
untested: resolve 一次寫完、寫入時才定編號、寫入前重做合併評估（session 層，要真人開 `/autoloop resolve` 處理多個決定）
---
resolve 的寫入（web-games 檢討四-11、七-3、七-4）：使用者回答一題不馬上寫，討論完問一次「還有嗎」，收齊後一個空檔全部寫完；新項目討論時用暫名，放下 STOP 後才重讀檔案取下一個號碼（SKILL.md「寫入使用者的決定」同一條，run 主 session 也適用），並重做排輪的合併評估。hold 的 `items` 列出這批要寫的 ID，`check` 新增 `answered=`，`pending=` 扣掉已回答、等寫入的項目，主 session 標題多顯示 `✍N`。
