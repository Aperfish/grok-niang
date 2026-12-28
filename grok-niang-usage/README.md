# grok-niang-usage

挂件程序目录。安装、使用和隐私说明见[项目说明](../README.md)，来源与许可见 [NOTICE.md](NOTICE.md)。

- `Install.ps1` / `Uninstall.ps1`：安装与停用；`Install.ps1 -CheckOnly` 只检查，不修改系统。
- `widget.ps1` / `widget.xaml`：WPF 挂件与界面。
- `runtime/grok-browser.ps1` / `.cs`：挂件自己的小浏览器，负责登录窗口和只读查询。
- `runtime/account.ps1`：登录、退出登录的菜单动作。
- `runtime/usage.mjs` / `plan.mjs`：把用量摘要整理成额度行。
- `runtime/watch.mjs`：后台刷新，每 5 分钟一次。
- `runtime/host-plugin.ps1`：登记和移除 Grok Build 本地插件。
- `runtime/completion-hook.mjs` / `completion-monitor.mjs`：回答结束提醒。
- `runtime/mcp.mjs`：只读额度查询工具 `get_grok_build_usage`。
- `runtime/supervisor.ps1`：打开 Grok Build 时自动显示挂件。
- `runtime/update.mjs`：在线更新，来源是 `releaseSource.repository` 的 GitHub Releases。

测试（安装包里没有测试文件，请使用源码仓库）：

```powershell
npm test
npm run test:windows
```
