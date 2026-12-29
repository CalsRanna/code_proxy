# Code Proxy

<p align="center">
  <img src="asset/logo.png" alt="Code Proxy" width="128" />
</p>

<p align="center">
  面向 Claude Code、Claude Desktop、Athena、pi 与 Zed 的本地 Anthropic API 代理管理器。<br />
  多端点故障转移、模型映射、OpenAI 协议转换、用量与费用统计，一个桌面应用全部搞定。
</p>

<p align="center">
  <a href="https://github.com/CalsRanna/code_proxy/releases">Releases</a> ·
  <a href="LICENSE">MIT License</a> ·
  支持 macOS / Windows / Linux
</p>

---

## 这是什么

Code Proxy 在本机 `127.0.0.1` 上启动一个 HTTP 代理服务器，并自动把 Claude Code CLI、Claude Desktop、Athena、pi 与 Zed 的推理地址指向它。你只需要在应用里维护一组上游端点（官方 API、第三方中转、OpenAI 兼容网关等），代理会：

- 按优先级顺序转发请求，失败时自动重试并切换到下一个端点；
- 用断路器隔离持续故障的端点，超时后自动探测恢复；
- 把客户端请求的模型名映射为各端点实际使用的模型；
- 对 OpenAI Chat Completions / Responses 格式的端点做 Anthropic ↔ OpenAI 双向协议转换；
- 记录每次请求的状态、耗时、token 用量，并按 models.dev 的定价估算费用。

整个过程对 Claude Code / Claude Desktop 透明，客户端视角的模型名恒定，切换端点无需重新配置客户端。

## 功能特性

### 端点管理

- 新增、编辑、克隆、删除、启用/禁用端点；拖拽排序决定故障转移的优先级。
- 每个端点可单独配置：
  - **Base URL** 与 **认证令牌**
  - **认证方式**：保持客户端原样 / 强制 `x-api-key` / 强制 `Authorization: Bearer`
  - **API 协议格式**：Anthropic Messages（直接透传）/ OpenAI Chat Completions / OpenAI Responses
  - **模型映射**：Fable / Opus / Sonnet / Haiku 四个族的实际模型名
- 处于断路状态的端点会在卡片上标记，可一键手动恢复。

### 高可用转发

- **断路器**：同一端点跨请求累计连续失败，达到阈值后打开；等待恢复超时后进入半开探测，成功即恢复，失败重新打开。
- **重试与退避**：同端点重试采用上限递增的全抖动退避（1s → 32s），并遵守上游 `Retry-After`。
- **透明重试**：对「响应头尚未到达即连接关闭」的瞬时错误，在同端点最多重试两次，客户端完全无感。
- **故障转移**：断路器打开后立即切换下一个可用端点；4xx 直接透传不重试，5xx 与传输异常计入失败。
- **请求取消**：客户端断开时立即取消对应的上游请求，不产生无效日志或误计失败。
- **系统通知**：故障转移与端点恢复时发送桌面通知（可关闭）。

### 模型映射与发现

- 代理本地应答 `GET /v1/models`，返回全局默认模型配置中的模型 ID，Claude Code / Claude Desktop 通过网关模型发现取得后原样回传。
- 请求中的模型名若等于全局默认某族的 ID，则替换为当前端点该族配置的实际模型；端点未配置时原样透传，其他模型名不做推断。
- Claude Code 侧同时写入 `CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY=1`，并把 `ANTHROPIC_DEFAULT_FABLE_MODEL` / `ANTHROPIC_DEFAULT_OPUS_MODEL` / `ANTHROPIC_DEFAULT_SONNET_MODEL` / `ANTHROPIC_DEFAULT_HAIKU_MODEL` 设为全局默认模型中对应的真实模型 ID（不是旧哨兵值），让 CLI 内置别名（`opus` 等）也解析到代理入口 ID；保存默认模型后会同步更新。
- 全局默认模型存放在 `~/.code_proxy/default_model.yaml`，可在设置页编辑，也可直接修改文件。

### 协议转换

- OpenAI 格式端点收到 `POST /v1/messages` 时，自动重写路径到 `/v1/chat/completions` 或 `/v1/responses`，并转换请求体、响应体、SSE 流和错误体。
- 保留原始请求/响应到审计目录，方便对比转换前后的差异。

### 本地应答

以下请求由代理直接响应，不访问上游：

| 请求 | 行为 |
| --- | --- |
| `HEAD *` | 存活检查，有可用端点返回 200，否则 503 |
| `GET /v1/models` | 返回默认模型配置中的模型列表，附带上下文窗口大小 |
| `POST /v1/messages/count_tokens` | 本地按字符启发式估算 token 数 |
| Claude Desktop 的单 token 探测请求 | 本地返回固定响应 |

### 统计与日志

