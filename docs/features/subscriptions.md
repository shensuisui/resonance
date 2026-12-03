# 订阅与源执行超时（v2）

> 状态：已实现（2026-12-03）；单测 + 真机 e2e 通过
> 日期：2026-12-03
> 关联：源加载、HTTP 订阅展开、订阅更新、云同步、设置

## 1. 背景与现状

- 现役订阅库 `resonance_app/lib/subscription_library.dart` 只认单条 `RuleConfig`（顶层必须有 `source`），存 `settings['subscriptions']`（url/sourceId/alias/rule）。
- `load()` 只读列表、**不注册源** → 重启后订阅源消失，需手动点一次「检查全部更新」。
- 运行时「导入插件文件」入口的宿主 `pluginHostProvider` 恒为 null，按钮点了只会报「未接入」。
- 「用回响打开 .json」走备份导入，不认规则源 JSON。
- 源执行无整体超时，只有 Dio 的 connect/receive 各 15s（`packages/crawler/lib/src/http/http_client.dart`）。

## 2. 目标与边界

### 目标

1. 启动时源加载完整：订阅源离线重建，不依赖联网。
2. HTTP 链接展开源：支持单规则与规则组，自动识别。
3. 更新处理：检查（只发现）与应用（diff）分离，失败可回退。
4. 补齐已知缺口：订阅列表/删除/开关、同步后热重载、去插件导入死入口。

### 明确不做

- 不做 MusicFree 订阅组、`.js/.lx` 单插件订阅。
- 不做本地文件导入源；删除「导入插件文件」按钮与 `PluginHost`。
- 不迁移 `fm_music.db`；旧格式订阅条目直接丢弃。
- 不自动应用更新；定时/启动只检查。
- 不加订阅一级导航；不做 per-subscription 检查间隔。

## 3. 数据模型

### 3.1 订阅（用户意图，随备份/同步）

`settings['subscriptions']`，JSON 数组：

```json
[
  {
    "v": 2,
    "url": "https://example.com/rules.json",
    "type": "single | group",
    "alias": "示例源",
    "enabled": true,
    "hash": "<规范化内容 sha256>",
    "rules": [
      { "id": "demo", "rule": { "source": { "id": "demo", "name": "Demo" }, "search": {} } }
    ]
  }
]
```

- `rules[].id` 即 `RuleConfig.source.id`，作为 diff 主键。
- `enabled` 是**订阅级开关**（非源级）。
- 结构不符（缺 `v=2`、缺 `rules`、解析失败）的条目在 `load()` 时丢弃。
- 旧格式（url/sourceId/alias/rule）不兼容，直接丢弃。

### 3.2 运行态（不同步、不备份）

`settings['subscription_runtime']`，JSON 对象，按 url 索引：

```json
{
  "https://example.com/rules.json": {
    "lastCheckedAt": 1730000000000,
    "lastError": "HTTP 500",
    "hasUpdate": true,
    "pending": {
      "hash": "<新 hash>",
      "rules": [ { "id": "demo", "rule": {} } ]
    }
  }
}
```

该键**不加入** `PortableSettingsKeys`，因此不随同步/备份，避免跨设备噪音。

### 3.3 规范化 hash

对展开后的每条规则：

1. 以 `source.id` 升序排序；
2. 每条规则序列化为「键排序后的 JSON」；
3. 以 `\n` 拼接后取 sha256。

字段顺序、空白差异不影响结果；规则内容或集合变化才视为「有更新」。

### 3.4 源级启用状态

沿用 `settings['source_enabled_<id>']`（'1'/'0'），由 `SourceEnabledActions` 读写。订阅 diff 时：

- 新增源：默认启用；
- 已存在且规则变化：重建源，保留原开关；
- 已存在且规则未变：不动；
- 消失的源：注销并删除其 `source_enabled_<id>`。

## 4. 启动加载流程

1. 注册内置源（local_scan / local_custom / favorite）。
2. Debug 演示源（仅 Debug，HTTP 失败不阻塞）。
3. `assets/rules/*.json` → `RuleBasedMusicSource`。
4. `assets/plugins/*`（随包插件，目前为空）。
5. `initAll()`。
6. `SubscriptionLibrary.load()`：
   - 读 `subscriptions` v2 与 `subscription_runtime`；
   - 对 `enabled=true` 的条目，用 `rules` **离线**注册（不联网）；
   - 按 `source_enabled_<id>` 恢复源开关（缺省启用）；
   - `enabled=false` 的条目不注册。
