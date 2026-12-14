# AIBalance — macOS 顶部状态栏 AI 余额与用量监控

一款极轻量的原生 **Swift + SwiftUI** macOS 顶部状态栏（Menu Bar）应用，零第三方依赖、编译产物仅约 **1.5 MB**，实时监控主流 AI 大模型 API 余额、订阅制配额（5 小时 / 每周窗口）以及今日 Token 消耗趋势。

## 界面预览

### 顶部状态栏双行显示（自动适配浅色 / 深色菜单栏）

<p align="center">
  <img src="docs/images/menubar-preview.png" alt="状态栏双行预览" width="520" />
</p>

### 详情面板（白天 / 夜间双皮肤自适应）

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/preview-light.png" alt="白天皮肤预览" width="380" /><br />
      <sub>白天模式</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/preview-dark.png" alt="夜间皮肤预览" width="380" /><br />
      <sub>夜间模式</sub>
    </td>
  </tr>
</table>

## 核心特性

- **九大主流 AI 平台与中转站支持**
  - **API 按量余额**：DeepSeek、硅基流动（SiliconFlow）、Moonshot Kimi、OpenRouter、**OneAPI / NewAPI 自定义中转站**（双通道自动兼容）
  - **订阅制配额**：Antigravity、Cursor（支持只读自动解析本机登录态）、Claude Pro、ChatGPT Plus
- **Retina 上下双行状态栏**
  - 左侧图标随卡片 **📌 图钉** 自动切换为对应大模型图标
  - 右侧紧凑分列展示 **`5小时`** 与 **`每周`** 剩余配额，百分号严格上下右对齐，模板图像自动适配浅色/深色菜单栏
- **交互式今日 AI 用量看板**
  - 大号展示今日累计消耗（万 tokens），右侧附带从当日首次使用 AI 时刻起算的平滑趋势曲线（支持**鼠标悬停滑动查看分时累计数值**）
  - 顶部配备 **「总余额」翡翠绿胶囊徽章**，点击可一键切换 `¥ CNY` / `$ USD` 汇率折算
  - 卡片默认紧凑折叠满额次要配额，支持**一键内嵌展开 7 日变化趋势图**、悬停微光反馈与右键上下调序
- **三档皮肤与专属应用图标**：支持「跟随系统 / 始终白天 / 始终夜间」一键切换，内置 1024px 高清 Apple HIG 风格 `.icns` 图标
- **本地加密、测试连接与自动化**
  - 账号编辑弹窗内置 **「测试连接」** 按钮，保存前即可实时校验余额与套餐返回
  - 所有 API Key / Token 通过 **CryptoKit AES-256-GCM** 结合本机硬件 `IOPlatformUUID` 派生密钥加密存储（`0600` 权限），零明文落盘且无钥匙串反复弹窗
  - 支持列表拖拽排序、**1 / 5 / 15 / 30 / 60 分钟** 自动刷新、低余额 macOS 系统通知提醒与 `SMAppService` 开机自启动

## 支持平台与接入方式

| 平台 | 分类 | 接入方式 |
| :--- | :--- | :--- |
| **Antigravity** | 订阅额度 | 安装官方 `agy` CLI（`brew install --cask antigravity-cli`）并登录后自动调用 `agy usage --json` 实时同步配额，同时扫描本地会话日志统计今日全量 Token（也支持 `statusline` 桥接或手动填写百分比） |
| **DeepSeek** | API 余额 | 填写 API Key（调用官方 `/user/balance`） |
| **硅基流动** | API 余额 | 填写 API Key（调用官方 `/v1/user/info`） |
| **Moonshot Kimi** | API 余额 | 填写 API Key（调用官方 `/v1/users/me/balance`，支持自定义 `.cn` / `.ai` Base URL） |
| **OpenRouter** | API 余额 | 填写 API Key（调用官方 `/api/v1/credits`，自动回退 `/api/v1/auth/key`） |
| **OneAPI / NewAPI** | API 余额 | 填写中转站 Base URL 与 `sk-...` 令牌（自动查询 `/v1/dashboard/billing`），或填系统访问令牌 + User ID（自动回退 `/api/user/self`） |
| **Cursor** | 订阅额度 | 勾选「自动读取本机 Cursor 登录态」或手动填写 `WorkosCursorSessionToken` |
| **Claude Pro** | 订阅额度 | 填写 `claude.ai` 的 `sessionKey` Cookie |
| **ChatGPT Plus** | 订阅额度 | 填写 `chatgpt.com/api/auth/session` 返回的 `accessToken`（支持直接粘贴整段 JSON） |

## 环境要求

- macOS 14.0 (Sonoma) 及以上
- 从源码编译需要 Xcode / Swift 5.9+ 工具链

## 快速开始

### 方式一：直接下载 Release

前往本仓库的 **Releases** 页面下载最新 `AIBalance-v1.0.0-macOS.zip`，解压后将 `AIBalance.app` 拖入 `/Applications` 双击运行。

> 若首次打开提示来自未识别开发者，请在系统设置「隐私与安全性」中点击「仍要打开」，或执行 `xattr -dr com.apple.quarantine /Applications/AIBalance.app`。

### 方式二：从源码一键编译打包

```bash
git clone https://github.com/Arthas-2234/AIBalance.git
cd AIBalance
chmod +x scripts/build_app.sh scripts/antigravity_statusline_bridge.sh
./scripts/build_app.sh
open -n ./AIBalance.app
```

## 项目结构

```text
├── Package.swift                                  # Swift Package 配置（macOS 14+，链接 sqlite3）
├── Resources/Info.plist                           # LSUIElement=true（无 Dock 图标常驻菜单栏）
├── scripts/
│   ├── build_app.sh                               # Release 编译、.app 组装与本地 Ad-Hoc 签名
│   └── antigravity_statusline_bridge.sh           # Antigravity CLI 官方 statusline 桥接脚本
└── Sources/AIBalance/
    ├── AIBalanceApp.swift                         # 应用入口（MenuBarExtra + Settings 窗口）
    ├── Models/ProviderModels.swift                # 平台定义、配额桶、今日统计与加载状态
    ├── Services/
    │   ├── ProviderFetcher.swift                  # 七大平台余额/配额抓取引擎
    │   ├── AntigravityTranscriptScanner.swift     # 今日全量会话与 Token 扫描器
    │   ├── KeychainService.swift                  # AES-256-GCM 硬件绑定凭证加密存储
    │   ├── HistoryStore.swift                     # 本地 JSON 持久化
    │   ├── NotificationService.swift              # 低额度系统通知提醒
    │   └── LaunchAtLoginService.swift             # 开机自启动
    ├── ViewModels/BalanceManager.swift            # 全局状态管理与定时轮询
    └── Views/                                     # 状态栏双行渲染、深浅双皮肤面板与设置界面
```

## 隐私与安全

- 所有网络请求仅直连对应 AI 平台官方接口或本机官方 CLI，无任何第三方中转或埋点统计。
- 凭证加密保存在本机 `~/Library/Application Support/AIBalance/credentials.enc`（文件权限 `0600`），不会上传或明文存储。

## License

[MIT](LICENSE)