- **概览页**：消息数、总 token、活跃天数、缓存命中率；请求量折线图与热力图；按模型/日期的 token 柱状图；按 models.dev 定价估算的每日与累计费用。
- **请求页**：分页列表，按成功/失败筛选，响应时间列同时展示总用时与首字用时（如 `7.39s / 548ms`）；详情展示原始模型、映射模型、输入/输出/缓存 token、耗时、首字用时与错误信息。
- **审计日志**：每次请求的请求头（已脱敏）、请求体、响应体落盘到 `~/.code_proxy/audit/<日期>/<请求ID>/`，启动时按天自动清理；设置页提供「清理过期审计日志」手动触发入口，供应用长期驻留后台时随时清理。

### Claude 客户端集成

代理启动成功后自动写入客户端配置，并在写入失败时整体回滚：

- **Claude Code**：更新 `~/.claude/settings.json` 的 `env`，设置 `ANTHROPIC_BASE_URL`、`ANTHROPIC_AUTH_TOKEN`、`CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY` 以及超时、归属、实验特性等开关。
- **Claude Desktop**：若已安装，则启用 3P 部署模式，并在 `Claude-3p/configLibrary/` 写入名为「Code Proxy」的网关推理 Profile。

设置页「客户端」页集中展示 Base URL 与 API Key，并按 Claude Code、Claude Desktop、Athena、pi、Raycast Agent、Zed 分面板管理。每个客户端可单独开启或关闭：关闭后保留已写入的配置但不再更新，再次开启会立即同步；面板内提供「立即同步」。API 超时与默认模型归入「代理服务器」，其余客户端专属选项位于对应客户端面板内（客户端归属标识、实验性 API 特性、多代理协作、AI 提交署名、后台数据收集、Auto mode 服务端检查）。

在「设置 → 客户端 → Claude Code」中，关闭「自动注册 URL Handler」会在 `~/.claude/settings.json` 顶层写入 `"disableDeepLinkRegistration": "disable"`，阻止 Claude Code 自动注册 `claude-cli://` 链接，但不会删除已有的处理程序。重新开启会移除该字段。首次切换前，Code Proxy 会保留已有配置。

### Athena 集成

- 检测到 `~/.athena/` 后，代理启动成功时自动创建或更新 `~/.athena/providers/code-proxy.yaml`，首次创建的「Code Proxy」Provider 默认启用。
- 使用 Messages 协议、实际监听端口及本地认证令牌；展示名由模型 ID 派生（如 `Claude Opus 4.5`），请求模型名取自全局默认模型配置，本地模型 ID 按族固定，升级默认模型后会话引用保持有效。展示名每次同步都会重算，在 Athena 里手动改过的名称不会保留。
- 默认模型启用推理与图像识别能力（`reasoning: true`、`vision: true`），供 Athena 显示推理强度与图片输入；旧版生成的禁用标记在同步时自动纠正。实际支持的推理档位与图像能力由映射后的上游模型决定。
- 设置页保存默认模型时也同步正在运行的代理配置。用户的 Provider 名称、启停状态、自定义模型和其他字段按原值保留；同步使用 Athena 的跨进程文件锁与原子写入，新文件权限为 `0600`（Windows 沿用父目录 ACL）。
- 未使用 Athena 时跳过；同步失败保留原文件，不影响代理与 Claude 客户端启动，并按通知设置提示。Athena 当前没有自动监听配置变化，写入后重启 Athena 即可刷新模型列表。

### pi 集成

- 检测到 `~/.pi/agent/` 后，代理启动成功时自动创建或更新 `models.json` 中的 `code-proxy` Provider（`api: anthropic-messages`，使用实际监听端口与本地认证令牌），`$schema` 与其它 Provider 原样保留。
- 模型列表取自全局默认模型配置：ID 即 `/v1/models` 的入口 ID（切换端点仍由端点族映射决定），显示名由模型 ID 派生，上下文窗口来自 models.dev；推理与图像输入按开启写入，`maxTokens` 取保守值。
- `models.json` 会被 pi 严格校验，未定义字段会让整份文件失效，因此只写 pi 文档中定义的字段；令牌写在这个文件里，新文件权限为 `0600`（Windows 沿用父目录 ACL）。
- 端口、令牌或默认模型变化时才重写文件，内容未变时不动原文件。注意：重写会丢失用户手写的注释与排版（pi 支持 JSONC 注释，本应用按标准 JSON 重新输出）。
- 未使用 pi 时跳过；同步失败保留原文件，不影响代理与 Claude 客户端启动，并按通知设置提示。pi 重新读取 `models.json` 的时机是启动或打开 `/model`，写入后重启 pi 即可刷新模型列表。

### Raycast Agent 集成