7. 首帧后延迟约 3s：若检查间隔 ≠ 关闭，静默检查一次（只标更新，不弹窗）。

## 5. HTTP 链接展开

`add(url, alias)`：

1. URL 仅接受 http/https；15s 超时；2MB 上限；重定向 ≤5；固定 UA。
2. 内容识别：
   - 顶层对象且含 `source` → 单规则；
   - 顶层数组，或对象含 `rules` 为数组 → 规则组；
   - 其它 → 失败。
3. 逐条 `RuleConfig.fromJson` 校验；全部失败则整条失败；部分失败按「部分成功」处理（成功项注册）。
4. 注册源（`RuleBasedMusicSource`），新源默认启用。
5. 计算规范化 hash，写 v2 条目并持久化。

冲突：`source.id` 与已注册源相同 → 后注册覆盖，条目记 `conflictIds` 告警。

## 6. 检查与应用（状态机）

### 6.1 检查（只发现，不应用）

- 触发：手动「检查更新」、启动后一次（间隔 ≠ 关闭）、前台定时（间隔）、回前台补检。
- 对每条 `enabled=true` 的订阅：
  1. 拉取 URL；失败 → `lastError`，保留旧 `pending`；
  2. 解析并计算新 hash；
  3. 与条目 `hash` 比较：不同 → `hasUpdate=true` 且写 `pending{hash,rules}`；相同 → 清除待更新标记；
  4. 记录 `lastCheckedAt`。
- 网络：任意网络；静默失败。

### 6.2 应用（diff）

触发：条目「更新」或顶部「应用全部」。

- 跳过 `enabled=false`（pending 保留）。
- 以 `source.id` 做 diff：
  - 新增：注册，启用；
  - 变更：注销旧对象 + 注册新对象，保留旧开关；
  - 未变：不动；
  - 消失：注销 + 删除 `source_enabled_<id>`。
- 部分失败（规则解析失败）：成功项替换；失败项按旧 `sourceIds` **保留原源**，条目记「部分失败」。
- 成功后：更新 `rules`/`hash`，清 `pending` 与 `hasUpdate`。

## 7. 订阅级开关

- 关：
  - 注销该订阅全部源；
  - 跳过检查；
  - 保留条目、`rules`、`source_enabled_<id>`、pending。
- 开：
  - 用本地 `rules` 离线重注册；
  - 按保存的源级开关恢复；
  - 下一轮检查照常。

删除订阅：二次确认 → 注销全部源 → 移除条目 → 清理不再被任何源占用的 `source_enabled_<id>`。

## 8. 源执行超时

- 全局设置 `settings['source_timeout_s']`：预设 15/30/60/90/120s，默认 **30**，夹取 5–120。
- 作用对象：`SourceInfo.type` 为 `rule` / `plugin` 的**远程源**；本地源不套。
- 语义：每个操作（搜索/详情/播放地址/歌词/歌单）一个整体预算，超时抛 `TimeoutException`。
- 底层单请求跟随同值：
  - 规则源：`HttpClient` 的 connect/receive；
  - JS 插件：运行时 axios `timeout`；
  - 插件管理：`PluginManager` 的 `HttpClient`。
- 生效：修改后立即对已注册源生效（下一次操作读取新值）。
- 失败：记 `SourceLogBus` error；搜索返回空结果；详情/播放向 UI 抛错。
- 启动时从 settings 读取并写入 core 的全局运行时配置；同步拉回 settings 后同样刷新。

实现位置：

- `packages/core`：`SourceRuntimeConfig`（远程超时值 + 监听），`SourceManager` 对远程源操作统一 `Future.timeout`。
- `packages/crawler`：`HttpClient`、`RuleExecutor`、JS 运行时、`PluginManager` 读取同一配置。

## 9. UI

### 订阅页

