# cc-switch 嵌入 Codex 代理调研

调研日期：2026-06-04

上游仓库：https://github.com/farion1231/cc-switch

本次源码下载位置：`/tmp/cc-switch-src`

源码快照：`dadefdee77aa5c2b3c3f8e123444e5b971474818`，commit 时间 `2026-06-04 23:11:23 +0800`，commit message `fix: disable auto-capitalize on Input component for macOS (#3626)`。

最新 release：`v3.16.1`，发布于 `2026-06-01T12:51:32Z`。GitHub release 资产是完整桌面应用包，包括 Windows MSI/Portable zip、macOS dmg/zip/tar.gz、Linux AppImage/deb/rpm 和 `latest.json`；没有发现单独发布的 headless 后端二进制或代理守护进程。

## 结论

`cc-switch` 的 Codex 代理能力可以复用，但当前 release 包不能按“下载后端二进制 -> 传入随机端口 -> HTTP/CLI 控制启动代理”的方式直接嵌入。原因如下：

- release 二进制是 Tauri 桌面应用，不是独立后端服务。
- 代理 HTTP 服务只暴露业务代理路由和 `/health`、`/status`，没有 HTTP 控制面来设置端口、添加 provider、选择当前 provider 或启动代理。
- 控制面是 Tauri `invoke` 命令，例如 `start_proxy_server`、`update_proxy_config`、`get_providers`、`add_provider`、`switch_provider`、`fetch_models_for_config`，外部宿主进程无法稳定调用。
- 没有 `--port`、`--headless`、`--start-proxy` 之类 CLI 参数。
- 启动时自动恢复代理只看 SQLite 中 `proxy_config.enabled = true` 的应用路由状态；仅设置全局 `proxy_enabled` 不会自动启动代理。
- 现有 `ProxyServer::start()` 不适合直接用端口 `0` 让系统分配随机端口，因为返回的 `ProxyServerInfo.port` 仍是配置里的 `0`，写入 Codex 配置时也无法得到真实端口。

工程上推荐两条路线：

1. 推荐：fork 或向上游提交一个 headless/CLI 后端目标，复用 `src-tauri/src/proxy`、`services/proxy.rs`、`database`、`provider` 逻辑，新增外部控制面。
2. 临时可用：把 release 桌面 app 当子进程启动，并预先写它的 SQLite 数据库，让它在启动恢复 Codex 路由。这条路依赖内部 schema，不稳定，而且会让 CC Switch 自己接管 Codex 配置，不完全符合“宿主应用自行修改 Codex 配置”的设想。

如果目标是产品内稳定嵌入，仅支持 Codex，建议维护一个 `cc-switch-proxy` headless binary，而不是直接驱动 Tauri 桌面 app。

## 相关源码入口

代理服务：

- `src-tauri/src/proxy/server.rs`
  - `ProxyServer::start()` 创建 Axum/Hyper HTTP/1.1 服务。
  - 路由包括 `/health`、`/status`、Codex `/v1/chat/completions`、`/v1/responses`、`/v1/responses/compact`。
  - 监听地址来自 `ProxyConfig.listen_address` 和 `ProxyConfig.listen_port`。

- `src-tauri/src/services/proxy.rs`
  - `ProxyService::start()` 启动代理服务。
  - `ProxyService::set_takeover_for_app("codex", true)` 会启动代理、备份 Codex live 配置、写入代理 base_url、把 `proxy_config.enabled` 置为 true。
  - `build_proxy_urls()` 写给 Codex 的地址是 `http://<host>:<port>/v1`。
  - `apply_codex_proxy_toml_config_for_provider()` 会强制 Codex 本地客户端继续使用 `wire_api = "responses"`，真实上游是否走 Chat Completions 由 provider 配置决定。

- `src-tauri/src/proxy/handlers.rs`
  - `handle_chat_completions()` 处理 Codex Chat Completions 路径。
  - `handle_responses()` 和 `handle_responses_compact()` 处理 Codex Responses 路径。
  - 如果当前 Codex provider 需要 Chat Completions，上游响应会通过 `transform_codex_chat` 转回 Responses。

- `src-tauri/src/proxy/providers/codex.rs`
  - `codex_provider_uses_chat_completions()` 根据 `provider.meta.apiFormat`、`settings_config.apiFormat`、`settings_config.api_format` 或 TOML `wire_api` 判断是否走 Chat Completions。
  - `CodexAdapter` 从 provider 的 `auth.OPENAI_API_KEY`、`config.experimental_bearer_token`、`apiKey` 等位置提取真实上游 API key。
  - `CodexAdapter::build_url()` 会根据上游 `base_url` 拼接 `/v1/responses` 或 `/v1/chat/completions`。

Tauri 控制命令：