- 检测到 `~/Library/Application Support/com.raycast.agents/harness.json`（macOS）后，代理启动成功时只更新其中 `settings.claudeApiKeyBaseUrl` 为 `http://127.0.0.1:<实际端口>`，其余字段原样保留；端口未变化时不重写文件。
- Raycast Agents 启动 Claude Code 时会注入自己的 `ANTHROPIC_BASE_URL` 与 `ANTHROPIC_API_KEY`，并传 `--setting-sources=`，不读取 `~/.claude/settings.json`，因此无法复用 Claude Code 配置。
- **API key 不由本应用写入**：Raycast Agents 把 key 存在受保护存储中（不在 harness.json），需要在 Raycast 设置里粘贴本地令牌一次（设置页「客户端」顶部的接入信息或 Raycast Agent 面板内可一键复制）。令牌持久化后重启不变，填一次长期有效。
- 若 Raycast Agents 正在运行并覆盖了 harness.json，端口变化后重启 Raycast Agents 再让其重新同步即可。

### Zed 集成

- 检测到 `~/.config/zed/settings.json` 所在目录（Windows 为 `%APPDATA%\Zed`）后，代理启动成功时自动创建或更新 `language_models.anthropic_compatible["Code Proxy"]`：`api_url` 为实际监听端口且不带 `/v1`（Zed 的 Anthropic 客户端自行拼接 `/v1/messages`），其余设置、其它 Provider 与 `language_models` 字段原样保留。
- 模型列表取自全局默认模型配置：ID 即 `/v1/models` 的入口 ID（切换端点仍由端点族映射决定），显示名由模型 ID 派生，上下文窗口来自 models.dev（未知时使用保守默认值），启用工具调用与图像输入，不主动发送 prompt caching 断点。
- **API key 不由本应用写入**：Zed 将 Key 存在系统钥匙串中，且禁止 `settings.json` 或 `custom_headers` 覆盖它管理的 `X-Api-Key`，需要在 Zed 的 LLM Providers 设置（`agent: open settings`）里粘贴本地令牌一次（设置页「客户端」顶部或 Zed 面板内可一键复制），或设置环境变量 `CODE_PROXY_API_KEY`。
- 端口或默认模型变化时才重写文件，内容未变化时不动原文件。注意：重写会丢失用户手写的注释与排版（Zed 的 `settings.json` 支持 JSONC 注释，本应用按标准 JSON 重新输出）。
- 未安装 Zed 时跳过；同步失败保留原文件，不影响代理与 Claude 客户端启动，并按通知设置提示。写入后 Zed 会重新加载配置。

### 桌面体验

- 启动后不显示主窗口，应用直接驻留系统托盘（macOS 不占 Dock）；代理在后台自动拉起。
- 点击托盘图标显示窗口，关闭窗口时重新回到托盘，托盘菜单可退出；macOS 支持 `Cmd+W` 隐藏窗口。
- 启动失败（端口被占用、模型配置损坏）时会自动显示窗口并弹出错误提示。
- 可选开机自启动。
- 首选端口被占用时自动向后扫描可用端口，并同步更新客户端配置。

## 安装

### 下载安装包

