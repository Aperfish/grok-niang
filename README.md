# Grok娘 · Grok Build 额度挂件

一个住在 Grok Build（Cursor）窗口里的桌面挂件。点角色看剩余额度，点气泡看语录，回答结束时可以提醒你。改编自 [GPT-Niang](https://github.com/T7moris/GPT-Niang)，代码采用 MIT 许可。

非官方作品，与 xAI、Anysphere 无关。

<p align="center">
  <img src="grok-niang-usage/assets/grok-niang.png" width="320" alt="Grok娘角色立绘">
</p>

| 第一页：自家模型 | 再点一下：其他模型 | Premium：每周额度 |
| :---: | :---: | :---: |
| ![自家模型和总额度](https://raw.githubusercontent.com/Aperfish/grok-niang/main/docs/page-1.png) | ![其他模型和总额度](https://raw.githubusercontent.com/Aperfish/grok-niang/main/docs/page-2.png) | ![Premium 的每周额度](https://raw.githubusercontent.com/Aperfish/grok-niang/main/docs/premium.png) |

截图里的数字是示例。

## 需要什么

- Windows 10 或 11
- [Node.js](https://nodejs.org/) 20 或更新版本
- Microsoft Edge WebView2 运行时（Windows 11 自带）
- Grok Build 桌面版，至少打开过一次

## 安装

1. 从 [Releases](https://github.com/Aperfish/grok-niang/releases/latest) 下载 `grok-niang-usage-widget-v*-windows.zip` 并解压，把整个文件夹放在一个固定位置，之后不要移动。
2. 双击「安装Grok娘.cmd」。文件没有数字签名，如果 Windows 提示「已保护你的电脑」，点「更多信息 → 仍要运行」。
3. 打开 Grok Build，角色会出现在窗口右下角。
4. 点角色，再点气泡，在弹出的窗口里登录和 Grok Build 相同的账号。只需要登录一次。

安装会添加三样东西：一个当前用户的计划任务、一个「启动」文件夹快捷方式，以及 Grok Build 本地插件 `~/.cursor/plugins/local/grok-niang`。你自己的 `hooks.json` 和 `mcp.json` 不会被修改。

## 使用

| 操作 | 效果 |
| --- | --- |
| 点角色 | 显示自家模型和总额度，再点切换到其他模型和总额度 |
| 点气泡 | 依次切换到其他模型、语录，再点收起；未登录时打开登录窗口 |
| 拖动角色 | 调整位置 |
| 右键角色 | 打开设置：形象、大小、音效、自动语录、结束提醒、账号等 |

额度分两页，每页两排：上排是 **自家模型**（Grok 与 Cursor 自家模型）或 **其他模型**，下排都是 **总额度**。鼠标停在气泡上可以看到已用比例、重置时间和超额用量。每 5 分钟自动刷新一次。

**Premium、Plus、Super 和新版 Ultra** 与 grok.com 共用一份每周额度，挂件只显示一排「每周额度」和它的重置时间，和 Grok Build 用量面板里的数字相同。其他模型从额外额度扣费，不在这里显示。目前只用 Premium 账号实际验证过。

「回答结束提醒」默认关闭，在右键菜单里打开。

### 换成自己的角色图片

右键角色，选「更换形象」，添加一张透明背景的 PNG 就行。想替换内置图片，就覆盖 `grok-niang-usage/assets/grok-niang.png`。

## 更新

挂件每天检查一次本项目的 GitHub Releases，有新版本时下载、核对校验值，等挂件空闲再安装；安装失败会恢复到上一版。右键角色可以手动检查，也可以关闭自动更新。

1.0.0 没有这个功能，需要手动换一次新版：先双击旧文件夹里的「停用Grok娘.cmd」，再删除旧文件夹，然后安装新版。设置和登录会保留。

## 隐私

- 登录在挂件自己的小浏览器里进行，数据只存在本机的 `%LOCALAPPDATA%\GrokNiangUsage`。挂件的程序看不到你的密码。
- 挂件不读取 Grok Build 保存的登录凭证。
- 查询额度时访问 `https://cursor.com/api/usage-summary`。Premium 等与 grok.com 共用的套餐，还会访问 `https://grok.com/dashboard/api/dashboard/v2/usage-status`；第一次访问或登录过期时，会打开 cursor.com 的用量页，由它带到 grok.com 完成登录，中间会经过它们自己的登录网站。
- 检查更新时只访问 GitHub，不发送账号信息。关闭自动更新后不会自动访问。
- 结束提醒只记录时间和哈希后的编号，不记录对话内容。

额度接口不是公开文档里的接口，以后可能变化。读不出来时，挂件会显示原因，不会显示猜测的数字。

## 停用

双击「停用Grok娘.cmd」。它会移除计划任务、快捷方式和本地插件，保留你的设置。想连登录状态一起删除，请先在右键菜单里选「账号 → 退出登录」，再删除 `%LOCALAPPDATA%\GrokNiangUsage`。

## 许可

代码采用 [MIT License](LICENSE)。各部分的来源见 [NOTICE.md](grok-niang-usage/NOTICE.md)。角色图片和点击音效的许可单独说明，不随代码授权。