- `src-tauri/src/commands/proxy.rs`
  - `start_proxy_server`
  - `stop_proxy_server`
  - `get_proxy_status`
  - `get_proxy_config`
  - `update_proxy_config`
  - `get_proxy_config_for_app`
  - `update_proxy_config_for_app`
  - `set_proxy_takeover_for_app`

- `src-tauri/src/commands/provider.rs`
  - `get_providers(app)`
  - `get_current_provider(app)`
  - `add_provider(app, provider, addToLive)`
  - `update_provider(app, provider, originalId)`
  - `delete_provider(app, id)`
  - `switch_provider(app, id)`

- `src-tauri/src/commands/model_fetch.rs`
  - `fetch_models_for_config(baseUrl, apiKey, isFullUrl, modelsUrl)`，通过 OpenAI 兼容 `GET /v1/models` 拉模型列表。

Codex live 配置：

- `src-tauri/src/codex_config.rs`
  - Codex 配置目录默认是 `~/.codex`。
  - `auth.json` 路径是 `~/.codex/auth.json`。
  - `config.toml` 路径是 `~/.codex/config.toml`。
  - 模型目录文件名是 `cc-switch-model-catalog.json`。

数据目录：

- `src-tauri/src/config.rs`
  - CC Switch 默认配置目录是 `~/.cc-switch`。
  - SQLite 数据库是 `~/.cc-switch/cc-switch.db`。
  - 只有测试/调试路径支持 `CC_SWITCH_TEST_HOME` 覆盖 home，不建议产品依赖。

## Codex 代理工作方式

Codex 客户端应访问：

```text
http://127.0.0.1:<proxy-port>/v1/responses
http://127.0.0.1:<proxy-port>/v1/responses/compact
http://127.0.0.1:<proxy-port>/v1/chat/completions
```

正常路由流程：

1. Codex CLI/插件读取 `~/.codex/config.toml`，把请求发给 `base_url = "http://127.0.0.1:<port>/v1"`。
2. CC Switch 代理根据请求路径识别为 `codex` app。
3. `ProviderRouter` 读取当前 `codex` provider 或故障转移队列。
4. `CodexAdapter` 从 provider 中提取真实上游 base_url 和 API key。
5. 如果 provider 是 Responses 兼容上游，代理透传 `/responses`。
6. 如果 provider 是 Chat Completions 上游，代理把 Codex Responses 请求转为 Chat Completions，再把 Chat 响应恢复为 Codex Responses。

外部宿主若自行写 Codex 配置，最小 live 配置形态可以是：

```toml
model_provider = "custom"
model = "<display-or-upstream-model>"
model_reasoning_effort = "high"
disable_response_storage = true

[model_providers.custom]
name = "CC Switch"
base_url = "http://127.0.0.1:<proxy-port>/v1"
wire_api = "responses"
requires_openai_auth = true
```

`auth.json` 至少需要让 Codex 客户端认为有可用 key。CC Switch 接管时使用占位符：

```json
{
  "OPENAI_API_KEY": "PROXY_MANAGED"
}
```

真实上游 API key 不应写入 Codex live 文件，而应保存在 CC Switch provider 的 `settings_config` 中，由代理转发时注入。

## Provider 数据模型

后端 provider 结构在 `src-tauri/src/provider.rs`：

```json
{
  "id": "deepseek",
  "name": "DeepSeek",
  "settingsConfig": {
    "auth": {
      "OPENAI_API_KEY": "<real-upstream-key>"
    },
    "config": "model_provider = \"custom\"\nmodel = \"deepseek-v4-flash\"\n...\n[model_providers.custom]\nbase_url = \"https://api.deepseek.com\"\nwire_api = \"chat\"\nrequires_openai_auth = true",
    "modelCatalog": {
      "models": [
        {
          "model": "deepseek-v4-flash",
          "displayName": "DeepSeek V4 Flash",
          "contextWindow": 128000
        }
      ]
    }
  },
  "category": "third_party",
  "meta": {
    "apiFormat": "openai_chat",
    "codexChatReasoning": {
      "supportsThinking": true,
      "supportsEffort": true,
      "thinkingParam": "thinking",
      "effortParam": "reasoning_effort",
      "effortValueMode": "deepseek",
      "outputFormat": "reasoning_content"
    }
  }
}
```

关键字段：

- `settingsConfig.auth.OPENAI_API_KEY`：真实上游 API key。
- `settingsConfig.config`：Codex TOML 字符串，用于提取上游 `base_url`、`model`、`wire_api`。
- `settingsConfig.modelCatalog.models`：写给 Codex 的模型目录来源。
- `meta.apiFormat` 或 `settingsConfig.apiFormat`：`openai_responses` 或 `openai_chat`。
- `meta.codexChatReasoning`：Chat Completions 上游的 reasoning 参数适配。

