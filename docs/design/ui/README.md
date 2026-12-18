# 辰光 Agent 平台 · UI 原型（Dawn Observatory）

本目录是辰光 Agent 平台的高保真静态 UI 原型，依据 `docs/prd/PROJECT_SPEC_V3.md` 与 `docs/design/**/*.md` 设计规范制作，覆盖 V3 PRD 中全部 39 个应用页面。

- 技术形态：纯 HTML + CSS + JavaScript，无构建依赖，直接双击打开即可浏览
- 文件结构：HTML、CSS、JS 完全分离；页面中不包含内联 `<style>`、内联 `<script>` 或 `style=""` 属性
- 视觉主题：淡蓝商用科技风（Dawn Observatory），不使用红 / 粉 / 另类色
- 每个页面均有对应的 2x 高清 PNG 截图（`screenshots/`，宽 2880px）

## 快速开始

1. 双击打开 [index.html](index.html) 查看原型总览（含全部页面缩略图与跳转链接）
2. 或直接打开 [pages/login.html](pages/login.html)，使用演示账号 `admin / 123456`、任意验证码登录后进入工作台
3. 页面间跳转均为真实相对链接；侧边栏、面包屑、表格行内操作、详情页快捷入口、按钮均可点击

> 建议使用 Chromium 内核浏览器（Edge / Chrome）以获得最佳显示效果。

## 目录结构

```
docs/design/ui/
├── index.html                  # 原型总览页（页面索引 + 缩略图）
├── README.md                   # 本说明
├── ChenguangAgentDesign.md     # 设计系统说明（Dawn Observatory）
├── assets/
│   ├── css/
│   │   ├── tokens.css          # 设计令牌：色阶、字体、圆角、阴影、栅格与重置
│   │   ├── shell.css           # 应用外壳：深色侧边栏、顶栏、面包屑、下拉菜单
│   │   ├── components.css      # 通用组件：面板、指标带、按钮、表格、表单、弹窗、提示等
│   │   └── pages.css           # 页面级样式：登录、看板、对话、编辑器、RBAC、403 等
│   └── js/
│       ├── shell.js            # 图标雪碧图、导航配置、页面元数据、侧边栏/顶栏渲染
│       └── app.js              # 交互逻辑：弹窗、确认框、筛选、标签页、Toast、Mock 对话等
├── pages/                      # 39 个静态页面（见下方页面清单）
└── screenshots/                # 40 张高清 PNG（39 页 + 总览页）
```

## 页面清单

| # | 页面 | HTML | 截图 | 对应路由 |
|---|------|------|------|----------|
| 00 | 原型总览 | `index.html` | `00-index.png` | — |
| 01 | 登录 | `pages/login.html` | `01-login.png` | `/login` |
| 02 | 工作台 | `pages/dashboard.html` | `02-dashboard.png` | `/` |
| 03 | Agent 管理 | `pages/agents.html` | `03-agents.png` | `/agents` |
| 04 | 创建 Agent | `pages/agent-create.html` | `04-agent-create.png` | `/agents/create` |
| 05 | Agent 详情 | `pages/agent-detail.html` | `05-agent-detail.png` | `/agents/:id` |
| 06 | Agent 对话测试 | `pages/agent-test.html` | `06-agent-test.png` | `/agents/:id/test` |
| 07 | Agent 版本历史 | `pages/agent-versions.html` | `07-agent-versions.png` | `/agents/:id/versions` |
| 08 | Agent 运行监控 | `pages/agent-monitor.html` | `08-agent-monitor.png` | `/agents/:id/monitor` |
| 09 | 模型列表 | `pages/models.html` | `09-models.png` | `/models` |
| 10 | 添加模型 | `pages/model-create.html` | `10-model-create.png` | `/models/create` |
| 11 | 模型供应商 | `pages/model-providers.html` | `11-model-providers.png` | `/models/providers` |
| 12 | 模型测试 | `pages/model-test.html` | `12-model-test.png` | `/models/:id/test` |
| 13 | Prompt 管理 | `pages/prompts.html` | `13-prompts.png` | `/prompts` |
| 14 | 创建 Prompt | `pages/prompt-create.html` | `14-prompt-create.png` | `/prompts/create` |
| 15 | Prompt 版本历史 | `pages/prompt-versions.html` | `15-prompt-versions.png` | `/prompts/:id/versions` |
| 16 | 知识库列表 | `pages/knowledge.html` | `16-knowledge.png` | `/knowledge` |
| 17 | 新建知识库 | `pages/knowledge-create.html` | `17-knowledge-create.png` | `/knowledge/create` |
| 18 | 知识库详情 | `pages/knowledge-detail.html` | `18-knowledge-detail.png` | `/knowledge/:id` |
| 19 | 文档管理 | `pages/knowledge-documents.html` | `19-knowledge-documents.png` | `/knowledge/:id/documents` |
| 20 | 分段管理 | `pages/knowledge-segments.html` | `20-knowledge-segments.png` | `/knowledge/:id/segments` |
| 21 | 检索测试 | `pages/knowledge-test.html` | `21-knowledge-test.png` | `/knowledge/:id/test` |
| 22 | 工具列表 | `pages/tools.html` | `22-tools.png` | `/tools` |
| 23 | 注册 / 创建工具 | `pages/tool-create.html` | `23-tool-create.png` | `/tools/create` |
| 24 | 工具详情 | `pages/tool-detail.html` | `24-tool-detail.png` | `/tools/:id` |
| 25 | 对话日志列表 | `pages/conversations.html` | `25-conversations.png` | `/conversations` |
| 26 | 对话详情与链路追踪 | `pages/conversation-detail.html` | `26-conversation-detail.png` | `/conversations/:id` |
| 27 | 使用统计 | `pages/analytics-usage.html` | `27-analytics-usage.png` | `/analytics` |
| 28 | 成本分析 | `pages/analytics-costs.html` | `28-analytics-costs.png` | `/analytics/costs` |
| 29 | 效果评估 | `pages/analytics-evaluation.html` | `29-analytics-evaluation.png` | `/analytics/evaluation` |
| 30 | 用户管理 | `pages/system-users.html` | `30-system-users.png` | `/system/users` |
| 31 | 角色管理 | `pages/system-roles.html` | `31-system-roles.png` | `/system/roles` |
| 32 | 权限管理 | `pages/system-permissions.html` | `32-system-permissions.png` | `/system/permissions` |
| 33 | API 密钥 | `pages/system-api-keys.html` | `33-system-api-keys.png` | `/system/api-keys` |
| 34 | 审计日志 | `pages/system-audit.html` | `34-system-audit.png` | `/system/audit` |
| 35 | 告警规则 | `pages/system-alerts.html` | `35-system-alerts.png` | `/system/alerts` |
| 36 | 系统配置 | `pages/system-settings.html` | `36-system-settings.png` | `/system/settings` |
| 37 | 个人信息 | `pages/profile.html` | `37-profile.png` | `/profile` |
| 38 | 个人设置 | `pages/settings.html` | `38-settings.png` | `/settings` |
| 39 | 403 无权限 | `pages/forbidden.html` | `39-forbidden.png` | `/403`（PRD 外的补充页面） |

