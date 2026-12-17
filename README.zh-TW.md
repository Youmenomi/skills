[English](README.md) | 繁體中文

# skills

Agent Skills（`SKILL.md` 格式）的集合。目前以 Claude Code 為主，結構與 [Agent Skills](https://agentskills.io) 開放規格相容，之後可逐個 skill 標記支援其他工具。

## 安裝

用 [skills CLI](https://github.com/vercel-labs/skills)，會列出 skill 讓你勾選、並選擇裝到哪些 agent：

```bash
npx skills add Youmenomi/skills -g
```

沒有 Node 的環境，或只想裝到 Claude Code：

```bash
git clone https://github.com/Youmenomi/skills.git && cd skills && ./install.sh
```

兩種方式都會把 `skills/<name>/` 複製到 `~/.claude/skills/<name>/`。更新就是再跑一次，再照各 skill 自己的更新步驟做。

## Skill 清單

| Skill | 做什麼 |
|---|---|
| [autoloop](skills/autoloop/README.zh-TW.md) | 自動開發 loop：每輪開獨立的無頭工作者做一個切片，要你決定的事分流出來、不停下整個 loop，另有 `resolve`、`audit` 幫你拍板與審查架構 |

## 參與開發

repo 結構、改動怎麼測、怎麼發布：見 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 授權

[LICENSE](LICENSE)