## 支持的 provider 与模型列表来源

现有代码里有三类“列表”：

1. 已配置 provider 列表：后端 SQLite `providers` 表，通过 Tauri 命令 `get_providers("codex")` 返回。
2. 预设 provider 列表：前端静态文件 `src/config/codexProviderPresets.ts`，不是后端公开 API。
3. 可用模型列表：通过 `fetch_models_for_config` 调真实上游 `GET /v1/models` 动态获取；部分预设还带静态 `modelCatalog`。

因此宿主应用要实现“列表支持的模型提供商、列表支持的模型名称”有三种选择：

- 最稳妥：在宿主应用里维护一份从 `src/config/codexProviderPresets.ts` 提取出的 JSON，跟随上游版本更新。
- 运行时动态：用户填写 base URL/API key 后调用等价的 `GET /v1/models` 逻辑，获取真实上游模型。
- 若采用 headless fork：把 `codexProviderPresets.ts` 转为 Rust/JSON 资源，新增 `GET /codex/presets` 和 `POST /codex/models/fetch` 控制 API。

当前 `codexProviderPresets.ts` 中的 Codex provider 预设名称包括：

```text
OpenAI Official
Shengsuanyun
PatewayAI
火山Agentplan
BytePlus
DouBaoSeed
Azure OpenAI
DeepSeek
Zhipu GLM
Zhipu GLM en
Baidu Qianfan Coding Plan
Bailian
Kimi
StepFun
StepFun en
ModelScope
Longcat
MiniMax
MiniMax en
BaiLing
Xiaomi MiMo
Xiaomi MiMo Token Plan (China)
SiliconFlow
SiliconFlow en
Novita AI
Nvidia
AiHubMix
CherryIN
DMXAPI
PackyCode
APIKEY.FUN
APINebula
AtlasCloud
SudoCode
ClaudeCN
RunAPI
RelaxyCode
Cubence
AIGoCode
RightCode
AICodeMirror
CrazyRouter
SSSAiCode
Compshare
Compshare Coding Plan
Micu
CTok.ai
E-FlowCode
LemonData
PIPELLM
OpenRouter
TheRouter
```

静态 `modelCatalog` 中明确出现的模型包括：

```text
ark-code-latest
doubao-seed-2-0-code-preview-latest
deepseek-v4-flash
deepseek-v4-pro
glm-5.1
qianfan-code-latest
qwen3-coder-plus
qwen3-max
kimi-k2.6
step-3.5-flash-2603
step-3.5-flash
ZhipuAI/GLM-5.1
LongCat-Flash-Chat
MiniMax-M2.7
Ling-2.5-1T
mimo-v2.5-pro
Pro/MiniMaxAI/MiniMax-M2.7
MiniMaxAI/MiniMax-M2.7
zai-org/glm-5.1
moonshotai/kimi-k2.5
```

还有很多 preset 通过 `generateThirdPartyConfig(..., modelName = "gpt-5.5")` 或手写 TOML 使用 `gpt-5.5`、`openai/gpt-5.5`、`gpt-5.3-codex` 等模型；实际可用模型应以 provider 的模型列表 API 或用户配置为准。

## 端口与启动控制

当前代码不支持从命令行指定端口。端口存在 SQLite `proxy_config.listen_port`，默认 `15721`。

注意随机端口：

- `ProxyServer::start()` 用 `TcpListener::bind(addr)` 绑定配置端口。
- 如果配置端口是 `0`，操作系统会分配真实端口。
- 但 `ProxyServerInfo.port` 返回的是 `self.config.listen_port`，不是 `listener.local_addr().port()`。
- `http_client::set_proxy_port(self.config.listen_port)` 同样会拿到 `0`。

所以现版本不能直接传 `0` 获得随机端口。宿主应用需要：

1. 自己先选择一个空闲端口，再写入 CC Switch 配置。
2. 启动失败时捕获端口占用，重新选择端口并重试。
3. 或在 fork 中修改 `ProxyServer::start()`，绑定后读取 `listener.local_addr()` 并用真实端口更新状态和返回值。

## 直接使用 release 桌面 app 的可行性

可以做到，但不建议作为长期方案。

临时方案：

1. 下载平台对应 release 资产。
2. 第一次启动或自行初始化 `~/.cc-switch/cc-switch.db`。
3. 写入 `providers` 表中的 `codex` provider，包含真实上游 key/base_url/model/apiFormat。
4. 写入 current provider。
5. 更新 `proxy_config`：
   - 全局监听地址和端口写到三行配置中。
   - `app_type = 'codex'` 的 `enabled = 1`。
   - `claude`、`gemini` 的 `enabled = 0`。
