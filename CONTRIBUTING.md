# 參與開發

改動這個 repo 時的固定流程（分支、change 檔、測試分層、沙盒、安裝、發布）寫在 [AGENTS.md](AGENTS.md)，這裡補充結構與升版的細節。

## 結構

```
skills/<name>/SKILL.md      每個 skill 一個資料夾，assets/ 跟著 skill 走
skills/<name>/README.md     skill 的說明（英文），README.zh-TW.md 是中文版
tests/<skill>/              測試床與情境清單（autoloop 的是一個迷你 harness）
changes/                    待發布的 change 檔（type: patch|minor|major）
tools/check.sh              frontmatter、版本、change 檔、README 雙語、語法、核心不綁平台的檢查（CI 每次 push 跑）
tools/release.sh            本機發布：跑全部腳本層測試、升版、CHANGELOG、tag、fast-forward main
tests/loop/run-all.sh       全部腳本層測試（假 claude，不發請求；release.sh 與 CI 都跑它）
install.sh                  複製到 ~/.claude/skills/
```

## README

- 每份 `README.md`（根目錄與 `skills/<name>/`）寫英文，同一層放 `README.zh-TW.md` 中文版，兩份第一行互相連結。`tools/check.sh` 會檢查每份 `README.md` 都有中文版。
- 改一份就改另一份，內容保持一致。
- 只改 `skills/<name>/README*.md` 不需要 change 檔，也不升版；這兩份會跟著 skill 一起被安裝，但執行時不讀。
- 根 README 的 skill 清單表每個 skill 一列，連到它自己的 README。

## 改動與升版

- 日常改動在 `dev` 分支。改了 `skills/` 底下的檔（README 除外），就在 `changes/` 放一個 `<slug>.md`，檔頭 `type: patch|minor|major`，接一行說明，格式見 [changes/README.md](changes/README.md)。只改文件、tests、tools 不需要。
- 版本是 semver，單一來源 `skills/autoloop/assets/VERSION`：**patch** 修復、**minor** 功能、**major** 不相容。版本只在 `tools/release.sh` 發布時升，平常的改動不動它。
- 本機安裝的識別是 `BUILD`：`install.sh` 把 `git describe` 加時間戳寫進裝好的 `assets/BUILD`，`/autoloop init` 記進每個 repo 的 `.autoloop/install.json`（不追蹤，重裝後重跑 init 不產生 commit），`run-round.sh` 要求 `version` 與 `build` 都相同才開輪。所以每次 `./install.sh` 之後，正在跑的 loop 會在這輪結束後自己停，各 repo 重跑 `/autoloop init` 才能繼續。
- 發布在本機做，由負責人決定時機：**發布前**先依 `tests/loop/CASES.md` 的分層表在沙盒用真的工作者跑過，把跑過的情境編號寫進 change 檔的 `tested:`（`release.sh` 沒看到就拒絕）。然後在 `dev` 上跑 `tools/release.sh`：先跑全部腳本層測試（`tests/loop/run-all.sh`，沒過就不發布），再取最高的 type 升版、合併 `changes/` 進 CHANGELOG、commit、打 tag `autoloop-vX.Y.Z`、fast-forward `main`（`dev` 只用 fast-forward 合進 `main`），最後自己 `git push origin dev main --follow-tags`。**main 永遠是已發布狀態**，CI 會擋 main 上殘留的 change 檔。
- 使用者更新：重新安裝，然後在每個 repo 重跑 `/autoloop init`（任何版本都要，`.autoloop/install.json` 的版號必須完全相同）。
- CI（GitHub Actions）每次 push 與 PR 跑兩件事：Linux 上的 `tools/check.sh`，以及 macOS 上的全部腳本層測試（`tests/loop/run-all.sh`）。CI 不發布。
