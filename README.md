# CodexBar Mobile — AI 额度查询工具（HarmonyOS ArkTS）

> 「May your tokens never run out.」—— 在鸿蒙手机上随时查看每个 AI 服务商的用量、额度与重置倒计时。

本项目是 [CodexBar](https://github.com/steipete/CodexBar)（macOS 菜单栏应用，Swift，追踪约 75 家 AI 服务商限额）向 **HarmonyOS ArkTS 移动端** 的迁移版本，并借助 **ArkUI-X**（`.arkui-x/`，`crossplatform: true`，platforms: `android` / `ios`）面向 **鸿蒙手机、Android、iOS** 三个平台。

- SDK：`targetSdkVersion 26.0.0`（HarmonyOS 7.0）、`compatibleSdkVersion 6.1.1(24)`（见 `build-profile.json5`）
- 入口：`entry` 模块 · `EntryAbility` · `pages/Index`

## 功能

> **两条凭证线并存，按需选用**：既支持 API Key / 访问令牌 / AK-SK 签名直连，也支持网页 Cookie（如 claude.ai `sessionKey`）与应用内「网页登录」OAuth（Codex PKCE 授权 + refresh token 静默续期）。每个服务商的查询与展示逻辑均逐一对照 macOS 版 Swift 源码迁移；同一家服务商可二选一填写凭证（例如 Codex 既可粘贴 PAT，也可网页登录；ClawRouter / OpenCode Go 既能填会话 Cookie，也能填 API Key）。

- **仪表盘**：服务商卡片列表，用量进度条（会话 / 每周 / 每月窗口）、重置倒计时（秒级刷新）、余额展示、下拉刷新与一键全量刷新；列表将已配置凭证的服务商排在前面（已启用优先，组内保持注册表顺序）。窗口名优先取服务商自定义标签，其余由元数据表统一补齐（对照源工程 `ProviderMetadata` 的 `sessionLabel`/`weeklyLabel`/`opusLabel`，如 Codex 的 Session / Weekly、Claude 的 Session / Weekly / Sonnet、Copilot 的 Premium / Chat、Kimi 编码版的 7-day usage / 5-hour usage）。
- **动效**：首页列表进场时卡片逐个淡入上浮（45ms 交错），级联只揭示初始视口、**滚动时新进视口的卡片继续渐入**（上滑回看不重播）；全部页面配路由过渡——二级页从右侧滑入、首页/被覆盖页向左轻移做视差（320ms Friction 曲线）；用量条与百分比数字做数值过渡（480ms，`percentMemory` 按服务商+窗口记住上次数值，跨 ForEach 重建从记忆值平滑过渡而不是每次从 0 重扫）；统计页柱形图进场从基线长出、换服务商/指标/区间时重播；详情页 Canvas 图表用帧定时器做同款 reveal（柱体长出 / 折线扫出）。
- **隐私政策**：上架 AGC 用的隐私政策页在 [`docs/privacy.html`](docs/privacy.html)（GitHub Pages 开启 main 分支 `/docs` 目录后即为 <https://sternelee.github.io/codexbar/privacy.html>）；内容与实现一致——不收集不上传、凭证仅存本机、刷新直连服务商接口。**上架流程**（发布证书 / Profile 申请、`.app` 打包、代理提醒权益、AGC 提审与灰度）见 [`docs/appgallery-release.md`](docs/appgallery-release.md)。
- **详情页**：全部用量窗口、余额、账号身份、明细分组、错误原因、单服务商刷新；支持 Credits 的服务商（Codex / OpenRouter 等 7 家）在费用卡不可见时按源工程 `creditsHint` 给出提示行；未配置或凭证失效时可在页内直接配置，保存后立即清除旧的失败提示并以新凭证重新查询。这一页踩过两个 ArkUI 的坑，都已在代码里注明：（1）**状态不更新**——`ProviderState` 是普通类，页面对 `s.snapshot` / `s.setting` / `s.loading` 的读取不会被登记成依赖，写在 `ListItem` 里的内容在 store 变更后不会重建，表现就是「刚保存完凭证仍显示凭证无效或已过期，必须退出重进页面才更新」；现在整块 body 交给 `ForEach` 渲染、`key` 里带上 store 版本（每次状态变更 +1）与编辑/加载态，版本一变整棵重建。（2）**凭证被截断**——本页有每秒重渲染的倒计时定时器，`TextInput` 的 `text` 参数会被框架回写到输入框，粘贴长凭证时可能只提交一部分；输入框现在**不把 `text` 绑到 @State**（内容只由输入框自身持有）且**填写期间定时器整页冻结**，保存时按落盘结果重读凭证再强制重查，保证与之后 `refreshAll` / 冷启动读到的一致。
- **提醒设置**（详情页）：逐服务商开启额度提醒——任一窗口用量达到阈值（50–95%，默认 90%）提示"额度即将用尽"；窗口重置前 5/15/30/60 分钟提示"额度即将恢复"。同一窗口同一周期只提醒一条（去重键随重置时间轮换）。"即将恢复"优先走**系统代理提醒**（`@ohos.reminderAgentManager` 日历型，权限 `ohos.permission.PUBLISH_AGENT_REMINDER`）：刷新成功即按最近重置点提前注册，应用退出后台/被杀后由系统到点代发通知，注册成功即抑制进程内同周期提醒避免双份；代理提醒不可用（跨端无实现/系统管控/未授权）时自动降级为进程内轮询提醒（30 秒周期，仅在应用存活期间有效），失败按调度标识记名、用户重新保存配置时重试。点击通知可跳回应用（HarmonyOS 经 wantAgent 拉起 EntryAbility，Android/iOS 无该模块时走系统默认行为）。
- **用量统计**（仪表盘 📊 进入，对标 macOS CostHistoryChartMenuView）：**Select 下拉选择器**切换服务商（默认选中第一个有历史数据的，路由指定的优先），按服务商的每日柱形图——「用量增量（百分点）」与「消费（余额降幅估算）」双指标、近7天/近30天范围切换；峰值日黄色帽、[0, 中点, 最大] 刻度、首末日期轴；今日/近7天/近30天合计。数据为本地刷新采样估算（每日最后样本，保留 62 天），与源工程扫描 CLI 会话的精确统计存在差异。
- **桌面组件**（对标 macOS WidgetExtension）：HarmonyOS 服务卡片与 **Android 原生 AppWidget** 各两枚——2x2 速览与 2x4 列表，显示用量条 + 重置倒计时，点击进应用，配色随系统深浅色切换。**显示哪几家可在设置页挑选**（点选顺序即卡片上的顺序；鸿蒙两张卡片都是 Swiper 轮播、一页一家、全部渲染不截断，安卓组件按自身高度自适应行数、最多 8 行；未挑选时自动按用量排序），改完即时重渲染；候选列表与数据行均已接入源工程的 `widgetSelectable` 开关（Doubao / xAI / Perplexity / Moonshot 等 44 家余额型/花费型服务商不出现在卡片，旧版已挑选的会在进设置页时一次性剔除）。卡片每行显示的是 **hero 泳道**（对照源工程 `WidgetTilePlan`）：「主 + 绑定泳道」里剩余最少的一条当大号数字——Claude 周窗 96% 比会话窗 20% 更紧时卡片直接显示 96% 并标注 `Weekly`（鸿蒙卡片缀在倒计时行，安卓组件同款拼接），hero 为主泳道时沿用绑定投影不额外标注。无配额泳道但快照成功的服务商走**余额回退**（对照 `WidgetFallbackHero` + `WidgetBalanceFormatter.providerBalance`）：DeepSeek 显示余额、未设支出上限的 OpenRouter 优先显示 `balanceText` 余额，灰阶进度条 + `Balance` 标注，不再从卡片上整条消失；既无泳道又无余额数字的才跳过。安卓组件的选择器预览图随深浅色各一张。应用每次刷新成功即落盘摘要数据：鸿蒙经 Form Kit 即时推送已添加卡片，安卓侧由组件进程内的 FileObserver 监听摘要文件变化后重渲染，两端均有 30 分钟定时更新兜底。
- **多账号**（全部服务商）：设置卡片「账号」条——点 chip 切换激活账号（立即刷新）、「＋」添加、长按弹出重命名/删除菜单（内联输入行改名，删除带确认框）；详情页显示当前激活账号名。Claude / Codex 的「＋」直接进入网页登录流程，其他服务商建空账号、填凭证保存即生效。同凭证自动去重（并补齐 refresh token / 额外字段），删除激活账号时自动转移到第一个剩余账号；凭证解析顺序为激活账号 → 旧单凭证键（完全向后兼容）。
- **应用内网页登录**（Claude / Codex / DeepSeek）：设置页或详情页点「网页登录」进入内嵌网页——Claude 自动从登录会话中捕获 `sessionKey`，DeepSeek 从 `platform.deepseek.com` 的 `localStorage.userToken` 捕获平台会话（与 macOS 读浏览器数据同一个键，所以用户只需填 API Key），Codex 走 PKCE 授权（本地回调解析 + JWT 提取账号 ID）；刷新返回 401/403 时用保存的 refresh token 静默续期并重试一次，无需重新登录。
- **额外配置字段**（`extraConfig`）：需要 3 个以上输入的服务商在设置页/详情页动态渲染字段——Azure OpenAI 的 Endpoint / Deployment / API 版本、Bedrock 的 Region / Session Token / 预算、v0 的 Scope、Copilot 的 Enterprise 域名。
- **设置页**：逐服务商开关 + 凭证录入（含额外字段）、「展示可选用量明细」开关、「桌面组件显示」挑选（点选服务商 = 上卡片，带序号；一键恢复自动），凭证仅存本机（`@ohos.data.preferences`），刷新时直连服务商接口。
- **中英文切换**：设置页顶部「显示语言」行（中文 / English）即点即切，全应用文案随之切换——界面框架用 `L(zh, en)` 内联双语，服务商/模型层（`providers/` + `Models` 的明细行标签、错误原因、authHint、窗口名）用 `LT(zh)` 集中查表翻译（`I18n.ets` 的 342 条词典，未收录自动回退中文），时间单位（`3小时15分` / `3h 15m`）、错误提示、提醒通知与桌面卡片一并覆盖；选择持久化（`app_lang`），默认中文。依赖中文串的运行时判定（如 zai 窗口识别 `title === '5 小时窗口'`、凭证失效检测）两侧同语言包裹，两种语言下行为一致。
- **明亮 / 暗色自适配**：配色全部走资源引用，`resources/base/element/color.json`（明亮）与 `resources/dark/element/color.json`（暗色）各一套，跟随系统深浅色即时切换，无需手工监听；启动窗口背景、服务卡片、明细图表与品牌图标衬底一并适配（卡片数据只能传 JSON，所以传的是用量「等级」而不是色值）。

## 支持的服务商（82 家）

| 服务商                           | 方式                               | 凭证                                                                                                 | 展示内容                                                                                                                                                                                                                                                        |
| -------------------------------- | ---------------------------------- | ---------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Claude                           | Web 会话 / 网页登录                | claude.ai `sessionKey`（设置页「网页登录」自动捕获）                                                 | 5 小时/每周 会话窗口 + 订阅计划                                                                                                                                                                                                                                 |
| Codex (ChatGPT)                  | 网页登录 OAuth + PAT               | PKCE 授权（refresh token 自动续期）或 OpenAI PAT                                                     | 主/次窗口 + 模型附加限制 + 账号/套餐                                                                                                                                                                                                                            |
| Cursor                           | 网页会话 / Admin API Key           | cursor.com `WorkosCursorSessionToken`（可整段 Cookie），或官方 Admin API Key（`crsr_…`）             | Total / Cursor(Auto+Composer) / Third Party 三窗口 + Grok Bot 附加窗 + 计划内用量与按量花费；API Key 路径出团队目录/月度花费/预算与近 30 天请求量图                                                                                                             |
| v0                               | API Key                            | v0 Platform API Key（可选 Scope）                                                                    | 计费窗口 + 速率限制窗口 + 按量余额                                                                                                                                                                                                                              |
| Amp                              | Access Token                       | `AMP_API_KEY`                                                                                        | Agent / Orb 用量窗口 + Amp Free 免费额度 + Individual/Workspace 余额                                                                                                                                                                                            |
| Azure OpenAI                     | API Key                            | API Key + Endpoint + Deployment（+ API 版本）                                                        | 部署/模型校验结果、端点与版本明细                                                                                                                                                                                                                               |
| Ollama                           | API Key                            | ollama.com API Key                                                                                   | 云端模型目录数量、Key 有效性校验                                                                                                                                                                                                                                |
| Copilot                          | GitHub Token                       | GitHub PAT（需 copilot 读权限）                                                                      | Premium / Chat 配额窗口 + Credits 计数 + 订阅计划                                                                                                                                                                                                               |
| OpenAI Platform                  | API Key                            | `sk-…`                                                                                               | 额度使用率 + 剩余/已用                                                                                                                                                                                                                                          |
| Anthropic 控制台                 | Admin API Key                      | `sk-ant-admin…`                                                                                      | 本月 token 用量（输入/输出/缓存）                                                                                                                                                                                                                               |
| OpenRouter                       | API Key                            | `sk-or-v1-…`                                                                                         | 额度使用率 + 剩余额度                                                                                                                                                                                                                                           |
| DeepSeek                         | API Key（平台会话自动获取）        | 只需 `sk-…`；用量明细的平台会话由详情页「网页登录」自动抓取（对照 macOS 自动读浏览器，无需手填令牌） | 余额（首页只显 `¥X.XX`，详情页说明行才是 macOS 原句 `(Paid: … / Granted: …)`）+ `Usage`（Today / Last 30 days 或 This month / Requests / API keys / Top model + 每日 token 图）与 `Spend`（各模型花费 + 每日花费图）；by-key 失败自动回退月度账户数据           |
| Kimi (Moonshot)                  | API Key                            | `sk-…`                                                                                               | 可用余额（现金/代金券）                                                                                                                                                                                                                                         |
| SiliconFlow 硅基流动             | API Key                            | `sk-…`                                                                                               | 总余额（充值/赠送）；国内站 `api.siliconflow.cn` 优先，失败回退国际站 `api.siliconflow.com`；国内站 `/v1/user/info` 已于 2026-08-14 被官方停用（HTTP 410 / code 20092，替代 API 未发布），410 转译为「接口停用、不代表 Key 无效」提示（对照 QuotaTray #50/#53） |
| Kimi 编码版 (kimi.com / kimi.ai) | 访问令牌 / API Key                 | kimi.com authToken 或 Kimi Code API Key（sk-…）                                                      | 编码额度 5 小时/每周/月度 窗口 + 计划名（intl 自动降级）                                                                                                                                                                                                        |
| Manus                            | 会话令牌                           | manus.im 会话 token                                                                                  | 用量窗口 + 额度构成                                                                                                                                                                                                                                             |
| Perplexity                       | Web 会话                           | perplexity.ai 会话 Cookie                                                                            | 余额与用量窗口                                                                                                                                                                                                                                                  |
| MiMo (小米)                      | Web 会话                           | platform.xiaomimimo.com 会话 Cookie                                                                  | 配额窗口 + 明细                                                                                                                                                                                                                                                 |
| Mistral                          | Web 会话                           | admin.mistral.ai 会话 Cookie                                                                         | 余额明细                                                                                                                                                                                                                                                        |
| T3 Chat                          | Web 会话                           | t3.chat 会话 Cookie                                                                                  | 4 小时/月度 用量窗口 + 订阅                                                                                                                                                                                                                                     |
| Qoder                            | Web 会话                           | qoder.com（或 .cn）会话 Cookie；可选第二栏指定站点（默认按粘贴内容自动路由）                         | Big Model Credits 配额（identity 标注命中站点）                                                                                                                                                                                                                 |
| Muse Code                        | Web 会话                           | Muse 会话 Cookie                                                                                     | 订阅额度构成                                                                                                                                                                                                                                                    |
| ZenMux                           | Management Key                     | `zenmux.ai` 管理密钥                                                                                 | 5h/7d 配额 + PAYG 余额 + 套餐                                                                                                                                                                                                                                   |
| DeepInfra                        | API Key                            | deepinfra.com Key                                                                                    | 余额/上限/本月花费                                                                                                                                                                                                                                              |
| Chutes                           | API Key                            | chutes.ai Key                                                                                        | 4h 滚动 + 月度配额窗口（别名容错解析）                                                                                                                                                                                                                          |
| MiniMax                          | API Token / Web 会话               | 平台密钥；或第二栏 platform.minimaxi.com 会话 Cookie（可单独使用）                                   | 周期/每周配额窗口（token_plan 与 coding_plan 双端点降级；Cookie 走网页版多服务配额）+ `Billing history` 账单明细                                                                                                                                                |
| Kilo Code                        | API Key                            | Key（可选组织 ID）                                                                                   | Kilo Pass 用量 + 信用块明细                                                                                                                                                                                                                                     |
| Poe                              | API Key                            | poe.com/api/keys                                                                                     | 积分余额 + 每日点数图 + 最近活动                                                                                                                                                                                                                                |
| z.ai / GLM 智谱                  | API Key                            | z.ai 或 BigModel Key                                                                                 | 配额窗口（Token/时间/Credit 多限流）                                                                                                                                                                                                                            |
| fal                              | API Key                            | fal API Key（`Key` 头认证；需 `billing:usage:read` 权限）                                            | 积分余额 + 账户名（`credits.current_balance`，货币按响应取、非法回落 USD）                                                                                                                                                                                      |
| Linkup                           | API Key                            | Linkup API Key                                                                                       | 积分余额                                                                                                                                                                                                                                                        |
| abliteration.ai                  | API Key                            | abliteration.ai API Key                                                                              | Credits 泳道（`total_credits` > 0 时出主窗口）+ 余额 / 已用 / 总额明细                                                                                                                                                                                          |
| Tripo                            | API Key                            | Tripo API Key（openapi.tripo3d.ai）                                                                  | 可用积分 + 预留积分（`code == 0` 信封）                                                                                                                                                                                                                         |
| Soniox                           | API Key（组织级）                  | Soniox 组织 API Key（需 Balance and spend / Usage and limits 权限；项目 Key 不支持）                 | 月度预算泳道（预算 > 0 时出主窗口，重置为下月 1 日 UTC）+ 预付费余额 / 发票计费标识                                                                                                                                                                             |
| Atlas Cloud                      | API Key                            | Atlas Cloud API Key                                                                                  | 美元可用余额（`object=balance` & `scope=account` 信封校验）                                                                                                                                                                                                     |
| Sofya                            | API Key                            | Sofya API Key                                                                                        | 可用 / 计划 / 已购三池积分（缺的跳过）+ 免费档月度重置时间                                                                                                                                                                                                      |
| Munito                           | API Key（Admin）                   | Munito Admin API Key（需 Read account data 权限）                                                    | 今日 / 本月两条花费泳道（限额 > 0 时出窗口）+ 组织 / 账户限额、用量层级、组织信息                                                                                                                                                                               |
| TrustedRouter                    | API Key                            | TrustedRouter API Key                                                                                | Key 限额主窗口（剩余已扣在途预留）+ 今日 / 本周 / 本月 / 累计四段花费（微美元整数换算）                                                                                                                                                                         |
| Tavily                           | API Key                            | Tavily API Key                                                                                       | 账户计划主窗口 + API Key 次窗口（积分计数）+ 可选 PAYG 组；计划名写入 identity                                                                                                                                                                                  |
| DevPass                          | API Key                            | DevPass API Key（LLM Gateway 常规 Key）                                                              | devPlan 计划积分主窗口 + 高级周额度次窗口（带重置时间）；`none` 计划只出 Key 累计消费                                                                                                                                                                           |
| FLORA                            | API Key（+ Workspace ID）          | FLORA API Key；第二栏必填 Workspace ID（`ws_…`）                                                     | 工作区可用余额（`balance_scope` 标注工作区池 / 个人额度）+ 成员限额 + 本月消费 / 运行次数                                                                                                                                                                       |
| Future AGI                       | API Key（+ Secret Key）            | API Key；第二栏必填 Secret Key（`X-Secret-Key` 头）                                                  | `dimensions[]` 多计量维度，`ai_credits` / `gateway_requests` 出窗口；计费周期与预计费用                                                                                                                                                                         |
| Aerostack                        | 账户 JWT                           | Aerostack 账户 JWT                                                                                   | 月度 AI Token 用量 / 额度 / 剩余 / 超出；周期与 tier                                                                                                                                                                                                            |
| Cosmic AI                        | API Key（+ Project ID）            | Cosmic Personal Access Token；第二栏必填 Project ID                                                  | 输入 / 输出 Token 两窗口（额度支持 `1.5M` / `200k` 字符串）                                                                                                                                                                                                     |
| Exa                              | API Key（+ API key ID）            | Exa Service Key（Team Management）；第二栏必填 API key ID                                            | 本月 UTC 区间逐 Key 消费（响应 `period` 须与请求严格一致）                                                                                                                                                                                                      |
| Aixy                             | API Key（+ 可选 Base URL）         | Aixy 项目 API Key；第二栏可选自托管 Base URL                                                         | `budgets[]` 多预算（hard / known / 用量排序，前两条出主次窗口，其余进附加窗口）+ 近 7 天请求 / Token / 已归因消费                                                                                                                                               |
| Chatbox AI                       | API Key                            | Chatbox AI License Key                                                                               | 计划 / 配额 / 积分 / 加购 / 图像五池；计划出主窗口（含下次刷新重置）、加购积分出次窗口                                                                                                                                                                          |
| xAI (Grok)                       | Management Key                     | Key + Team ID                                                                                        | 预付余额                                                                                                                                                                                                                                                        |
| Venice                           | API Key / Web 会话                 | venice.ai Key；或第二栏 venice.ai 会话 Cookie（可单独使用）                                          | USD/Diem 余额 + 网页版 Credits 明细（Bank cap / Next refill / Used this cycle 进度）                                                                                                                                                                            |
| Nous Research                    | Portal Token                       | 访问令牌                                                                                             | 订阅额度构成                                                                                                                                                                                                                                                    |
| Deepgram                         | API Key                            | Token 认证                                                                                           | 音频时长/请求/Token 用量                                                                                                                                                                                                                                        |
| ClinePass                        | API Key                            | cline.bot Key                                                                                        | 5h/周/月 限额窗口                                                                                                                                                                                                                                               |
| Crof                             | API Key                            | crof.ai Key                                                                                          | 积分余额 + 可用请求                                                                                                                                                                                                                                             |
| Synthetic                        | API Key                            | synthetic.new Key                                                                                    | 多配额窗口（别名容错）                                                                                                                                                                                                                                          |
| ClawRouter                       | Web 会话 / API Key                 | 会话 Cookie，或 policy API Key（第二栏可填自托管 Base URL）                                          | micros 月度预算 + 请求/Token 汇总 + 被路由服务商费用 Top20                                                                                                                                                                                                      |
| LiteLLM                          | 虚拟密钥                           | 自托管地址 + Key                                                                                     | 预算消耗率 + 重置时间                                                                                                                                                                                                                                           |
| LLM Proxy                        | API Key                            | 自托管地址 + Key                                                                                     | 配额组窗口                                                                                                                                                                                                                                                      |
| ElevenLabs                       | API Key                            | `xi-api-key`                                                                                         | 字符用量窗口 + 套餐                                                                                                                                                                                                                                             |
| Factory AI                       | API Key                            | Bearer（fk-…）                                                                                       | billing/limits 限额窗口 + analytics 近30天 token 用量                                                                                                                                                                                                           |
| Fireworks                        | API Key                            | Bearer                                                                                               | 近 30 天计费汇总（lineItems 求和）                                                                                                                                                                                                                              |
| NeuralWatt                       | API Key                            | Bearer                                                                                               | 额度余量/已用/周期额度                                                                                                                                                                                                                                          |
| IBM Bob                          | API Key                            | JWT/Apikey                                                                                           | 各团队逐人 Bobcoin 用量 + 预算窗口 + 月度重置                                                                                                                                                                                                                   |
| Ai&                              | API Key                            | Bearer                                                                                               | 近 30 天消费（分页汇总）                                                                                                                                                                                                                                        |
| Codebuff                         | API Key                            | Bearer                                                                                               | 配额窗口 + 订阅状态                                                                                                                                                                                                                                             |
| Sub2API                          | API Key                            | 自托管地址 + Key                                                                                     | 日/周/月 用量 + 余额                                                                                                                                                                                                                                            |
| Devin                            | Bearer Token                       | 会话令牌 + 组织                                                                                      | 配额窗口                                                                                                                                                                                                                                                        |
| Abacus                           | Web 会话                           | apps.abacus.ai 会话 Cookie                                                                           | 用量/余额窗口                                                                                                                                                                                                                                                   |
| Command Code                     | Web 会话 / API Key                 | 整段 commandcode.ai 会话 Cookie（`Cookie:` 头 / cURL 抓包 / 裸令牌均可）或 `user_` 开头的 API Key    | 用量窗口                                                                                                                                                                                                                                                        |
| LongCat                          | Web 会话                           | longcat.chat 会话 Cookie                                                                             | 配额窗口                                                                                                                                                                                                                                                        |
| ZoomMate                         | 会话令牌                           | zoommate.zoom.us 会话令牌或 Cookie                                                                   | 用量窗口                                                                                                                                                                                                                                                        |
| Notion AI                        | Web 会话                           | app.notion.com Cookie（含 `token_v2`）                                                               | AI 信用额度                                                                                                                                                                                                                                                     |
| HuggingFace                      | Token + 可选 Web 会话              | Bearer（Billing 读权限）；第二栏 huggingface.co Cookie 读预付费余额                                  | 推理花费 + ZeroGPU + `Credits`（Prepaid balance）                                                                                                                                                                                                               |
| Warp                             | API Key                            | Bearer                                                                                               | 请求额度窗口（GraphQL GetRequestLimitInfo）                                                                                                                                                                                                                     |
| OpenCode                         | Web 会话                           | opencode.ai 会话 Cookie；可选第二栏填工作区 ID                                                       | 订阅/用量窗口（`_server` RPC）                                                                                                                                                                                                                                  |
| OpenCode Go                      | Web 会话 / API Key                 | opencode.ai 会话 Cookie 或 OpenCode Zen API Key                                                      | 5 小时（rolling）/每周/月度 用量窗口                                                                                                                                                                                                                            |
| Groq                             | Web 会话                           | groq.com `stytch_session` Cookie；可选第二栏填组织 ID                                                | 订阅额度 + 活动 API 用量                                                                                                                                                                                                                                        |
| 阿里云百炼编码计划               | API Key                            | 百炼/DashScope Key（intl/cn）                                                                        | 5 小时/周/账单月 配额窗口                                                                                                                                                                                                                                       |
| Doubao (豆包/火山方舟)           | AK/SK 或 API Key                   | 火山方舟 AK + Secret Access Key（或单独 Ark API Key）                                                | 编码计划 5h/周/月 + Agent 计划窗口；仅填 API Key 时按请求额度探测                                                                                                                                                                                               |
| AWS Bedrock                      | AWS Access Key + Secret            | Access Key ID + Secret Access Key（可选 Region / Session Token / 月度预算）                          | Cost Explorer 本月 Bedrock 花费 + 预算使用率 + 近14天 Claude tokens/请求数 + 近30天逐日花费图（`Cost history`）                                                                                                                                                 |
| Trae CN                          | Web 会话                           | trae.cn 会话 Cookie（自动换 Cloud-IDE-JWT）                                                          | Credits 用量窗口（used / total）+ 套餐名                                                                                                                                                                                                                        |
| Zed                              | Web 会话 / Editor API              | zed.dev 会话 Cookie；或第二栏 Editor 凭证 + API URL 栏地址（https）                                  | Token 花费 + 编辑预测窗口 + 订阅周期（API 模式含 GitHub 身份 / 逾期账单附加窗）                                                                                                                                                                                 |
| Vercel AI Gateway                | API Key                            | `Bearer` AI Gateway Key                                                                              | 团队额度（可用余额 / 累计消费）                                                                                                                                                                                                                                 |

### 其余服务商可行性分级（对照源工程 116 家文档条目）

> 2026-12-01 对照上游 `v0.85.x`（HEAD `a26ca57b5`，2026-11-21）重新盘点：源工程 README 列出 116 家服务商条目，本项目已对齐 82 家，剩余 34 家按下列分级处理。

- **本轮对齐（第九批，纯 API Key 直连查余额，`MoreProviders8.ets`）**：fal、Linkup、abliteration.ai、Tripo、Soniox、Atlas Cloud。
- **本轮对齐（第十批，API Key 直连，含第二字段，`MoreProviders9.ets`）**：Sofya、Munito、TrustedRouter、Tavily、DevPass、FLORA（+ Workspace ID）、Future AGI（+ Secret Key）、Aerostack（账户 JWT）、Cosmic AI（+ Project ID）。
- **本轮对齐（第十一批，`MoreProviders10.ets`）**：Exa（Service Key + API key ID）、Aixy（API Key + 可选 Base URL，`budgets[]` 嵌套校验）、Chatbox AI（License Key，五池）。
- **下一批候选**：Bifrost（Virtual Key + Base URL，duration 解析与 scopes 嵌套，复杂度高，单独处理）；其余为网页会话 / 桌面专属类，见下方「仍不迁移」。
- **本轮恢复（网页会话 / OAuth 网页登录）**：Claude（claude.ai `sessionKey`，应用内网页登录自动捕获）、Codex（PKCE 授权 + refresh token 续期，同时保留 PAT 路径）、Perplexity、Manus、MiMo、Mistral、T3 Chat、Qoder、Muse Code、Abacus、Command Code、LongCat、ZoomMate、Notion AI、OpenCode（`_server` RPC），以及 Groq / Kimi 编码版 / ClawRouter / OpenCode Go 的 Cookie 路径。对应 API Key 侧能力保留：Claude/Anthropic 控制台走 Admin API Key（`anthropic-console`），Kimi 走 Kimi Code API Key，ClawRouter / OpenCode Go 可填 API Key。
- **仍不迁移（桌面专属 / CLI 探测 / HTML 抓取 / 浏览器存储）**：Gemini / Antigravity / Vertex AI（OAuth 或桌面授权）、AWS Bedrock Profile 模式、Azure 容器外端点、Augment / Windsurf / JetBrains / Zed / CodeRabbit（CLI 探测或浏览器 Cookie 存储）、Kiro / xKiro（AWS / 桌面 CLI）、Copilot 预算页括取、Ollama 本地、StepFun（设备注册）、QwenCloud 与 Alibaba Token Plan（阿里云控制台 Cookie+sec_token 签名 RPC 网关）、Grok 消费版（需桌面 `grok login`）、Sakana / Replicate（HTML 解析）、Pi（本地 CLI 会话读取器）、Wayfinder（仅 localhost）、Helmcode / TypeSafe / Langdock / Raycast / Google Developer Program / OpenDesign / X API / LithosAI / Claude Platform / TinyApi / Chatbox AI / Bifrost / llmman / Droid（网页会话或本地守护进程，待评估 Cookie 路径可行性）。

> Doubao（豆包/火山方舟）与 AWS Bedrock 同为 AK/SK 签名模式：火山引擎 Top OpenAPI 与 AWS SigV4（Cost Explorer / CloudWatch）都建立在 `common/Crypto.ets` 的纯 TS HMAC-SHA256 链上（`common/VolcSign.ets` / `common/AwsSign.ets`），三端零平台依赖。

端点与解析逻辑逐一对照 Swift 源码迁移（见下表）；API Key / 访问令牌 / AK-SK 签名与网页 Cookie / OAuth 网页登录两条线并存，仍不迁移的服务商见上方范围说明。

## 架构与迁移映射

```
entry/src/main/ets/
├── model/Models.ets          ← UsageFetcher.swift (UsageSnapshot/RateWindow/NamedRateWindow/ProviderDescriptor…)
├── common/
│   ├── Theme.ets             ← 主题取色器（资源引用 + 字号/间距/半径刻度 + 卡片阴影 + Canvas/品牌色适配）
│   ├── I18n.ets              ← 显示语言切换（L(zh,en) 取值 + app_lang 持久化，默认中文）
│   ├── Format.ets            ← 倒计时/百分比/金额格式化（时间单位随显示语言）
│   ├── Cookie.ets            ← Cookie 头规整（cURL / Cookie: 头 / 裸串 → name=value; …，Venice / HuggingFace 共用）
│   ├── Nav.ets               ← 路由与 Toast
│   ├── Notify.ets            ← 本地通知封装（@ohos.notificationManager 三端插件 + 授权请求 + 点击拉起应用）
│   ├── WantAgent.ets         ← 通知 wantAgent 构建（独立模块，便于跨端动态加载降级）
│   ├── OAuth.ets             ← Codex PKCE 授权 / 回调解析 / JWT 账号提取 / Claude sessionKey 捕获
│   ├── Crypto.ets            ← 纯 TS SHA-256 / HMAC-SHA256 / Base64URL（三端零依赖，可本地单测）
│   ├── VolcSign.ets          ← 火山引擎 V4 请求签名（Doubao，复用 Crypto）
│   └── AwsSign.ets           ← AWS SigV4 请求签名（Bedrock，复用 Crypto）
├── net/
│   ├── Http.ets              ← ProviderHTTPTransport（@ohos.net.http 封装，ArkUI-X 三端映射）
│   └── Json.ets              ← JSONSerialization 解析辅助（ArkTS 严格模式）
├── store/
│   ├── Settings.ets          ← resolved config（~/.config/codexbar/config.json）→ Preferences
│   ├── Reminders.ets         ← 额度提醒引擎（阈值/提前量判定 + 30s 周期检查 + 周期去重）
│   ├── UsageHistory.ets      ← 用量历史采样与统计派生（统计页数据源）
│   ├── WidgetData.ets        ← 桌面组件摘要数据（构建 + 显示范围挑选 + 沙箱目录记录）
│   ├── WidgetFile.ets        ← 跨端组件数据桥：摘要 JSON 落盘供安卓原生组件读取
│   └── AppStore.ets          ← 用量状态中心 + 并发刷新编排
├── providers/
│   ├── ProviderBase.ets      ← UsageFetcher 协议 → UsageProvider 接口
│   ├── ProviderRegistry.ets  ← Provider 目录注册表
│   ├── ApiKeyProviders2.ets  ← Providers/{V0, Amp, AzureOpenAI, Ollama, Copilot}（本轮新增）
│   ├── ClaudeProvider.ets    ← Providers/Claude/ClaudeWeb/ClaudeWebUsageFetcher.swift（claude.ai sessionKey）
│   ├── CodexProvider.ets     ← Providers/Codex/{CodexOAuth,CodexPAT}（wham/usage + whoami，OAuth 自动续期）
│   ├── CursorProvider.ets    ← Providers/Cursor/{CursorStatusProbe,CursorStatusProbe+UsageSummary}（网页会话）+ api.cursor.com Admin API（「crsr_」Key）
│   ├── ApiKeyProviders.ets   ← Providers/{OpenRouter,DeepSeek,Moonshot,SiliconFlow,OpenAI,Claude(ClaudeAdminAPI)}
│   ├── MoreProviders.ets     ← Providers/{ZenMux,DeepInfra,Kimi Code,Kimi 编码版,Chutes}
│   ├── MoreProviders2.ets    ← Providers/{MiniMax,Kilo,Poe,Zai}
│   ├── MoreProviders3.ets    ← Providers/{XAI,Venice,Nous,Deepgram,ClinePass,Crof,Synthetic,ClawRouter(Cookie/API Key),LiteLLM,LLMProxy}（含 QuickJS 插件移植）
│   ├── MoreProviders4.ets    ← Providers/{ElevenLabs,Fireworks,NeuralWatt,IBMBob,Ai&,Codebuff,Sub2API,Devin,ZoomMate,Notion}
│   ├── MoreProviders5.ets    ← Providers/{HuggingFace,Warp,OpenCode(Cookie RPC),OpenCodeGo(Cookie/Zen API Key),Groq(stytch 会话)}
│   ├── MoreProviders6.ets    ← Providers/{Alibaba/AlibabaCodingPlan 百炼编码计划, Factory}
│   ├── DoubaoProvider.ets    ← Providers/Doubao/{DoubaoUsageFetcher,DoubaoVolcengineSigner}
│   └── BedrockProvider.ets   ← Providers/Bedrock/{BedrockUsageStats,BedrockCloudWatchUsage,BedrockAWSSigner}
├── view/
│   ├── DetailChart.ets       ← 明细分组图表（ProviderDetailSection.Chart 的柱状/折线渲染）
│   ├── UsageBar.ets          ← 用量条 + 窗口块 + 明细行内进度条（Row.progress）
│   └── ProviderIcon.ets      ← 服务商品牌图标（lobe-icons 彩色 SVG + 白色圆角衬底）
├── pages/
│   ├── Index.ets             ← 菜单弹层 → 移动仪表盘
│   ├── ProviderDetail.ets    ← 服务商详情
│   ├── SettingsPage.ets      ← Settings → Providers 设置
│   ├── OAuthLogin.ets        ← 应用内网页登录（Claude sessionKey 捕获 / Codex PKCE）
│   └── StatsPage.ets         ← 用量统计（柱形图 + 周/月合计）
├── form/FormPush.ets         ← 鸿蒙专属卡片推送（动态加载）
├── entryformability/EntryFormAbility.ets ← 服务卡片 FormExtensionAbility（添加/定时更新/移除）
├── widget/pages/            ← 卡片页：WidgetCard(2x2)、WidgetListCard(2x4)、WidgetTheme(等级→资源色)
└── entryability/EntryAbility.ets     ← 启动时把系统色彩模式写入 AppStorage（供 Canvas 取用）
```

```
entry/src/main/resources/
├── base/element/color.json   ← 明亮模式调色板（bg/card/stroke/text/accent/条形色…）
└── dark/element/color.json   ← 暗色模式同名调色板（限定词目录，系统切换时自动生效）
```

## 构建与运行（HarmonyOS）

```bash
# 1. 静态检查（deveco-cli 1.3.x 把 `check arkts` 换成了 `check lint`；
#    编译期的 ArkTS 诊断以 `devecocli build` 为准，它会在 BUILD FAILED 前逐条列出）
devecocli check lint

# 2. 构建 HAP
devecocli build

# 3. 签名（首次需要；华为开发者账号 OAuth + 连接设备注册）
devecocli auth login
devecocli signature generate --product default

# 4. 运行（模拟器或真机）
devecocli run

# 补充：本地宿主单元测试（纯逻辑层，无需设备）
# hvigorw 随 DevEco Studio 分发；不在 PATH 上时用绝对路径（并确保 DEVECO_SDK_HOME 指向 SDK）：
#   export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
#   /Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw --mode module ...
hvigorw --mode module -p module=entry@default -p isLocalTest=true test
# 结果：Tests run: 80, Failure: 0（entry/.test/default/intermediates/test/coverage_data/test_result.txt）
```

## 构建与运行（Android / iOS，经 ArkUI-X，已验证）

工程已含 ArkUI-X 跨平台脚手架（`.arkui-x/android` Gradle 工程、`.arkui-x/ios` Xcode 工程），`arkui-x-config.json5` 声明 `crossplatform: true`。代码层仅使用 ArkUI-X 支持的 `@ohos` 能力（`@ohos.net.http`、`@ohos.data.preferences`、路由、ArkUI 声明式 UI），并已经过跨平台编译验证：

```bash
# Android：编译 ArkTS → 拷贝引擎库/资产 → Gradle 打包，一条命令完成
ace build apk
# 产物：.arkui-x/android/app/build/outputs/apk/release/app-release.apk（77,396,079 B ≈ 73.8 MB）
# 安装/启动到连接的 Android 设备：
ace install apk && ace launch apk

# iOS（模拟器）：
ace build ios --debug --simulator
# 产物：.arkui-x/ios/build/outputs/app/app.app
# 安装/启动到已启动的模拟器：
xcrun simctl install <udid> .arkui-x/ios/build/outputs/app/app.app
xcrun simctl launch <udid> com.example.codexbar
```

### Android 桌面组件（原生 AppWidget）

ArkUI-X **不支持**鸿蒙服务卡片（SDK 的插件清单里没有任何 form/formProvider 模块，生成的 AndroidManifest 也没有组件宿主），APK 里携带的 `form_config.json` / `EntryFormAbility` / `widgets.abc` 在安卓侧没有任何代码消费。因此安卓端的桌面组件是按平台原生方式另写的：

| 位置                                                                                                             | 作用                                                                                                          |
| ---------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------- |
| `entry/src/main/ets/store/WidgetFile.ets`                                                                        | ArkTS 侧数据桥：把与鸿蒙卡片同一份摘要 JSON 写到沙箱（动态 import + try/catch，无文件能力的平台自动跳过）     |
| `.arkui-x/android/app/src/main/java/com/example/codexbar/widget/WidgetFiles.java`                                | 定位摘要文件（ArkUI-X 安卓沙箱会多叠一层 `files/files/`，故按候选目录 + 有界递归查找，命中后缓存）            |
| `…/widget/WidgetData.java`                                                                                       | 解析 JSON（org.json，缺字段/损坏一律回落空态）                                                                |
| `…/widget/WidgetRenderer.java`                                                                                   | 渲染 RemoteViews：标题 + 更新时间、逐行「服务商 / 百分比 / 用量条 / 重置倒计时」，百分比按用量等级换色        |
| `…/widget/WidgetUpdater.java`                                                                                    | 刷新全部实例，并用 FileObserver 监听摘要文件——应用刷新完卡片跟着变                                            |
| `…/widget/WidgetQuickProvider.java` / `WidgetListProvider.java`                                                  | 2x2 速览 / 2x4 列表两个组件（行数不同，共用同一套布局与数据）                                                 |
| `app/src/release/AndroidManifest.xml`                                                                            | 两个 receiver 的声明放在 release 源集：`src/main` 的清单由 `ace` 依据鸿蒙 `module.json5` 维护，重建可能被覆盖 |
| `res/layout/widget_codexbar.xml`、`widget_row.xml`、`res/xml/widget_*_info.xml`、`res/values(-night)/colors.xml` | 组件布局与元数据；配色取应用 `resources/base`/`dark` 同一套色值，`values-night` 实现深色跟随                  |

数据链路：ArkTS 刷新成功 → `WidgetDataStore.update()` → 沙箱 `widget_data.json` → 组件进程内 FileObserver 收到写事件 → 重渲染全部实例；另有 `updatePeriodMillis = 30 分钟` 兜底。

> `ace` CLI 位于 ArkUI-X SDK（`~/Library/ArkUI-X/Sdk/<ver>/arkui-x/toolchains/bin/ace`），环境配置用 `ace config`（android-sdk / harmonyos-sdk / java-sdk 等）。iOS 首次构建如遇 `IPHONEOS_DEPLOYMENT_TARGET` 过旧告警，已在工程中修正为 15.0；真机发行版用 `ace build ios -r` 并配置签名团队。

### 三端验证记录

| 平台                                            | 产物                                                                                                                                                                                  | 验证                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| ----------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| HarmonyOS 7.0（target API 26，最低兼容 API 24） | `entry-default-unsigned.hap`                                                                                                                                                          | 本轮重验：`devecocli check lint` 无新增问题（4 条 `await-thenable` 为既有）+ 本地单元测试 **60/60** + `devecocli build` BUILD SUCCESSFUL；卡片的 `module.json5` 扩展、`$profile:form_config`（含 `colorMode`/`isDynamic`）与 `ets/widgets.abc` 内的两条卡片页记录已逐项核对，配置与 DevEco 自带卡片模板一致                                                                                                                                                                                                                                                                                                                                                                                                                   |
| Android（arm64-v8a / armeabi-v7a）              | `app-release.apk`（77,396,079 B ≈ 73.8 MB，含挑选 + 行数自适应 + 预览图 + 绑定泳道投影，ArkTS 资产已重建；sha256 `a7a95bbf36365780aac9d80e7f4b802f8a0546e49d0e1fcc3b8056d70bad6b27`） | 本轮为产物级验证：`ace build apk` BUILD SUCCESSFUL，`classes.dex` 含新版 `WidgetUpdater`（“read widget options failed”分支）、`resources.arsc` 含两张预览图名、release 清单里两个 receiver 齐全、两个 provider 元数据均带 `previewImage`。上一轮在 Android 12（arm64）模拟器上实测：`dumpsys appwidget` 可见两个 provider（2x2 min 110dp / 2x4 min 250dp、30 分钟定时），系统组件选择器列出「CodexBar / 2 widgets」，添加后 `uiautomator` 可读到 `widget_title` / `row_name` / `row_pct` / `row_cd` 等节点，像素采样命中主色 `#0A8471`（用量条与标题）与等级色 `#C08A00`（83% 行）；外部改写摘要文件时 FileObserver 立刻重渲染（日志 `widget data changed` → `updated 1 x WidgetQuickProvider`），无异常；应用启动/交互无回归 |
| iOS（Simulator arm64）                          | `app.app`                                                                                                                                                                             | 上一版本产物（iPhone 16 模拟器渲染正常）；本轮需 `ace build ios` 重建                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |

## 图标

服务商品牌图标来自 [lobehub/lobe-icons](https://github.com/lobehub/lobe-icons)（MIT）的彩色/品牌 SVG，存放于 `entry/src/main/resources/rawfile/icons/`，经规范化（尺寸 1em→24、currentColor→纯黑）后由 `Image($rawfile(...))` 加载，渲染在白色圆角衬底上以保证深色主题下单色品牌标的可见性。共 60 个 SVG：除 v0 / Amp / Ollama / Bedrock / Copilot / Chutes / ClawRouter / Codebuff / Deepgram / LiteLLM / NeuralWatt / Sub2API / Synthetic / Warp / 阿里云百炼 / Ai& / ClinePass 外，另从源工程 `Sources/CodexBar/Resources/ProviderIcon-*.svg` 补齐了恢复服务商的品牌标——Claude `claude-color`、Manus、Perplexity、MiMo `xiaomimimo`、Mistral、Qoder、Muse `meta-color`、Notion、OpenCode，以及此前只有彩色圆点的 T3 Chat / Abacus / **Command Code** / LongCat / ZoomMate / Factory AI（白稿已按品牌色或黑色重着色以适配白色圆角衬底）。新增 Cursor `cursor`（源工程 `ProviderIcon-cursor.svg` 是白稿，按品牌色重着色为 `#1A1A1A`）与 Trae `trae`、Vercel `vercel`（lobe-icons）。未收录品牌图的服务商（Crof / Zed 等）回退为强调色圆点；Azure OpenAI 复用 OpenAI 图标。

强调色同样对齐源工程的 `ProviderBranding.color`：Claude `#CC7C5E`、Command Code `#A04DFD`、Abacus `#38BDF8`、LongCat `#FFD100`、ZoomMate `#0B5CFF`、Notion `#337EA9`、T3 Chat `#F56647`、Qoder `#10B981`、Perplexity `#20B2AA`、Manus `#34322D`、OpenCode / OpenCode Go `#3B82F6`、Groq `#F56844`、Kimi 编码版 `#FE603C`、ClawRouter `#596EF6`。

## 隐私

凭证仅保存在本机应用数据目录，不经过任何中间服务器；刷新时由设备直连各服务商接口（与 macOS 版 "Privacy-first" 原则一致）。

## 后续计划

### 2026-12-02 · 剩余明细行补齐（Venice / HuggingFace / Poe / IBMBob / MiniMax）

- **Venice 网页版 Credits**：新增 `common/Cookie.ets`（CookieHeaderNormalizer 移植：cURL / `Cookie:` 头 / 裸串），Venice 第二栏可填会话 Cookie，也可只填这一栏；`veniceSessionCookieHeader` 复刻精确 Cookie 名 / `.0.1` 分片重组 / Clerk `__session` 回退，`veniceWebSnapshot` 解析 session JWT 的 `bundledCreditsUsage`：Subscription credits available / Total credits available / Used this cycle（带行内进度）/ Bank cap / Next refill / Plan；exp 60 秒 skew、匿名会话、负数 / 缺额度拒绝。API Key 与 Cookie 同时填写时 API 保留主窗口与 USD 余额，网页行替换 `Credits` 明细。
- **HuggingFace Credits**：第二栏可选 Cookie；wallet HTML 解析移植插件分支（`div[data-props]`、HTML 实体解码、`entity.currentBalanceUsd` 优先、旧 `invoiceCreditsCents` 回退、歧义 / 非法一律丢弃）；浏览器 `whoami` 的 user id 必须与 API Token 完全一致才加 `Credits` → `Prepaid balance`，并写入费用卡余额行。旧版 `invoiceCreditsCents` 只在没有 `currentBalanceUsd` 时才校验，避免一条坏 legacy 压制有效 current；钱包未知时 `remaining` 记为 `-1`（统计页按不可得处理）。顺手对齐插件：Spending limit 只作明细、不再凭空生成主窗口，费用卡周期为 `This month`。
- **Poe Daily points**：复刻插件 `section.chart` 与最近 3 条活动；`points_history` 补 `cost_usd` 汇总（副文本 `N requests · $x.xx`）与 UTC 日聚合柱状图；`bot_name` / `usage_type` trim 后空串回落 `unknown`，分页兜底游标只取本页最后一行的 `query_id`。
- **IBMBob 逐人预算**：由团队列表改成逐实例 / 逐团队 `GET {region}/admin/v1/teams/{team}/users/{userID}`（`x-instance-id` / `x-team-id`），预算取响应 `budget_limit`、回退团队预算；`refresh_at` 支持 Unix 秒 / ISO，主窗口按全部团队合计、重置取最早；区域域名只允许 `bob.ibm.com` 子域（字符集 `[a-z0-9.-]`，拒绝反斜杠 / 百分号 / 路径 / 端口 / userinfo），负数 usage 按上游 clamp 到 0。
- **MiniMax 网页版配额**：新增 Cookie-only 路径，抓 coding-plan 页 `__NEXT_DATA__` 的 `model_remains`（general / 视频 / 语音 / 图像等；text-generation 额外产出 Weekly），支持 `used_percent` / `total_percent` / `boost_permill` 推导百分比上限与 Unlimited，`status=3` 的空占位丢弃，无 `__NEXT_DATA__` 时回退页面文本的 `x% used`；`application/json` 响应直接解析，`points_balance` 进费用卡，套餐名补 camelCase 与推断 `Plus`；保留 Billing history，并与 API Token 路径共存。设置页第二栏可只填 Cookie，输入先经 `normalizeCookieHeader` 规整。
- **costSummaryTitles**：复核后确认移动端费用摘要始终内联，源工程 `!costSummaryInlineEnabled` 的移除分支不适用；`costSummaryTitles` 继续只作为策略表保留，不隐藏明细分组（避免 Anthropic 控制台 / Groq 的 Usage summary 被误删）。
- **验证**：本地单测 **80/80**（新增 `Poe_points_detail` / `IBMBob_team_budget` / `HuggingFace_wallet_html` / `Venice_web_credits` / `MiniMax_web_quota` / `Cost_summary_sections_kept`）；`hvigor` 全量 ArkTS 编译通过。`assembleHap` 在本机 SDK 24 的 `phone` syscap 定义缺失处失败（既有环境问题，与代码无关）。

### 2026-12-01 · 第十一批 3 家（Exa / Aixy / Chatbox AI）

- **新增 `providers/MoreProviders10.ets`**（对照上游 QuickJS 插件逐行迁移）：
  - **Exa**：`x-api-key` Service Key + 第二凭证 API key ID（`'.'` / `'..'` 拒绝）；`exaMonthRange()` 复刻「本月 1 日 UTC → 当前整秒」区间；响应 `period.start/end` 必须与请求严格一致（`Date.parse` 比较），不一致按解析失败；401 / 403 单独转译（普通搜索 Key 不支持 / 需 Team Management 且同团队）。
  - **Aixy**：Bearer + 可选第二凭证 Base URL（去尾斜杠、拒绝 `?`/`#`、去 `/v1` 后缀再拼 `/v1/usage`）；404 转译为「实例不提供用量端点」；`object=currency=USD` 合约校验；`aixyBudgets()` 复刻插件 budgets 校验——id 去重、scope / interval 枚举、`enforcement ∈ {hard, monitor}`、`shared` 布尔、`limit_usd > 0`、`applies_to` 非空且每条归属本 key 与本项目、availability 三态；hard 预算的 spent / reserved / remaining 取 `availability`，monitor 取顶层；known=false 时窗口 `usageKnown=false`；排序 hard → known → 用量降序 → id；前两条出主次窗口，其余进 `extraRateWindows`；明细每 24 条分组。近 7 天 `usage.window` 必须为 `7d`，归因覆盖校验（attributed ≤ requests、partial ≤ attributed、spend > 0 时 attributed ≠ 0）。
  - **Chatbox AI**：`Authorization` 头直接放 license key（不加 Bearer）+ `Cache-Control: no-store`；Key 长度 ≤ 4096 且无空白；`unified_token_usage_details[]`（≤ 100）取 `type=plan` 的池（重复即失败），其余未过期的奖励池累加；`aggregated_reward_details` 存在时优先；五池（plan / total / rewards / expansion / images）至少一个才有效；主窗口要求 `status ∈ {undefined, active}` 且未过期，重置时间取 `token_next_refresh_time`（须早于过期时间）；加购积分出次窗口。
- **注册**：`ProviderRegistry` +3；`ProviderIcon` +3（Exa 是 106×129 的竖向字标）；`Models.ets` 第二凭证登记 Exa（必填）/ Aixy（可选）；`I18n.ets` 词典 +41 条（去重 9 个）。
- **验证**：`devecocli build` BUILD SUCCESSFUL（`entry-default-signed.hap` 2,850,002 B）；本地单测 **73/73**（新增 `Eleventh_batch_providers`，覆盖 `exaMonthRange` 跨月、`aixyNumber` / `aixyCount` 的 null / 字符串 / 科学计数法 / 小数分支、`aixyBudgets` 的排序 / hard+unavailable→unknown / 归属不匹配 / id 重复、`chatboxPool` 的双字段 / 缺字段 / 负数）。
- **踩坑**：同一函数内 `const key = setting.credential` 与 `const key = asObj(...)` 重名，ArkTS 把后者推成 `string` 导致后续 `optStr(key, …)` 报「string 不能赋给 Record」；`let x: T | null = null` 在循环里用 `x = {…}` 赋值后再读 `x?.used`，ArkTS 推成 `never`——改为显式累加变量。

### 2026-12-01 · 第十批 9 家（API Key + 第二字段）

- **新增 `providers/MoreProviders9.ets`**（对照上游 QuickJS 插件逐行迁移，均为 API Key 直连；三家需要第二凭证，走 `credential2` + `needsSecondCredential` + `secondCredentialHint`）：
  - **Sofya**：`GET sofya.co/v1/auth/me`；`sofyaRows()` 复刻插件 for-of——`credits` / `plan_credits` / `purchased_credits` 三池，null/undefined 跳过，非有限非负解析失败，至少一行；`is_free_tier` 为 true 时追加「月度重置」行；`isoResetMs()` 复刻 ISO 校验（正则 + `Date.parse` + 日历合法性：2 月 30 日按失败处理），供 Sofya / Munito / DevPass 共用。
  - **Munito**：`GET api.munito.ai/admin/v1/limits` + 伴随读取 `/organization`（尽力而为，失败不影响）；403 转译为「需 Read account data 权限」；`munitoPeriods()` 只取 `period ∈ {day, month}`，`spent_usd` 必填非负（数字或纯数字串）、三个限额可空、`stopped_until` 走 ISO 校验，任一条非法整体失败；day / month 两条泳道（限额 > 0 才出窗口）+ 花费行「$x of $y」带行内进度，组织 / 账户限额与主限额不同才另起一行。
  - **TrustedRouter**：`GET api.trustedrouter.com/v1/key`；`microDollars()` 复刻插件 dollars()（`Number.isSafeInteger` 且 ≥ 0，否则失败）；`limit_microdollars` 与 `limit_remaining_microdollars` 必须同有同无，剩余额度已扣在途预留、不按 usage 反推；Key 限额主窗口 + 今日 / 本周 / 本月 / 累计四行。
  - **Tavily**：`GET api.tavily.com/usage`（10 分钟限 10 次）；`tavilyCount()`（safe integer 非负）、`tavilyRows()`（limit 为 null 时 `unlimited` 决定出「无限」行还是不出）；账户计划主窗口 + API Key 次窗口 + PAYG 组（任一字段出现才出）；`current_plan` 校验（字符串、非空、≤ 120）后写入 identity。
  - **DevPass**：`GET api.llmgateway.io/v1/key`；403 转译为「需要常规 Gateway Key」；`devpassMoney()`（纯数字串，不接受科学计数法）、`devpassPlanLabel()`（首字母大写）；`devPlan ∈ {none, lite, pro, max}`，`none` 只出 Key 累计消费；计划积分主窗口 + 高级周额度次窗口（`devPlanPremiumWeekResetsAt` 走 ISO 校验）。
  - **FLORA**：`GET app.flora.ai/api/v1/workspaces/{ws}/usage?start_date=&end_date=`（本月 UTC 区间，`floraPad()` 补零）；第二凭证 `ws_[A-Za-z0-9]+` 格式校验；403 / 404 单独转译；`available_cost` 必填，`balance_scope` 标注「工作区池 / 你的额度」，`member_limit` 仅 `caller` 时出，`spend.status` 为 `unavailable` 时按 `reason` 三档转译。
  - **Future AGI**：`GET api.futureagi.com/usage/v2/usage-overview/`，`x-api-key` + `x-secret-key` 双头；`body.status === true` 且 `result.dimensions` 非空且 ≤ 16；`futureagiDate()`（纯日期或带时间 ISO）、`futureagiAmount()`（有限非负 ≤ MAX_SAFE_INTEGER）；`key` 去重、`display_name` / `display_unit` 非空；`ai_credits` → 主窗口、`gateway_requests` → 次窗口（重置时间 = 计费周期结束）。
  - **Aerostack**：`GET api.aerostack.dev/api/billing/usage`（账户 JWT，`AuthKind.OAUTH_TOKEN`）；`aerostackCounter()` 三态（缺省 null / 非法 undefined / 合法数值）；used 与 limit 至少一个存在；超出额度另起一行；`period` 校验 `YYYY-(0[1-9]|1[0-2])`、`tier` ≤ 120 字符写入 identity。
  - **Cosmic AI**：`GET dapi.cosmicjs.com/v3/projects/usage?project_id=`（Bearer PAT + `Origin: app.cosmicjs.com` 头）；第二凭证 Project ID 必填；`cosmicLimit()` 复刻插件 limit()——数字走 count、字符串支持 `1.5M` / `200k`（`unlimited` 等非数字串返回 undefined，明细行显示「无限 / 未上报」）；输入 / 输出 Token 两窗口。
- **注册**：`ProviderRegistry` 追加 9 个 `create*`；`ProviderIcon` 映射 9 个品牌 SVG（上游 `ProviderIcon-*.svg` 规范化，Sofya 是 1.41:1 的字标，其余均为方形）；`Models.ets` 的 `needsSecondCredential` 加 flora / futureagi / cosmic、`secondCredentialHint` 加三条必填提示；`I18n.ets` 词典补 79 条（去掉与原有部分重复的 11 个键）。
- **验证**：`devecocli build` BUILD SUCCESSFUL（`entry-default-signed.hap` 2,780,269 B）；本地单测 **72/72**（新增 `Tenth_batch_api_key_providers`，覆盖 `microDollars` 的整数 / 负数 / 小数 / 字符串分支、`isoResetMs` 的带小数与时区 / 2 月 30 日 / 纯日期、`sofyaRows` 的三池 / 负数 / 非数字 / 空对象、`munitoPeriods` 的 kind 过滤 / 限额可空 / 负数失败、`tavilyRows` 的 unlimited 三态、`devpassMoney` 的科学计数法拒绝、`futureagiDate` 的斜杠格式拒绝、`aerostackCounter` 三态、`cosmicLimit` 的 `1.5M` / `200k` / `unlimited`）。
- **踩坑**：ArkTS 的 `Record<string, Json>` 索引返回 `Json | undefined`，不能直接传 `Json` 参数——要么函数签名收 `Json | undefined`（`aerostackCounter` / `cosmicLimit`），要么先 `?? null` 归一；`limits[kind] = …` 这种计算属性赋值在 ArkTS 下不合法，改为显式 `if (kind === 'day')` 分支。

### 2026-12-01 · 对照上游 v0.85.x：第九批 6 家 + 3 处既有修复

- **对照基线**：上游 HEAD `a26ca57b5`（2026-11-21，`chore: start 0.85.1 development`）。源工程 README 列出 116 家服务商，本项目此前对齐 64 家；`Sources/CodexBarCore/Resources/Plugins/` 里的 QuickJS 插件是新增服务商的主要来源（Swift 目录按服务商分文件夹，`Plugins/` 旧目录已并入 `CodexBarCore`）。
- **新增 `providers/MoreProviders8.ets`**（第九批，均为 API Key 直连、Bearer/`Key` 头、单一余额端点，逐行对照插件源码）：
  - **fal**：`GET api.fal.ai/v1/account/billing?expand=credits`，`Key` 头认证（对照插件 `authorization-scheme: Key`）；403 单独转译为「需 `billing:usage:read` 权限」；`credits` 缺失按源工程当「暂时不可用」而不是解析失败；`current_balance` 接受字符串（允许空白/负数）或数字，货币按 `^[A-Z]{3}$` 校验、非法回落 USD；`username` 写入 `accountOrganization`。
  - **Linkup**：`GET api.linkup.so/v1/credits/balance`，`balance` 必须是有限数字（对照插件的 `typeof number + isFinite`）。
  - **abliteration.ai**：`GET api.abliteration.ai/v1/credits`，`data.{total_credits,total_usage}` 走 `abliterationWindow()`：总额 > 0 才出 Credits 主窗口（`pct` 截断），余额 / 已用 / 总额三行明细。
  - **Tripo**：`GET openapi.tripo3d.ai/v3/account/balance`，`Number.isInteger(code)` 信封校验 + `code !== 0` 报失败；`balance` / `frozen` 两行（接口的 balance 已是可用积分，frozen 是单独预留）。
  - **Soniox**：`GET api.soniox.com/v1/organization/balance` + `usage/monthly`，组织 Key；403 转译为「项目 Key 不支持」；`sonioxMoney()` 复刻插件 `money()`（纯数字字符串，余额可负、预算/用量不可负）、`sonioxMonthlyResetMs()` 复刻 `setUTCMonth(+1)`（该月 1 日 UTC 的下月同日）；预算 > 0 出主窗口 + `period=本月`；发票计费时余额显示 `—`。
  - **Atlas Cloud**：`GET api.atlascloud.ai/public/v1/balance`，`object=balance` & `scope=account` & `available.currency=usd` 信封逐项校验（对照插件的链式 `if`）。
- **注册**：`ProviderRegistry` 追加 6 个 `create*`；`ProviderIcon` 映射 5 个品牌 SVG（从上游 `Resources/ProviderIcon-*.svg` 规范化：去 title/width/height、`currentColor`→纯黑；Linkup 的官方 SVG 是 285×198 的超宽字标，不适合圆角衬底，暂回落强调色圆点）；`I18n.ets` 词典补 39 条（6 家 descriptor 文案 + 错误提示 + 9 个通用明细词）。
- **顺手修掉 3 处既有问题**（`git stash` 回到基线验证过：改动前同样失败，10/27 提交的测试当时就没跑通）：
  - **Bedrock 日线金额少一分**：`Math.round(1.005 * 100) / 100` 在浮点下得 `1` 而非 `1.01`（`1.005*100 = 100.4999…`），`bedrockDailyCostList` 加 `1e-6` 容差后再 round。
  - **Qoder Cookie 分号分隔的站点识别漏判**：`qoder.com;` 这种 Cookie 写法后随字符是 `;`，不在 boundary 白名单里，导致「两站都出现 → 回退双站轮询」的分支永远走不到、国际站 Cookie 被当成国内站；boundary 补 `;` 与空白字符。
  - **SiliconFlow 410 文案缺服务端 code**：测试断言 `includes('20092')` 但文案只拼了 `message`，`code` 没带上；现在括号里先写 `code 20092 · ` 再接原始信息，用户反馈时可直接引用。
- **验证**：`devecocli build` BUILD SUCCESSFUL（`entry-default-signed.hap` 2,646,189 B）；本地单测 **71/71**（新增 `Ninth_batch_balance_providers`，覆盖 `sonioxMoney` 的正负/空白/非数字分支、`sonioxMonthlyResetMs` 的跨年与非法月份、`abliterationWindow` 的截断与零/负/NaN）；`Qoder_cookie_site_routing` 的数组断言改为逐元素（hypium `assertEqual` 对数组比引用）。
- **下一批候选**（纯 API Key，见上方「可行性分级」）：Sofya、Munito、TrustedRouter、Tavily、DevPass、FLORA、Future AGI、Aixy、Aerostack、Cosmic AI。

### 历史记录

本轮已完成（主/次/第三泳道的映射与标签核对）：按各 `*ProviderDescriptor` 的 `metadata`、`rateWindowLabeler` 与 `presentation.primaryBindingQuotaLanes` 逐条对完端口，修掉 7 处不一致，并把「绑定泳道」从只登记不渲染改成真正参与展示。

- **标签表补齐**（`windowLabelsFor`）：新增 `amp`（`Amp Free` / `Balance`）与 `anthropic-console`（`Session` / `Weekly` / `Sonnet` —— 控制台 Admin API 走 Claude descriptor，同一套泳道标签）；其余已登记服务商逐条比对与源工程 `metadata` 一致。
- **动态标签**（`rateWindowLabeler` / `primaryLabel` 系列）：Doubao 的 Ark API Key 探测窗口（无窗口长度、重置说明是 `used/limit requests`）按源工程 `DoubaoProviderDescriptor.primaryLabel` 改叫 `Requests`，不再被元数据表盖成 `5-hour`；Amp、Sub2API、Factory 的动态标签此前已对齐，Ollama 的 `Monthly` 哨兵分支与 Grok 的时长推断因端口没有对应窗口而不适用。
- **端口自定义标签回归描述符**：Bedrock 主泳道 `月度预算` → `Budget`；Azure OpenAI 主泳道 `Deployment` → `Status`（部署信息留在明细行 —— 源工程把它放在窗口描述里）；Cursor 团队预算主泳道 `Budget` → `Total`（源工程这份预算就是 `planPercentUsed`，标签仍取元数据的 `Total`）。
- **Kimi 编码版**：月度池不再是第三泳道（源工程 `toUsageSnapshot` 的 `tertiary` 恒为 `nil`、标签表也没有 opus 位），改为附加泳道 `kimi-monthly` / 标题 `Total usage`。
- **阿里云百炼编码计划**：取消「月度值占位主/次泳道」的回退（源工程缺哪档就是 `nil`），补齐周/月度的 `*NextRefreshTime` 重置时间，并加上 5 小时重置时间的归一化（`normalizedFiveHourReset`：已过期就向后推一个 5 小时周期）。
- **绑定泳道（`primaryBindingQuotaLanes`）落地**：新增 `bindingQuotaLanesFor`（11 处声明的端口子集：Claude / Anthropic 控制台 / Chutes / ClinePass / CommandCode / Doubao / 阿里云百炼 / z.ai / ZenMux，各带 fetcher 写入的窗口长度）+ `bindingQuotaProjection`（对照 `RateWindow+BindingCap.swift`：只有「更长且正在耗尽」的泳道才把主泳道按 100% + 全部闸门的最晚恢复时间展示；任一闸门没有重置时间就不承诺时间，返回 0 不显示倒计时）+ `primaryDisplayWindow`。首页卡片与摘要、详情页主泳道、桌面组件数据都走这个投影，`Reminders` 仍按原始窗口判定。
- **验证**：`devecocli check lint` 无新增问题（4 条 `await-thenable` 为既有）；`devecocli build` BUILD SUCCESSFUL（顺带修掉编译器新报的 `MoreProviders6.ets` 里 `core` 可能为 null 的收窄问题——函数内部做过 null 判断不会收窄实参，改成显式 `core != null &&`）；本地单测 60/60（新增 `Lane_mapping_and_labels`，覆盖标签表补齐、绑定泳道表、投影的六种分支、展示窗口不被误用、Doubao 探测窗口标签）。
- **产物**：`ace build apk` BUILD SUCCESSFUL —— `app-release.apk` 77,396,079 B（≈ 73.8 MB），sha256 `a7a95bbf36365780aac9d80e7f4b802f8a0546e49d0e1fcc3b8056d70bad6b27`。
- **未接（记录原因）**：Groq 的第三泳道来自 Prometheus 指标路径（`promptCacheHitRatePerSecond > 0` 才出 `cache/min` 泳道），端口走的是控制台活动接口，没有该数据源；桌面小组件的 hero 泳道选择（源工程在「主 + 绑定泳道」里取剩余最少的一条当大号数字，其余进列表）仍未接 —— 组件数据模型是「每家一个数字」。

上一轮已完成（已有泳道的服务商补上漏掉的附加泳道）：把源工程的附加窗口（`extraRateWindows` / 插件 `extraWindows`）与端口逐家对完，源工程共 14 处声明，端口有 10 处，本轮补齐了 5 处。

- **NeuralWatt**（对照 `Plugins/neuralwatt.js`）：主泳道由原来的「美元额度」改成**订阅用电量 kWh**（`subscription.kwh_included` / `kwh_used`，重置时间 `current_period_end`），并补上 **key-allowance 附加泳道**（标题 `Key <周期>`，`blocked` 时 100%，否则 `spent_usd / limit_usd`）。同时按插件结构改读 `balance.*` / `subscription.*` / `key.allowance.*`（平铺旧字段仍作回退），补 `period: Neuralwatt prepaid balance` 与身份（`subscription.plan` → 「Scale Plan」、回落 `accounting_method`）。
- **ElevenLabs**（对照 `Plugins/elevenlabs.js`）：补 **voice-slots** 与 **professional-voices** 两条附加泳道（分子分母都在且分母 > 0 才出），主泳道分母为 0 时按源工程报 0%（原先直接不出泳道），身份改成插件的 `tier`（词首大写、非 `active` 的 `status` 拼在后）。
- **Sub2API**（对照 `Plugins/sub2api.js`）：有 `subscription` 时改用 **日 / 周 / 月** 三条泳道（`*_usage_usd / *_limit_usd`，只有 limit > 0 才出），没有订阅包才回退 `quota`；并补 **rate_limits[] 附加泳道**（`5h` / `1d` / `7d` → 「5 hour limit」/「Daily limit」/「7 day limit」，带 `reset_at`）。身份对齐插件的 `planName`。
- **Claude**（对照 `ClaudeWebExtraRateWindowParser` + `ClaudeScopedWeeklyLimitMapper`）：`/usage` 响应的 `limits[]` 里 `kind=weekly_scoped` / `group=weekly` 的**模型限定周额度** → 泳道 `claude-weekly-scoped-<slug>`、标题「<模型名> only」（all-models 范围、重复 id、非数字百分比全部跳过）；另有 **Daily Routines** 泳道（`seven_day_routines` 等 7 个候选键，取第一个形状对的）。顺序与源工程一致：模型限定在前、Routines 在后。
- **OpenCode / OpenCode Go**（对照 `OpenCodeUsageSnapshot` / `OpenCodeGoUsageSnapshot`）：补 **Renews** 附加泳道（id `renewal`、0%、重置时间为续费日，只有拿到续费时间才出）。
- **确认无需动**：Amp（amp-free）、Codex（additional rate limits）、Cursor（Grok Bot sand usage）、Doubao、Zai（MCP）、ClinePass、Synthetic、Crof、LiteLLM、LLMProxy、Factory 端口都已有附加泳道。**未补的两处**：Copilot 的附加泳道来自 GitHub 计费预算页面（`CopilotBudgetWebFetcher`，~700 行的 Web 抓取，端口尚未实现该路径）；Mistral 的 `mistral-monthly-plan`（vibe 预算）同前一轮，依赖 React Flight 流解析。Zed / Kiro / Antigravity / Helmcode 端口未接入。Kimi 的「Code 7-day」额外泳道只在它与周额度不一致时才展示，端口已把「Total usage」作为第三泳道给出，故保留现状。
- **验证**：`devecocli check arkts` 0 error（47 文件）；本地单测 59/59（新增 `Extra_lane_catalog`，覆盖 ElevenLabs 席位泳道与计划名、NeuralWatt kWh 主泳道 / key-allowance / blocked=100% / 字段缺失、Sub2API 订阅三泳道与 rate_limits 命名、Claude slug 与 all-models 判定、模型限定泳道去重与顺序、Routines 候选键优先级）。

本轮已完成（只显示余额的服务商补上源工程泳道）：Command Code 那轮之后按「源工程有百分比泳道、我们端口只有余额」逐家比对了一遍，补齐了三家，其余家确认源工程本来就没有分母（不是漏迁）。

- **Manus（对照 `Plugins/manus.js`）**：原先只显示余额，现在按「月度套餐额度（`proMonthlyCredits`）→ primary、刷新额度（`maxRefreshCredits`）→ secondary」出两条泳道，已用 = 分母 − 剩余（`proMonthlyCredits − periodicCredits` / `maxRefreshCredits − refreshCredits`），刷新泳道带 `nextRefreshTime` 重置时间；**分母为 0/缺失时不出该泳道**（分母未知时报 100% 会把已花掉的额度显示成「未动用」）。明细补 `刷新上限` 与 `Pro 月度已用` / `刷新已用` 行，`loginMethod` 对齐插件的 `Balance: N credits`。
- **Perplexity（对照 `Plugins/perplexity.js`）**：`credit_grants` 按 `type` 汇总成「周期 / 赠金 / 已购」三池，`total_usage_cents` 按 **周期 → 已购 → 赠金** 顺序依次扣减；赠金只算未过期的（过期赠金不入分母，否则泳道永远显示「未动用」）。三条泳道分别对应元数据表里既有的 `Credits` / `Bonus credits` / `Purchased`；只有赠金/已购时不出主泳道（源工程同样没有），三池全空时主泳道报 100% 并带续费时间，`loginMethod` 按周期额度给 Pro / Max。明细补 `周期额度` / `赠金额度` / `已购额度` 三条已用/总额行。
- **Nous Portal（对照 `Plugins/nous.js`）**：补上主泳道 `月度授予（monthly_credits）− 剩余（credits_remaining）`，重置时间取订阅的 `current_period_end`；授予额度或剩余额度缺一就不出泳道。顺带对齐插件的 `loginMethod`（`subscription.plan`，没有就用 `has_active_subscription` 回落 `Subscription`）。
- **确认无需改动**（源工程同样没有分母）：DeepSeek / Moonshot 标了 `balanceOnly`、xAI 插件只回预付余额与近 30 天花费、Fireworks 注释写明「prepaid with no quota windows」、AiAnd 与 Groq 控制台路径 `primary: nil`、Anthropic Console 的 Admin API 快照也是 nil、Ollama 的 API Key 路径（我们端口实现的那条）同为零窗口、SiliconFlow 与 Crof 源工程没有对应实现。**Mistral 暂未补**：它的 API 预算窗口来自 `admin.mistral.ai/organization/subscription` 页面的 React Flight 流（`MistralSubscriptionBudgetParser`，约 170 行流式解析），不是 API 字段，本轮未动，仍只显示钱包/信用余额。
- **验证**：`devecocli check arkts` 0 error（47 文件）；本地单测 58/58（新增 `Balance_only_lane_catalog`，覆盖 `pct` 的 100% / 截断语义、Manus 两条泳道与分母缺失分支、Nous 缺字段分支、Perplexity 分池与「周期 → 已购 → 赠金」扣减顺序、过期赠金剔除、无周期池时的主泳道缺省、三池全空时的 100% 占位）。

本轮已完成（Command Code 月度额度按套餐总额显示已用/剩余）：`/billing/credits` 只返回**剩余**的 `monthlyCredits`，总额只在定价页上，所以源工程把「套餐 → 月度额度（美元）」做成静态目录 `CommandCodePlanCatalog`（`individual-go` $10 / `individual-pro` $30 / `individual-pro-v1` $80 / `individual-goat` $70 / `individual-max` $150 / `individual-ultra` $300），按 subscriptions 返回的 `planId` 查表，已用 = 总额 − 剩余。本轮照搬这套：

- **新增 `COMMAND_CODE_PLANS` 目录 + `commandCodePlanFor`**（大小写不敏感，未登记的 planId 返回 null）、`commandCodeUSD`（对照 `formatUSD`：< $100 两位小数，否则取整）。
- **第三窗口补上月度泳道**：`commandCodeMonthlyWindow` 对照 `makeMonthlyWindow` —— 有套餐时百分比 = (总额 − 剩余) / 总额（截断 [0,100]），重置时间用 `currentPeriodEnd`；已验证免费版（订阅查询显式返回 `data: null`）且还有余额时报 0%；**订阅查询失败或返回目录外 planId 时不出泳道**，因为总额不可知，报 0% 会把已花掉的付费额度显示成「未动用」。泳道名由既有元数据表给为 `Monthly`。
- **明细补行**：命中套餐时 `计划` 改显套餐名（Go / Pro / GOAT / Max / Ultra）并加一行 `月度已用`（`$3.20 of $10.00`）；订阅失败时不再误报「免费版」（旧实现只看 `success` 标志，失败信封也会落到 else 分支）。
- **验证**：`devecocli check arkts` 0 error（47 文件）；本地单测 57/57（新增 `CommandCode_plan_catalog`，覆盖目录查表、美元文案、截断、免费版与不可知三种分支）。

本轮已完成（Command Code 一直报「凭证无效或已过期」的修复）：对照源工程 `Sources/CodexBarCore/Providers/CommandCode/` 逐行比对后，问题出在凭证形态而不是查询逻辑——旧实现用「串里有没有 `=`」来分流，含 `=` 就当 Cookie 原样塞进 `Cookie` 头、不含 `=` 就当 API Key 发 `Authorization: Bearer`。

- **裸令牌被当成 API Key**：源工程的 `CommandCodeCookieHeader.override(from:)` 对裸令牌是补上生产会话 Cookie 名（`__Secure-better-auth.session_token=<token>`）再发，所以「只复制 Cookie 的值」在 macOS 上是正常的；我们却发 Bearer，better-auth 直接 401。
- **`Cookie:` 整串粘贴解析错**：源工程先用 `CookieHeaderNormalizer.normalize` 从 `Cookie: …` 头 / cURL 抓包里抽 Cookie 串，我们则把 `Cookie: __Secure-…=xyz` 整串当 Cookie 值发出去，服务端解析出的 Cookie 名变成 `Cookie: __Secure-…`，同样 401。现在按 `CookieHeaderNormalizer` 的九条正则抽串、去首尾引号，再按 `CommandCodeCookieHeader.extractSessionCookie` 优先发命中的已知会话 Cookie（`__Secure-commandcode_prod_.session_token` / `__Host-*` / `better-auth.session_token` 等六种）。
- **API Key 走另一套端点**：官方 CLI 与 pi 插件的 `usage` 用 `Authorization: Bearer user_xxx` 打 `/alpha/billing/{credits,subscriptions}`，而网页会话的 `/internal/billing/*` 是源工程验证过的路径。现在按 `user_` 前缀分流：会话凭证固定走 `/internal`，API Key 先走 `/alpha`、在 401/403/404 时回退 `/internal`，订阅查询沿用 credits 成功的那个前缀。
- **验证**：`devecocli check arkts` 0 error（47 文件）；本地单测 56/56（新增 `CommandCode_credential`，覆盖规整、六种会话 Cookie 名、裸令牌、cURL 与 API Key 判定）。

本轮已完成（详情页配置凭证后仍报「凭证无效或已过期」的修复）：根因不是查询失败，而是 **详情页 UI 不随 store 更新**——`ProviderState` 是普通类，ArkUI 只对可观察对象做依赖追踪，写在 `ListItem` 里的 `@Builder body(s)` 在 `applySetting` / `refreshOne` 改写 `s.snapshot` / `s.setting` 后不会重建，页面一直停在上一次渲染结果（典型表现：新凭证其实查询成功了，卡片仍显示旧的「凭证无效或已过期」，退出重进页面才对）。

- **整块 body 交给 `ForEach` 渲染**：`key` 里带上 providerId、store 版本（`AppStore.version`，每次状态变更 +1）与页面自身的编辑/加载态，版本一变即重建整个条目，body 内所有普通对象读取都拿到最新值（与首页、设置页既有的 `ForEach` + 变化 key 写法一致）。
- **填写凭证期间整页冻结**：定时器在 `editingCred` 为真时不推进 store 版本，避免重渲染重建 `TextInput` 打断输入；输入框依旧不把 `text` 绑到 @State。
- **保存后以落盘结果为准**：`applySetting` 保存后重新读一次 `Settings.provider(providerId)`（多账号 / 旧单凭证键两条读取规则都在里面），本次查询与之后 `refreshAll` / 冷启动读到的严格一致。
- **验证**：`devecocli check arkts` 0 error（47 文件）；本地单测 55/55；`devecocli build` BUILD SUCCESSFUL。

本轮已完成（Cursor 双凭证接入 + OpenRouter 余额 + 去掉演示模式）：三件事：新增 Cursor 一家（同时支持网页会话与官方 API Key），修好 OpenRouter「看不到剩余额度」，并把演示模式彻底移除。

- **Cursor · 网页会话（oauth web）**：对照 `CursorStatusProbe.fetchWithCookieHeader` —— `GET /api/usage-summary` 为主数据（必需），`/api/auth/me`（邮箱 / sub）、`/api/usage?user=<sub>`（旧版按请求数计划配额）、`POST /api/dashboard/get-sand-usage-status`（Grok Bot 附加窗口）均为尽力而为，失败不影响主数据。凭证接受整段 Cookie（`WorkosCursorSessionToken=…`，可带 `Cookie: ` 前缀）或只填值，自动补上 cookie 名。
- **Cursor · 百分比与窗口映射**：`cursorParseSummary` 复刻 `parseUsageSummary` 的回退链——`plan.totalPercentUsed` → Auto/API 均值 → API → Auto → `plan.used/limit` → `individualUsage.overall` → `teamUsage.pooled`（金额字段是「分」，除 100 转美元；百分比字段本身就是百分数，只做 0-100 截断，所以 0.36 是 0.36%）。窗口标签按描述符落为 Total / Cursor / Third Party，团队/企业计划不展示 Auto/API 拆分，旧版请求计划只出 `Request quota` 行且不出 Grok Bot。按量花费走 `providerCost`（period `Monthly`，带 `limit` 时详情页补「已用 / 上限」行）。
- **Cursor · API Key（官方 Admin API）**：`crsr_` 开头的凭证走 `api.cursor.com`，Basic 认证（用户名=Key、密码留空）。`GET /teams/members` 兼做密钥校验与团队目录；`POST /teams/spend` 汇总成员 `overallSpendCents` 与上限（`effectivePerUserLimitDollars` 优先、0 不回落 `monthlyLimitDollars`）→ 月度花费与预算窗口；`POST /teams/daily-usage-data` 取近 30 天 `subscriptionIncludedReqs` / `usageBasedReqs` / `apiKeyReqs` 三档请求量 → `Daily usage (30 days)` 分组 + 每日请求柱状图。401/403 分别提示「Key 无效」与「权限不足」。
- **OpenRouter 余额不再被静默吃掉**：两个原因——① `Credits` 分组原先只在拿到余额时才 push，普通推理密钥（`/credits` 返 403）直接整块消失；② `replacedDetailRowsFor` 原先写死 `Credits: [Remaining, Used]`，只要费用卡可见就把余额行删掉，而卡片本身又不展示余额。现在 `Credits` / `API key` 分组始终存在（不可用时给 `Balance: 暂不可用` + 原因副文本），并把删除规则改成逐条件判定（对照 `OpenRouterProviderDescriptor.costPresenter`）：卡片带余额行才删 `Remaining`、周期是 `This month (API key)` 才删 `This month`、周期是 `Total account usage` 才删 `Used`。`ProviderCostSnapshot` 新增 `balanceText`，详情页费用卡多一行「余额 $X」，首页卡片摘要优先报这个余额。
- **去掉演示模式**：删除 `DemoProvider.ets`、注销注册表条目，并连带移除 `AuthKind.DEMO` 与全部 `!== AuthKind.DEMO` 守卫（设置页账号条 / 凭证输入、首页「未配置凭证」提示、详情页凭证卡与凭证链接），`StatsPage` 空态文案里的「演示模式立即生效」一并改掉。单测里构造状态的辅助函数改用 `AuthKind.SESSION`（默认 id 由 `demo` 改 `test`）。
- **测试**：新增 `Cursor_provider`（计划名映射、窗口标签、百分比回退链全部 6 档、分/上限换算、旧版请求配额、Grok Bot 有额度/无额度/缺字段、Admin API 的成员花费与每日请求解析与排序）与更新后的 `OptionalDetails_replaced_rows`（逐条件删除规则 + 「卡片无余额行时 Credits 三行原样保留」）；共 55 条全绿。

本轮已完成（桌面组件可挑选显示的服务商 + 安卓组件尺寸自适应与预览图）：组件原来固定「按用量取前 4 家」，现在可以在设置页点选；安卓组件还改成按实例高度决定行数。

- **数据层**：`buildWidgetItems(states, now, selected)` 增加选择参数——`selected` 为空时按用量降序；非空时只取指定服务商，且**按挑选顺序排列**（不再按用量重排，用户想让哪家排前面就能排前面）。未启用 / 快照失败 / 无窗口的项仍会跳过，与自动模式一致；行上限从 4 提到 `MAX_ITEMS = 8`，多出来的行由各端按自身容量截断（鸿蒙 2x2 / 2x4 卡取前 2 / 4，安卓组件按高度取若干条）。
- **持久化**：`Settings` 新键 `widget_selection`（JSON 数组文本，即挑选顺序）；`parseWidgetSelection` 为纯函数，损坏 / 非数组 / 空文本一律回落空数组 = 自动模式，并对重复项去重、丢弃空串与非字符串项。
- **设置页**：新增「桌面组件显示」卡——已启用的服务商以 chip 列出（未启用不产生数据，故不作为可选项），点选 / 再点取消，已选 chip 前置序号（`1. Claude`）直接体现卡片上的顺序；「恢复自动」一键清空。改选后调 `AppStore.syncWidgets()` 按当前状态立即重建数据并推送 / 落盘，无需等服务商刷新。
- **跨端**：鸿蒙卡片与安卓 AppWidget 读的是同一份摘要 JSON，所以挑选对两端同时生效。
- **安卓组件行数自适应**：`WidgetUpdater` 改为逐实例渲染——按 `OPTION_APPWIDGET_MIN_HEIGHT` 换算能放下几行（48dp 标题栏 + 36dp/行），不低于该类型默认（2x2→2 行、2x4→4 行），有空间才往上加，最多 8 行；同一份摘要每类只读一次。挑的服务商多过能放下的行数时，更新时间后缀 `·+N` 提示还有几家没显示（把组件拉高即可看到）。
- **安卓组件预览图**：新增 `drawable(-night)/widget_preview_quick.xml`、`widget_preview_list.xml`（矢量图，与真实渲染同构）并在两个 provider 元数据里挂 `previewImage`——API < 31 的启动器在选择器里不再只显示应用图标。
- **测试**：新增 `Widget_selection`（自动模式 vs 挑选模式的顺序差异、未启用/未知 ID 跳过、选 10 家截断到 8 家、清空选择等价自动）与 `Widget_selection_parse`（损坏输入、去重、丢弃空串与非字符串）；共 54 条全绿。

本轮已完成（安卓原生桌面组件补齐 + 鸿蒙卡片配置核对）：查清了「装完没有可选桌面组件」的两侧原因并补齐了安卓端。

- **安卓侧根因是平台能力**：ArkUI-X 只在 Activity ↔ UIAbility 这层做跨端，没有 form/卡片通道——SDK 插件清单里查不到任何 form 模块，生成的 `AndroidManifest.xml` 也没有组件宿主，APK 里的 `form_config.json` / `EntryFormAbility` / `widgets.abc` 只是被当资产原样拷入，没有任何代码消费。所以安卓端的桌面组件改为按平台原生方式实现（AppWidgetProvider + RemoteViews），与鸿蒙卡片共用同一份摘要数据。
- **跨端数据桥**：新增 `store/WidgetFile.ets`，在应用刷新成功时把卡片摘要 JSON 一并落到沙箱；`AppStore.updateWidgets()` 里动态 import + try/catch，没有文件能力的平台静默跳过（不影响鸿蒙的 Form Kit 推送）。实测 ArkUI-X 安卓会把沙箱虚拟路径再叠一层，文件落在 `<dataDir>/files/files/`，因此安卓侧定位文件时按「候选目录 → 有界递归查找」逐级尝试并缓存。
- **安卓组件本体**：2x2 速览（2 行）与 2x4 列表（4 行）两个 provider，共用一套骨架布局 + 行布局；用量条走 `ProgressBar`（RemoteViews 无法在运行时改视图尺寸，占比用 progress 表达），百分比按等级 `setTextColor` 换色，空数据回落「打开应用刷新数据」。配色直接取应用同一套色值并配 `values-night`，与鸿蒙卡片观感一致。
- **即时刷新**：组件进程内用 `FileObserver` 监听摘要文件（ArkUI-X 沙箱目录也一并监听），应用刷新写完文件即重渲染已添加的组件；另有 30 分钟定时更新兜底。receiver 声明放在 `src/release/AndroidManifest.xml`，避免被 `ace` 重新生成的 `src/main/AndroidManifest.xml` 覆盖。
- **鸿蒙侧**：完整核对了卡片配置（`extensionAbilities(type=form)` + `$profile:form_config` + `widgets.abc` 内的两条卡片页记录），并按 DevEco 自带卡片模板补齐 `colorMode: auto` / `isDynamic: true`；卡片入口是「长按应用图标 → 卡片」或「桌面双指捏合 → 卡片」。若该列表里看不到本应用，先重装当前 HAP 再重启桌面（系统会缓存已安装应用的卡片信息）。
- **测试**：新增 `Widget_cross_platform_contract`——断言摘要 JSON 的字段名（`updatedAt` / `items[].{name,pct,barPct,level,cd}`）、`barPct` 落在 0-100、`level` 取值落在安卓侧 `levelColor` 映射的集合内（83→warn / 95→danger / 10→ok），以及未初始化时 `sandboxDir()` 为空串（调用方据此跳过落盘）。

本轮已完成（主题层次感 + 字号/间距刻度统一）：把「颜色跟着主题变」推进到「层次也跟着主题变」，并把散落各页的字号与留白收进 `Theme` 刻度。

- **卡片阴影随模式切换**：`Theme.cardShadow()` 明亮模式给 16px 模糊、向下 3px 的柔和投影（`rgba(15,23,42,0.06)`），暗色模式半径归零——深底上的黑色投影既看不见又显脏，层级交回已有的 `Theme.stroke` 描边。首页卡片、详情页的全部卡片（账号/费用/窗口/明细/提醒/加载/空态）、设置页与统计页卡片、以及顶栏圆形按钮都走同一处。
- **分组标题成为独立样式**：费用卡标题、明细分组标题、统计页「合计」、提醒卡标题统一为「小字号 + `fontWeight.Medium` + `letterSpacing(0.5)` + 一条 1px 分割线」，标题用主文字色、行标签用次级色，一行行数值不再和标题糊在一起。统计页原来三条裸行（今日/近7天/近30天）顺手收进一张卡，与仪表盘观感一致。
- **字号刻度（9 档）**：`fsTitle 24 / fsHead 18 / fsHeading 16 / fsName 15 / fsLabel 14 / fsBody 13 / fsCaption 12 / fsMicro 11 / fsAxis 10`，另有金额位 `fsMetric 26 / fsMetricSm 20`、图标字形 `fsGlyph 22`、空态 `fsEmojiLg 30`；原先散落的 9/10/11/12/13/14/15/16/18/20/22/24/26/30 全部归到这组值（统计页 9px 刻度统一为 10px，其余为一对一映射）。
- **间距与半径刻度**：间距 `gapXxs 4 / gapXs 6 / gapSm 8 / rowGap 10 / gap 12 / cardPad 14 / pad 16 / gapLg 20 / padBottom 24`，半径 `radius 16 / radiusBtn 12 / radiusInput 10 / radiusChip 9`；页面里不再出现裸数字（2px 的柱间距、Canvas 绘图常量这类纯几何值除外）。
- **测试**：新增 `Theme_scale_ladder` 断言两条阶梯的单调性（字号、间距）、半径四档递减，以及 `cardShadow().radius === cardShadowRadius()`；本页外其余用例未动，共 51 条全绿。

本轮已完成（明亮/暗色主题自适配 + UI 一致性）：把「深色单主题」改成跟随系统的双主题。

- **颜色全部资源化**：新增 `resources/base/element/color.json`（明亮）与 `resources/dark/element/color.json`（暗色同名额），`common/Theme.ets` 由「静态 hex 常量」改为资源取色器（`static get bg(): Resource` → `$r('app.color.bg')`），因此 250 多处调用点一行未改就跟着系统切换；暗色值与原观感逐项对齐（`bg #0B0B0F` / `card #17171E` / `accent #16D3B4` …），明亮值另调一套（`bg #F2F2F7` / `card #FFFFFF` / `accent #0A8471` 等，主色加深以保证白底对比度）。启动窗口背景也从写死白改成双主题。
- **两处必须字面色值的例外**：① Canvas 2D（`DetailChart.ets` 的 `fillStyle`/`strokeStyle`）走 `Theme.chartAccent()/chartStroke()`，由 `Theme.isDark()` 决定，而该标记由 `EntryAbility.applyColorMode()` 从 `resourceManager.getConfigurationSync().colorMode` 写入 AppStorage（`onConfigurationUpdate` 时刷新）；② 服务卡片数据是 FormBindingData 的 JSON，塞不进资源引用，因此 `WidgetItem.color` 改为 `level`（ok/warn/danger/unknown），由新增的 `widget/pages/WidgetTheme.ets` 映射到 `$r('app.color.bar_*)`，卡片随手系统深浅色换色。
- **UI 一致性微调**：7 个圆角图标按钮（返回/刷新/统计/设置等）补一圈 `Theme.stroke` 描边，白色按钮在明亮模式的浅灰底上仍有边界；服务商图标衬底保持白色（白底才托得住 OpenAI、Bedrock 这类单色标）但新增 `icon_plate_edge` 描边（暗色下与衬底同色即不可见）；错误提示条的 `#2A1518` 与品牌图标回退点的极端色值（Warp 的 `#FFFFFF`、ElevenLabs 的 `#000000`）统一走 `Theme.dangerTint` / `Theme.brandTint()`；新增 `Theme.gap`/`rowGap` 间距常量。
- **测试**：`Theme.barColor` 这类「返回资源引用」的 API 无法在宿主单测里比较，改为断言纯逻辑层——`Theme.barLevel`（阈值分级）与 `Theme.brandTint`（近白/近黑/非 hex 回落主色、中间调原样保留）；卡片用例同步改断言 `level`。

本轮已完成（DeepSeek 明细逐条对账）：把 DeepSeek 详情页对着 `DeepSeekUsageFetcher` / `DeepSeekUsageCostParser` 逐行核了一遍。

- **月度回退路径**（源工程的关键行为）：macOS 先请求 `by_api_key/amount` + `by_api_key/cost`（近 30 天），**任何一步失败就回退到账户级** `usage/amount` + `usage/cost?month=&year=`（本月）。我们原来失败就只剩余额，现在补上这条回退：`deepseekMonthlyUsage` 复刻 `parse` + 月度聚合（`total[]` 出 Top model 与模型花费、`days[]` 按「本月且不晚于当下」过滤出每日序列、cost 的 `biz_data` 是币种数组取首块、`apiKeyCount = 0`）。
- **周期标签**：明细第二行按 `period` 取 `Last 30 days`（by-key）或 `This month`（回退），不再写死。
- **金额缺失显示 `—`**：`Today` / 周期行的花费为空时按源工程的 `cost` 闭包显示 `—`，不再把 nil 当 0；今日 token 仍是千分位。
- **数值解析收紧**：`parseTokenAmount` = `Int64(text) ?? 0`、`parseCostAmount` = `Double(text) ?? 0`，所以 `"1.5"`、`0.25abc` 一律记 0（原来是宽容 `parseFloat`）；模型花费里出现未知类别或缺金额时**整个模型丢弃**（`ModelCostTotals.unavailable` 语义）。
- **余额文案对齐**：`ProviderCostSnapshot` 新增可选的 `detailText`——首页卡片与详情页大号数字只显示短文案 `¥12.00`，macOS 余额窗口的原句 `¥12.00 (Paid: ¥10.00 / Granted: ¥2.00)` 只在详情页作为说明行出现（不会把首页卡片撞成两行）；余额为 0 时补「请在 platform.deepseek.com 充值」提示；余额构成行按 总额 / 充值 / 赠送 排列。
- **明细不可用时的提示**：平台会话缺失或已失效时，详情页出现 `用量明细` → 平台用量 提示行（对照 macOS 的 `.notRequested` / `.webSessionRequired` 菜单提示），而不是默默什么都不显示。

本轮已完成（明细图表 + ZoomMate Pace）：把源工程 `ProviderDetailSection.Chart` 落到 UI 层并接上已有的每日序列。

- **图表渲染**（`view/DetailChart.ets`）：详情页每个明细分组在行下方按 `chart.kind` 画柱状（默认）或折线——柱体按「最大值归一化」定标、颜色按占比加深、0 值画 1px 细条（对照 `UsageChartScale` + `ProviderDetailChartContent` 的 `max(3, ratio*height)` / `max(0.18, ratio)` 下限），顶部一行「标题 + 单位」，底部 1px 基线；点序列裁到 120 条（`maximumPointsPerChart`）。
- **接上每日序列的五家**：Anthropic 控制台 `Usage summary` → `Daily spend`(USD)；Groq `Usage summary` → `Daily spend`(USD)（活动行按本地日聚合，且补齐 `n_non_cached` 缺失时回退成上下文总量的取值）；MiniMax `Billing history` → `Daily tokens`；DeepSeek `Usage` → `Daily tokens`、`Spend` → `Daily cost`（全 0/缺失时不画费用图，仅保留花费行）；ZoomMate `Credit history` → `Daily credits`。
- **行内进度条**（`ProviderDetailSection.Row.progress`）：明细行行尾数字下面多一条细进度条（`view/UsageBar.ets` 的 `RowProgressBar`，中性轨道 + 服务商主色填充）；模型新增 `RowProgress` + `rowProgress(used, total)`（分母必须 > 0 且两个数有限，否则按无进度条处理）与 `progressPercent`（**不截断**，超额计划 > 100，截断只在渲染层）；缓存还原会把非法进度丢掉（分母 ≤ 0 / 非数字）。生产者按源工程接上 **Copilot**：设置里新增可选「席位包含额度」（`seatEntitlement`，对照 macOS 的 seat credit entitlement 输入框，`copilotSeatEntitlement` 只接受完整正数，`1e999`/`12abc` 一律忽略），填了之后 `Credits` 分组的 `Credits used` 行变成 `已用 / 额度` 并带进度条，未填则维持纯数字（GitHub 不公开包含额度上限，分母只能手填）；顺手把该行的重置副文本也补上（`Format.dateTime`）。数字格式新增 `Format.creditsNumber`（千分位 + 最多两位小数、去尾随 0）。
- **缓存与可见性**：`UsageSnapshot.fromStored` 新增逐字段校验（缺 `chart` 的旧缓存按无图表处理，`points` 非数组/空标题/缺字段的分组与行直接丢弃），避免 UI 读 `undefined`；`visibleDetails` 在删除被费用卡承载的重复行后保留图表（行被吃光但有图表的分组照旧渲染，与源工程一致）。
- **ZoomMate · Pace 行**：复刻 `ZoomMateCreditStatus.pacingVerdict` —— 预算上限 > 0 且非无限额、周期起止可解析时，以周期长度作为 `windowMinutes` 走 `UsagePace.weekly(workDays: nil)` 的线性分支（|delta| ≤2 = `On track`，≤6/≤12/更大分别对应 slightly/normal/far 的 ahead/behind 文案）；周期刚开头就已有消耗或重置点已过时不判定。明细同步收敛为 `Credit history`（Today / 30d credits / Pace）。
- **ZoomMate 历史分页**：由单次 `limit=200` 改成源工程同款 `limit=50` 逐页翻（`page*limit < total` 且 ≤20 页），并在「空页」「整页都早于 30 天窗口起点」时停页；每日聚合窗口统一为「今天往前 29 天」的本地零点（`dailyBreakdown` 语义），`is_deleted` / `cost` 缺失或为负 / `time` 无法解析的记录一律跳过。

本轮已完成（DeepSeek 凭证体验对齐 macOS“只填 API Key”）：重新核了源工程后发现 macOS 的 DeepSeek 界面本来就**没有**平台会话输入框——`DeepSeekProviderDescriptor` 的令牌账号支持是 `requiresManualCookieSource: false`，会话由 `DeepSeekPlatformTokenImporter` 自动从浏览器（Chrome localStorage 的 `userToken`）或 `DEEPSEEK_PLATFORM_TOKEN` 环境变量取得；对比 MiniMax 是 `requiresManualCookieSource: true`，所以那边 macOS 确实有手填 Cookie 框。

- **DeepSeek 不再要求（也不再提供）手填平台令牌**：`needsSecondCredential('deepseek')` 改为 `false`，设置页与详情页凭证卡不再出现第二个输入框；API Key 不变。
- **会话改由应用内「网页登录」自动获取**：详情页在「已填 API Key、缺平台会话」时显示卡片（一键跳转 `platform.deepseek.com`，登录后读 WebView 里 `localStorage.userToken`，与 macOS 读的是同一个键），设置页也有「网页登录」按钮；鸿蒙端读不到其他应用的浏览器数据，一次点击是可用的最小代价。
- **提示文案随之调整**：无会话时 `用量明细` 提示行改为「点详情页「网页登录」自动获取平台会话后可见近 30 天用量与花费」；凭证提示改为「用量明细需「网页登录」一次自动获取平台会话」；会话过期时提示重新登录。
- **仍保留 API Key 直试平台接口**的尽力尝试（能通就直接出明细，不需要任何额外动作）。

本轮已完成（明细行与 optionalDetails 对齐）：把各家 `details` 分组逐条对照源工程实现补齐，并把 Swift 的 `ProviderUsagePresentation.optionalDetails` / `ProviderCostPresentation.replacedDetailRows` 两条可见性规则落成代码。

- **策略层**（`model/Models.ets`）：`optionalDetailsFor(id)` 登记源工程仅有的 8 条声明（Claude Admin 与 Groq / OpenAI / zAI 的 `costSummaryTitles`、MiniMax 的 `Billing history`、DeepSeek 与 Sakana 的 `hidesAllWithoutOptionalUsage`；Sakana 未迁移服务商，表内保留对应字段便于后续接入）；`replacedDetailRowsFor(id, costVisible)` 复刻 OpenRouter / TypeSafe 的“费用卡已展示时删除重复行”；`visibleDetails(...)` 把两者串成一次过滤，详情页 `sections()` 单点调用。
- **设置项**：设置页新增“展示可选用量明细”开关（`Settings.showOptionalDetails`，默认开启，对应 macOS `showOptionalCreditsAndExtraUsage`）；关闭后 DeepSeek 整块隐藏明细、MiniMax 隐藏 `Billing history`。
- **网页会话明细**：MiniMax 与 DeepSeek 新增网页会话路径（与源工程同名同语义）。两者的手填入口按 macOS 的 `requiresManualCookieSource` 区分：MiniMax 为 `true`（保留第二凭证输入框，可粘贴 Cookie Header），DeepSeek 为 `false`（界面不提供令牌输入框，平台会话只由应用内「网页登录」自动抓取）。留空/未登录则行为与之前一致。
  - **MiniMax · Billing history**：`GET platform.{minimaxi.com|minimax.io}/account/amount?page=N&limit=100&aggregate=false`（Cookie + `x-requested-with` + 控制台 UA，两域名依次回退），逐页拉到“早于 30 天窗口”为止；聚合器复刻 `MiniMaxBillingHistoryParser`（跳过非 SUCCESS、`consume_token` 优先否则 input+output、`consume_cash_after_voucher` 优先，按本地日/model/method 累加，Top 取前三）→ 分组行：Today tokens / 30d tokens / Today cash / Models / Top model / Top method / 30d cash。关闭“展示可选用量明细”时该分组隐藏（策略表已配 `hiddenTitlesWithoutOptionalUsage`）。
  - **DeepSeek · Usage + Spend**：`GET platform.deepseek.com/api/v0/usage/by_api_key/{amount,cost}?start=&end=&tz=`（`Bearer <平台会话令牌>` + `x-client-platform: web`），逐桶合并 near-30-day 序列（`PROMPT_CACHE_HIT_TOKEN` / `PROMPT_CACHE_MISS_TOKEN` / `RESPONSE_TOKEN` 计 token，`REQUEST` 计请求数），花费优先取“USD 且有金额”的币种块 → 分组行：Today / Last 30 days（花费 · tokens）、Requests、API keys、Top model，以及 Spend 分组（各模型花费，降序）。配合 `hidesAllWithoutOptionalUsage`，关闭开关时两个分组整体隐藏。
- **逐家明细补齐**：

| 服务商           | 补齐内容（对照源工程）                                                                                                                                                                                            |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Anthropic 控制台 | 由单月 token 汇总改为 `cost_report` + `usage_report`（UTC 31 日桶）：`Usage summary`（Today/7d/30d spend、Today/30d tokens、Cache read、Top model）+ `Cost items`（花费明细前 20）+ 费用卡 `Last 30 days`         |
| OpenAI Platform  | 旧 dashboard 回退路径按源工程 `openai.js` 回退分支对齐：`API credits` 三行（Available / Used / Granted）、费用卡周期 `API credits`、以授予额度为分母的配额、identity `API balance: …`                             |
| Groq             | 活动接口按 `n_context_tokens_total - n_non_cached_context_tokens_total` 计缓存、`context + generated` 计 Token：`Usage summary`（Spend/Requests/Tokens/Cached input）+ `Models`（前 20，tokens/requests）+ 费用卡 |
| z.ai / GLM       | `Quota details`（Token/Credit quota、Session quota、时段费率 Peak/Off-peak + 倒计时、MCP quota）                                                                                                                  |
| xAI              | `Billing summary`（Prepaid balance + 近 30 天花费，时段分析接口尽力查询）+ 费用卡周期 `Prepaid credits`                                                                                                           |
| ClawRouter       | `Usage`（Requests 副文本成功/失败、Tokens 副文本输入/输出、Actual cost 6 位小数、Budget ledger）+ 预算行 + `Routed providers`（按花费降序前 20）                                                                  |
| Deepgram         | 逐项目累加 `usage/breakdown`：`Usage summary`（Requests、Audio + billable hours、Agent hours、Tokens、TTS characters、Period）                                                                                    |
| HuggingFace      | `Inference Providers`（Billable/Gross/Included/Spending limit/Requests）+ 独立 `ZeroGPU` 分组（GPU time used/remaining）+ `Credits`（Prepaid balance，需会话 Cookie 且 browser whoami 与 Token user id 一致） |
| Nous             | `Subscription`（Subscription credits / Monthly grant / Rollover / Renews）+ `Credits`（Top-up / Total usable）                                                                                                    |
| Muse Code        | `Muse Code subscription`（Plan、5 hours %、Weekly %；无用量时 Quota 兜底行）+ 身份邮箱                                                                                                                            |
| Poe              | `Points`（Current balance、Today/Last 7 days/Last 30 days 汇总、Top model、Usage mix、最近 3 条记录 + `Daily points` 柱状图），分页拉取 `points_history`                                                           |
| Sub2API          | 新增 `Usage summary`（Balance + Today/All time 的 requests 与 tokens，副文本为花费）                                                                                                                              |
| IBM Bob          | `Bobcoin usage` 逐团队行（`instanceName · teamName`、`used / limit Bobcoins`、套餐副文本），数据来自 `teams/{id}/users/{userID}` 逐人预算端点                                                                        |
| MiMo             | 分组改名 `Credits`，`Balance` 行按 `balanceDetail` 拼 `¥X (Paid: ¥Y / Granted: ¥Z)`                                                                                                                               |
| ZoomMate         | 明细收敛为 `Credit history`（Today / 30d credits / Pace + `Daily credits` 柱状图），余额与周期交由主窗口承载                                                                                                      |
| Amp              | `Monthly allowances` 补 Orb 行（`< 1h` / `Nh` + a1.small-equivalent 副文本），`Credits` 的 Individual 补副文本                                                                                                    |
| Codex            | `wham/usage` 的 credits 节点 → 费用卡（币种 `Credits`、周期 `Extra usage`）                                                                                                                                       |

本轮已完成（元数据对齐）：把 61 家服务商的窗口标签、泳道顺序、默认开关逐条对照源工程 Swift 描述符校准——`windowLabelsFor` 集中登记标签表（Codex 的 Primary/Secondary 改为 Session/Weekly；Kimi 编码版按 `primary=.weekly` 绑定把 7 天池换到主窗口；ClinePass 的月度额度从附加窗口提升为第三窗口；Synthetic 按插件 `synthetic.js` 的具名泳道 rollingFiveHourLimit / weeklyTokenLimit / search.hourly 落位并回退扫描配额数组；`isDefaultEnabledProvider` 仅 Codex 默认开启、`isPrimaryProvider` 为 Claude/Codex）；标签在 AppStore 统一补齐（缓存回放与刷新成功后各一次），服务商显式标签优先不被覆盖。

本轮已完成（两条凭证线并存）：恢复网页 Cookie / OAuth 网页登录整条线（Claude 网页会话、Codex PKCE + refresh 续期、Perplexity / Manus / MiMo / Mistral / T3 Chat / Qoder / Muse / Abacus / Command Code / LongCat / ZoomMate / Notion / OpenCode、Groq 会话），与新增的 API Key 服务商（V0 / Amp / Azure OpenAI / Ollama / Copilot / Bedrock）并存；ClawRouter / OpenCode Go 保留双模式（Cookie 或 API Key）；`ProviderAccount` 同时承载 refreshToken 与 extraConfig。

待办（按优先级）：

1. **泳道门控与明细行**：
   - `primaryBindingQuotaLanes`（Claude/Chutes/ZenMux/z.ai/CommandCode 为 `.secondary`，ClinePass/Doubao/阿里云百炼为 `.secondary + .tertiary`）：已在本轮落地（见上「主/次/第三泳道的映射与标签核对」小节）；桌面小组件的 hero 泳道选择（`WidgetTilePlan`：在「主 + 绑定泳道」里取剩余最少的一条当大号数字）也已接入——`widgetHeroLane` 纯函数 + 卡片行 `lane` 标注，本地单测覆盖。
   - `widgetSelectable: false`（如 Doubao / xAI / Perplexity / CommandCode 等 44 家）已接入：设置页候选列表过滤、自动/挑选两种模式的数据行过滤、旧挑选数据进设置页时一次性剔除。
   - `supportsCredits: true`（Codex / OpenRouter / MiMo / ZoomMate / Amp / Codebuff / CommandCode）已接入 Credits 提示：详情页在费用卡不可见时按源工程 `creditsHint` 展示这块数据本来该是什么（`creditsHintFor` 逐条抄自源工程 metadata）。
   - **明细行剩余项**：2026-12-02 已补齐 Venice 网页版 Credits 与其 `Used this cycle` 进度条、HuggingFace 的 `Credits` 分组（Billing 页 HTML 余额 + 归属校验）、Poe 的 `Daily points` 图表与最近活动、IBMBob 的 `teams/{id}/users/{userID}` 逐人预算端点、MiniMax 的平台网页版配额（HTML `__NEXT_DATA__` 抓取；API Token 路径保留）。`costSummaryTitles` 复核后仍不参与过滤：移动端费用摘要始终内联，源工程的 `!costSummaryInlineEnabled` 分支不适用。仍保留：Venice 的 `Bank cap` / `Next refill` 取决于会话 JWT 是否带对应声明；HuggingFace Billing 页结构变化时只丢 `Credits`、不影响主用量；MiniMax 网页版配额依赖 `__NEXT_DATA__`，没有该结构时回退页面文本。图表已覆盖源工程 5 处 `makeChart`（Claude Admin / Groq / MiniMax / DeepSeek / ZoomMate）与 Poe 的插件图表。
2. **Bedrock 成本日线**：已接入——Cost Explorer 以 DAILY 粒度取近 30 天逐日花费（对照源工程 `fetchDailyReport` 的区间与分页保护），在详情页渲染 `Cost history` 分组柱状图（`bedrockDailyRange` / `bedrockDailyCostList` 纯函数 + 本地单测）；该查询为尽力而为，失败只丢图表不影响主结果。统计页仍走本地刷新采样（与源工程扫描 CLI 会话的统计口径不同，属已知差异）。
3. **iOS 重验证**：Android 已用 `ace build apk` 重建并在模拟器上实测桌面组件（见上表）；本轮安卓组件新增 hero 泳道 `lane` 行（`WidgetData.Item` / `WidgetRenderer`，与摘要文件字段对齐，旧摘要文件缺 `lane` 键时按空串回落），需再次 `ace build apk` 重建验证；iOS 产物仍为上一版本，需 `ace build ios` 重新构建并验证新增与恢复的服务商（iOS 侧同样没有 Form Kit，桌面组件需按 WidgetKit 另写）。
4. **鸿蒙真机再验一次卡片入口**：配置与产物已核对无误，但还没有在真机上走完「长按应用图标 → 卡片 → 添加」；若列表里看不到本应用，按本轮小节里的方法重装 + 重启桌面再试。

仍明确不迁移（桌面专属 / CLI 探测 / HTML 抓取）：Windsurf、Sakana、Replicate、TypeSafe、Helmcode、StepFun、QwenCloud、Alibaba Token Plan、Augment、JetBrains、Antigravity、Vertex AI / Gemini、Copilot 预算页抓取、Bedrock Profile 模式、Kiro、Ollama 本地、Pi、CodeRabbit、Wayfinder、Zed。