6. 启动 CC Switch 桌面 app。
7. 启动时 `restore_proxy_state_on_startup()` 会对 `codex` 调 `set_takeover_for_app("codex", true)`，从而启动代理并写 Codex live 配置。
8. 宿主应用轮询 `http://127.0.0.1:<port>/health` 等待代理上线。

风险：

- 这是直接操作内部 SQLite schema，上游升级可能破坏。
- CC Switch 会自行备份/恢复/改写 `~/.codex`，宿主应用不再完全掌控 Codex 配置。
- Tauri 单实例逻辑可能把第二次启动转为激活已有窗口，而不是启动一个独立代理进程。
- 桌面 app 有托盘、窗口、updater、WebView 依赖，不是纯后端。
- 应用退出清理会恢复 live 配置并保留代理状态，下次启动再自动恢复。

这条路线适合内部验证，不适合作为面向用户的嵌入式 SDK/后端。

## 推荐的 headless 改造

新增一个独立二进制，例如 `cc-switch-proxy`，只包含 Codex 代理能力：

```text
cc-switch-proxy start \
  --app codex \
  --listen 127.0.0.1:0 \
  --provider provider.json \
  --no-live-takeover \
  --print-json
```

启动后 stdout 输出：

```json
{
  "address": "127.0.0.1",
  "port": 49152,
  "baseUrl": "http://127.0.0.1:49152/v1",
  "healthUrl": "http://127.0.0.1:49152/health"
}
```

建议新增的控制 API：

```text
GET  /health
GET  /status
POST /admin/proxy/start
POST /admin/proxy/stop
POST /admin/codex/provider
GET  /admin/codex/providers
PUT  /admin/codex/current-provider
GET  /admin/codex/presets
POST /admin/codex/models/fetch
```

最小代码改造点：

- 把 `ProxyServer::start()` 改为使用 `listener.local_addr()` 返回真实端口，支持 `listen_port = 0`。
- 把 `ProxyService` 与 Tauri `AppHandle` 解耦，headless 模式下事件发射变为 no-op。
- 将 `src/config/codexProviderPresets.ts` 生成 JSON 资源，供后端/宿主应用读取。
- 将 `fetch_models_for_config` 暴露为 HTTP/CLI 控制能力。
- 增加 `--no-live-takeover`，让宿主应用自己写 Codex 配置；代理只负责转发和协议转换。
- 增加 `--app-config-dir`，不要依赖 `~/.cc-switch` 或 Tauri Store。

## 宿主应用推荐流程

在有 headless 二进制后，宿主应用流程应为：

1. 下载并校验 release 资产。
2. 选择空闲端口，或让 headless 绑定 `127.0.0.1:0` 后返回真实端口。
3. 写入 provider JSON，真实 API key 只交给代理，不写入 Codex live 文件。
4. 启动代理子进程。
5. 轮询 `/health`，再读取 `/status` 确认运行。
6. 备份用户 `~/.codex/auth.json` 和 `~/.codex/config.toml`。
7. 写入 Codex `base_url = "http://127.0.0.1:<port>/v1"`、`wire_api = "responses"` 和占位 key。
8. 启动 Codex。
9. 退出时停止代理并恢复 Codex 配置。

## 当前 release 下的最小 POC

如果必须不改源码、只用现有 release，可做 POC：

1. 下载安装 CC Switch `v3.16.1`。
2. 启动一次，让它创建 `~/.cc-switch/cc-switch.db`。
3. 用 UI 添加一个 Codex provider 并配置模型。
4. 用 UI 开启本地路由中的 Codex 路由。
5. 记录 `~/.cc-switch/cc-switch.db` 中 `providers`、`proxy_config`、`settings` 的变化。
6. 宿主应用后续复用这些内部写法，启动 CC Switch 后轮询 `/health`。

这个 POC 能证明代理能力，但不能证明这是稳定嵌入方式。

## 风险与边界

- 上游 README/release 明确把 CC Switch 定位为桌面应用，不是 SDK。
- 当前协议转换逻辑集中在 Rust 后端，可以复用；配置 UI 和预设列表多在前端 TS，不能直接从 release 后端查询。
- 若使用第三方 API 代理 Codex，请遵守对应供应商和 OpenAI/Codex 的服务条款。
- 不应把用户真实 provider API key 写入 Codex `auth.json`；只应写代理占位 key。
- 直接操作 `~/.cc-switch/cc-switch.db` 属于内部耦合，需锁定上游版本和 schema。

## 建议

不要把现有 release 桌面 app 作为生产级嵌入后端。建议基于上游源码维护一个很小的 Codex-only headless fork，复用代理转换核心，并新增稳定 CLI/HTTP 控制面。待 headless 二进制具备后，再按“下载 release 二进制 -> 随机端口启动 -> 宿主改 Codex 配置”的方式嵌入。