## 可交互行为（Mock）

所有交互均在前端本地模拟，无后端请求：

- **应用外壳**：侧边栏分组展开 / 收起、移动端抽屉、顶栏通知与用户下拉菜单、全局搜索框
- **弹窗与确认框**：新建 / 编辑 / 发布 / 快照等弹窗；删除、停用、回滚等操作经统一确认框确认后以 Toast 反馈
- **列表页**：关键字搜索 + 状态 / 类型筛选（无结果时显示空状态）、分段切换
- **Agent**：对话测试支持输入并生成模拟回复（含引用与工具调用面板）、推荐问题、清空会话；详情页概览 / 配置标签切换
- **模型**：供应商“测试连接”会就地更新状态；模型测试可发送消息
- **Prompt**：创建页变量表与按默认值渲染的实时预览（静态示意）；版本页支持回滚确认
- **知识库**：文档页支持选择文件演示上传；检索测试校验查询非空并回显查询词，展示预置的带高亮与相似度条结果；分段编辑弹窗
- **工具**：工具调试弹窗点击“执行测试”后模拟加载并输出示例 JSON；创建页支持 HTTP / Function Calling 配置
- **系统管理**：用户 / 角色 / 权限 / API 密钥 / 告警规则的新建与编辑弹窗；角色权限分组分配；密钥脱敏显示与复制
- **登录**：演示账号 `admin / 123456`，验证码任意填写；点击验证码图片刷新；登录后跳转工作台

## 演示数据口径

Mock 数据与 PRD V3 保持一致，主要包括：

- 演示账号 `admin / 123456`；内置角色 `admin`（管理员）、`operator`（运营人员）、`viewer`（只读用户）与自定义角色 `content_ops`（内容运营）
- 权限码采用 `resource:action` 格式（如 `agent:publish`、`knowledge:retrieve`），支持 `*` 通配
- Agent 配置按五段式 JSON 组织：`model / prompt / rag / tools / advanced`
- 模型被 Agent 引用时删除会提示关联 Agent 的 `model_id` 置空；Prompt / Agent 版本支持发布与回滚
- 异常与危险操作统一用赭石色（`#A86A22` / `#8A5718`）表达，无红 / 粉色值
- 401 / 403 使用业务码；403 页面对应升级保护（AUTHZ-08）场景

## 截图说明

- 目录：`screenshots/`，共 40 张 PNG，均为 **2880px 宽**（1440×900 视口 @2x，全页长图）
- 命名规则：`NN-<page>.png`，编号与上方页面清单一致
- 生成方式：Playwright（Chromium / Edge 无头模式）逐页打开本地 HTML 后整页截图，截图前将侧边栏拉伸至整页高度以保持背景连续

## 设计系统

详见 [ChenguangAgentDesign.md](ChenguangAgentDesign.md)。核心令牌位于 `assets/css/tokens.css`，概览：

| 类别 | 令牌 |
|------|------|
| 主色（天青） | `#2B7DB4`，hover `#1E658F`，浅底 `#E6F1F9` |
| 深色导航（墨色） | `#0F2739`，深底 `#091A27` |
| 画面底色 | `#EDF4F9`，表面 `#FFFFFF`，描边 `#D8E4ED` |
| 成功 | `#157F78`（青绿） |
| 警示 / 危险 | `#A86A22` / `#8A5718`（赭石，替代红色） |
| 字体 | Segoe UI / Microsoft YaHei UI（正文）、Bahnschrift（数字）、Cascadia Code（代码） |
| 布局 | 侧边栏 236px、顶栏 58px、内容最大宽度 1400px |