- 添加区：URL + 可选备注名。
- 顶部操作：「检查更新」与「应用全部」。
- 列表每条：备注名/URL 摘要、类型标签、订阅开关、状态徽标（有更新/部分失败/检查失败）、上次检查时间、可展开查看其源、行内「更新」「删除」。
- 空状态；关闭的订阅置灰。

### 音乐源页

- 删除「导入插件文件」按钮与空状态里的同名按钮。
- 「管理订阅」入口在有更新时显示**纯红点**。

### 设置页

- 新增「音乐源」分组：源执行超时（15/30/60/90/120s）。
- 新增「订阅」分组：检查间隔（1h/6h/12h/24h/关闭，默认 6h）。

## 10. 同步 / 备份

- `settings['subscriptions']` 与新增的 `source_timeout_s`、检查间隔继续随设置同步/备份。
- `subscription_runtime` 不同步、不备份。
- 同步把 settings 拉回后：刷新 `SourceRuntimeConfig`，并热重载订阅（重新读 DB + diff 应用），不重启。
- 删除 `SyncWiring.assetPrefixes` 的 `subscriptions/`、`rules/`、`plugins/` 与备份「包含资产文件」开关，连带 `ShellBackupAssetSource`。

## 11. 清理

- 删除 `PluginHost` 接口、`pluginHostProvider`、音乐源页导入入口。
- 删除 `ShellBackupAssetSource`、`backupAssetSourceProvider` 及备份资产开关。
- `packages/ui`（v1，已废弃）的订阅库不删除，避免影响历史包。

## 12. 测试与验收

### 单测

- 内容识别：单规则 / 规则组 / 非法内容。
- 规范化 hash：字段顺序、空白、集合变化。
- diff 矩阵：新增 / 变更 / 未变 / 消失 / 部分失败。
- 订阅开关：注销、离线恢复、检查跳过。
- 旧格式丢弃；运行态不进入同步载荷。
- 超时：远程源超时触发、本地源不触发、单请求跟随。

### 真机 e2e（Flan）

1. 用当前代码重建并启动 App（不使用旧构建实例）。
2. 启动 demo_source，订阅其 `rule.json`。
3. 源出现在音乐源页，可搜索。
4. 重启 App：源仍在（离线重建）。
5. 修改服务端规则：检查更新 → 徽标/红点；应用 → 新规则生效。
6. 关闭订阅：源消失、搜索不再命中；重新打开：源恢复。
7. 删除订阅：源与 `source_enabled_` 键清理。

## 13. 迁移与兼容

- 订阅数据格式升级无迁移：旧条目读取时丢弃。
- 数据库结构不变（仍用 settings key-value）。
- 当前运行实例可能是改名前的旧构建（数据在 `fm_music.db`），验收前必须重建。

## 14. 验收记录（2026-12-03）

- core：169 passed（含 `source_runtime_config_test`、SourceManager 远程超时/本地不超时）。
- crawler：112 passed，2 skipped（真实网络用例按既有约定跳过）。
- uiv2：303 passed。
- resonance_app：26 passed（含 `subscription_library_test` 的真实 HTTP + 真实 DAO 全链路）。
- 真机（Windows debug 构建，Flan 驱动）：
  1. 订阅 demo_source 的 `rule.json` → 列表出现「1 条订阅 · 1 个源」；
  2. 杀掉 demo 服务后热重启 → 首页仍显示「已启用 4 个音乐源」，订阅卡片仍在（离线重建）；
  3. 修改服务端规则名后「检查更新」→ 出现「有更新」徽标与「应用全部（1）」；
  4. 「应用全部」→ 提示「已应用 1 条」，展开源显示新名字「演示曲库 v2」，徽标消失。
- 环境注意：worktree 下跑同步 e2e 需要 `.fvm/flutter_sdk` 可解析（本机临时建 junction）；Windows 构建前需确保工作区不是 Low Integrity，否则 VM service 建 DevFS 会失败。

## 15. 风险

- 单条订阅含大量规则时，首次展开与 diff 的耗时；检查/应用串行，避免打爆第三方。
- 订阅源与随包源 `source.id` 冲突时以覆盖 + 告警处理，用户需能看见告警。
- 同步热重载与本地正在进行的检查可能竞争，需串行化订阅库变更。