前往 [Releases](https://github.com/CalsRanna/code_proxy/releases) 下载对应平台的安装包：

| 平台 | 文件 |
| --- | --- |
| macOS | `CodeProxy-macOS.zip` |
| Windows | `CodeProxy-Windows.zip` |
| Linux | `CodeProxy-Linux.tar.gz` |

### Homebrew（macOS）

```bash
brew tap CalsRanna/tap
```

```bash
brew install --cask code-proxy
```

### Scoop（Windows）

```bash
scoop bucket add scoop-bucket https://github.com/CalsRanna/scoop-bucket
```

```bash
scoop install code-proxy
```

### Linux 运行依赖

Linux 构建依赖 GTK 3、SQLite 3、libayatana-appindicator3 与 libnotify，请确保系统已安装对应运行库。

## 快速开始

1. 启动 Code Proxy。代理默认监听 `127.0.0.1:9000`，端口被占用时自动顺延。
2. 在「端点」页点击「添加端点」，填写名称、Base URL、认证令牌，选择认证方式与协议格式，按需填写各模型族的映射。
3. 添加多个端点后拖拽排序，靠前的端点优先使用。
4. 打开 Claude Code 或 Claude Desktop 直接使用。客户端配置已由代理自动写入，无需手动设置环境变量。
5. 在「概览」与「请求」页查看用量、费用与请求明细。

> 代理启动时会生成一个以 `cp-` 开头的本地认证令牌，并写入 Claude Code / Claude Desktop 配置。所有进入代理的请求都必须携带该令牌，避免本机其他程序误用你的上游密钥。

## 配置文件与数据目录

| 路径 | 说明 |
| --- | --- |
| `~/.code_proxy/code_proxy.db` | SQLite 数据库，存放端点与请求日志 |
| `~/.code_proxy/default_model.yaml` | 全局默认模型配置，也是 `/v1/models` 的模型发现来源 |
| `~/.code_proxy/model_pricing.json` | 从 models.dev 拉取的模型定价缓存 |
| `~/.code_proxy/audit/<日期>/<请求ID>/` | 审计日志（请求/响应头与正文） |
| `~/.claude/settings.json` | Claude Code 配置，由代理维护 `env` 字段 |
| `~/.athena/providers/code-proxy.yaml` | Athena Provider 与默认模型列表（检测到 Athena 数据目录后自动同步） |
| `~/.pi/agent/models.json` | pi 的 Provider 与模型配置，仅维护 `code-proxy` 条目（检测到 pi 数据目录后自动同步） |
| `~/Library/Application Support/com.raycast.agents/harness.json` | Raycast Agents 配置，仅维护 `settings.claudeApiKeyBaseUrl`（检测到文件后自动同步） |
| `~/.config/zed/settings.json`（Windows 为 `%APPDATA%\Zed\settings.json`） | Zed 的自定义 Anthropic 兼容 Provider，仅维护 `language_models.anthropic_compatible["Code Proxy"]`（检测到 Zed 配置目录后自动同步） |
| `Claude-3p/configLibrary/` | Claude Desktop 3P 推理 Profile（按平台位于 Application Support / AppData / .config） |

`default_model.yaml` 示例：

```yaml
fable_model: claude-fable-5-1
opus_model: claude-opus-4-5-20251101
sonnet_model: claude-sonnet-4-5-20250929
haiku_model: claude-haiku-4-5-20251001
```

## 设置项说明

| 分组 | 设置项 | 默认值 |
| --- | --- | --- |
| 代理服务器 | 端点熔断阈值（连续失败次数） | 5 |
| 代理服务器 | 端点恢复超时（秒） | 60 |
| 代理服务器 | 审计日志保留天数 | 14 |
| 代理服务器 | 清理过期审计日志（手动触发） | — |
| 代理服务器 | 开机自启动 / 启用通知 | 关 / 开 |
| Claude | API 超时时间（毫秒） | 600000 |
| Claude | 客户端归属标识 / AI 提交署名 | 开 |
| Claude | 实验性 API 特性 / 后台数据收集 / 多代理协作 | 关 |
| Claude Code | 自动注册 URL Handler | 沿用已有配置，未设置时为开 |
| 模型定价 | 手动刷新 models.dev 定价 | 首次启动自动拉取 |

修改熔断相关设置后代理会自动重启；修改 API 超时需要手动重启代理生效。

## 从源码构建

环境要求：Flutter 3.47.8（stable），Dart SDK ≥ 3.13（`tray_manager` 0.8.x 起底层换用 nativeapi，需 Flutter 3.47 及以上）。

```bash
flutter pub get
```

```bash
dart run build_runner build --delete-conflicting-outputs
```

```bash
flutter run -d macos
```

将 `macos` 替换为 `windows` 或 `linux` 即可在其他桌面平台运行。发布构建使用 `flutter build <platform>`。

运行测试与静态分析：

```bash
flutter analyze && flutter test
```

## 项目结构

```
lib/
├── main.dart                  # 应用入口：初始化数据库、依赖注入、托盘、窗口
├── di.dart                    # get_it 依赖注册
├── database/                  # SQLite 封装与迁移脚本
├── model/                     # 端点、请求日志、默认模型、定价等实体
├── repository/                # 端点与请求日志的数据访问
├── service/
│   ├── proxy_server/          # 代理服务器核心
│   │   ├── routing/           # 路由会话、断路器、错误分类、退避策略
│   │   ├── converter/         # Anthropic ↔ OpenAI 请求/响应/SSE 转换
│   │   ├── response/          # 响应处理、SSE 扫描、token 提取、审计记录
│   │   └── transport/         # 出站 HTTP 客户端与请求取消
│   ├── claude_code_setting_service.dart      # 写入 ~/.claude/settings.json
│   ├── claude_desktop_setting_service.dart   # 写入 Claude Desktop 3P Profile
│   ├── proxy_server_controller.dart          # 代理生命周期、端口扫描、重启回滚
│   ├── model_pricing_service.dart            # models.dev 定价拉取与匹配
│   └── ...
├── view_model/                # signals 驱动的页面状态
├── page/                      # 概览 / 端点 / 请求 / 设置 四个页面
├── widget/, theme/, util/     # 通用组件、主题、托盘/窗口/通知等工具
└── router/                    # auto_route 路由配置
```

技术栈：Flutter + shadcn_ui、signals 状态管理、get_it 依赖注入、auto_route 路由、shelf 作为 HTTP 服务器、sqlite3 + laconic 持久化、syncfusion_flutter_charts 图表。

## 许可证

[MIT](LICENSE) © 2025 Cals Ranna
