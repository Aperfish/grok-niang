# 来源与许可说明

Grok娘（Grok-Niang）是一个非官方的桌面挂件，与 xAI、Anysphere、OpenAI、Anthropic 均无关联。"Grok"、"Grok Build"、"Cursor" 等名称归各自权利人所有，这里只用来说明挂件配合什么程序使用。角色立绘的服饰和道具上画有与 X、Grok 相近的图形，相关标志的权利归其权利人所有。

| 内容 | 来源 | 许可 |
| --- | --- | --- |
| 挂件程序的大部分代码 | [GPT-Niang](https://github.com/T7moris/GPT-Niang) 1.3.6（提交 `6d7dd76`），© T7moris 与 GPT-Niang 贡献者 | MIT，见 [LICENSE](LICENSE) |
| 登录窗口与只读查询（`runtime/grok-browser.*`、`runtime/account.ps1`） | 改编自 Claude-Niang，© Gryphus-Triune 与 Claude-Niang 贡献者 | MIT，见 [LICENSE](LICENSE) |
| 7 句上游语录 | [DeepSeek-Balance-Whale-Widget](https://github.com/MeteorNOX/DeepSeek-Balance-Whale-Widget)，© MeteorNOX | MIT，见 [语录许可](assets/quotes-LICENSE.txt) |
| `runtime/webview2/` | Microsoft Edge WebView2 SDK | 见 [LICENSE.txt](runtime/webview2/LICENSE.txt) 与 [NOTICE.txt](runtime/webview2/NOTICE.txt) |
| `assets/press.wav`、`assets/release.wav` | 点击音效，由本项目作者提供 | 不在 MIT 授权范围内 |
| `assets/grok-niang.png` | 角色立绘，由本项目作者提供 | 不在 MIT 授权范围内，未经图片权利人允许不得另行使用 |

## 与 GPT-Niang 的主要差别

- 跟随 Grok Build（Cursor）窗口，不再识别 ChatGPT / Codex。
- 额度来自 cursor.com 的用量摘要，分「自家模型、其他模型、总额度」显示；Premium 等套餐的每周额度来自 grok.com。
- 结束提醒来自 Grok Build 的 `stop` 钩子，以本地插件安装，不需要 Codex CLI。
- 在线更新只使用本项目自己的 GitHub Releases。
- 没有沿用 GPT-Niang 的龙娘图片。那些图片不在 MIT 授权范围内。
