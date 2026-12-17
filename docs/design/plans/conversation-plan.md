# 对话日志模块（Conversation）规划与现状设计计划

> **For agentic workers:** 本模块当前仅有前端页面与 Mock 数据，**后端无接口、无数据表**；`docs/prd/PROJECT_SPEC_V2.md` 明确本期不做该模块的鉴权（后端接口实现时再补权限码）。本文档记录现状设计、页面/交互与后续后端落地前的对齐事项，不包含实现代码。

**Goal:** 明确对话日志模块当前「前端 Mock 页面」的边界与设计基线，记录未来落地后端接口与数据库时的规划入口，避免与 V2 RBAC 范围混淆。

**Architecture:** 现状为前端 React 页面（`app/src/pages/conversation/`）+ 服务抽象（`app/src/services/conversation.ts` 在 Mock/API 间切换，目前真实 API 无对应后端路由）。未来若后端化，应复用 Agent 模块的会话上下文与模型调用记录，新建后端五件套与两张以上持久化实体（会话、对话轮次及轨迹），并纳入 RBAC 权限码。

**Tech Stack:** 前端 React 19 + TypeScript + Vite + React Router v7 + Tailwind + shadcn（现状）；后端候选 Python 3.13 + FastAPI + SQLAlchemy 2.0 + Pydantic v2（未实现）。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md` 2.2 非目标、3.9.1 前端路由表（`/conversations`、`/conversations/:id` 仅登录）；`docs/PROJECT_SPEC.md` 模块基线

## Global Constraints

- 本期**不新增**后端接口、数据表、权限码；`init_data.py` 不种入 `conversation:*` 权限码。
- 前端路由 `/conversations`、`/conversations/:id` 仅需登录，不控权限；直接访问不得被 403 拦截。
- 架构已确定：前后端分离（PC React Web，无移动端/小程序）；未来后端遵循五件套分层与统一响应体/`BizException` 约定。
- 前端继续支持 `VITE_USE_MOCK` 切换；Mock 模式返回超管/全量权限且不演示 403。
- 本阶段只产出文档，不编写实现代码。

## Review Focus

- **不误控权**：`/conversations` 及其详情页不得被 `PermissionGuard` 要求业务权限码；未登录仍需跳 `/login`（仅登录守卫）。（检查：路由表与 `App.tsx` 守卫配置）
- **菜单可见性**：工作台、对话日志等仅登录菜单在任意已登录账号（含 `viewer`）下均显示，不因权限为空被隐藏。（检查：`DashboardLayout` 过滤规则）
- **Mock/真实切换不破坏**：Mock 模式下页面列表、详情、筛选、分页正常；真实模式无后端路由时给出友好错误而非崩溃。
- **未来后端化预留**：若实现后端，需先定义权限码（建议资源前缀 `conversation`）并更新权限矩阵与测试，不能无权限裸奔上线。
- **轨迹数据敏感性**：对话内容可能含敏感信息，后续持久化必须明确脱敏、保留期限与访问控制；本期不落库。

---

## 一、模块范围（现状）

- 页面：`/conversations`（对话列表：搜索、按 Agent/时间/状态筛选、分页）、`/conversations/:id`（对话详情：轮次展示、Trace 轨迹、Token/耗时/成本等）。
- 前端代码：`app/src/pages/conversation/List.tsx`、`Detail.tsx`、`index.ts`；`app/src/services/conversation.ts`、`services/mock/conversation.ts`、`services/api/conversation.ts`、`services/types/conversation.ts`。
- 静态原型：`docs/ui/v7_conversations.html`（对话日志页，侧边栏/表格/分页/筛选样式体系与其他原型一致）。
- 后端：无 `src/modules/conversation` 模块、无路由、无表。

非范围（本期）：对话日志采集链路（Agent 运行时埋点）、日志存储与检索、导出、敏感信息脱敏、计费统计、权限码控制。

## 二、架构设计（现状与未来边界）

### 2.1 现状数据流

```
React 页面 (List / Detail)
  └─ conversationService（services/conversation.ts）
        ├─ VITE_USE_MOCK != 'false' → mock/conversation.ts（内存 Mock 数据，模拟延迟）
        └─ 真实模式 → services/api/conversation.ts → apiClient → 后端（当前无对应路由）
```

### 2.2 页面与路由

| 页面路由 | 页面文件 | 进入权限 | 说明 |
|---|---|---|---|
| `/conversations` | `app/src/pages/conversation/List.tsx` | 仅登录 | 对话列表、筛选、分页 |
| `/conversations/:id` | `app/src/pages/conversation/Detail.tsx` | 仅登录 | 对话轮次与 Trace 详情 |

### 2.3 未来后端化规划（待需求对齐，不纳入 V2）

- 候选后端模块：`src/modules/conversation`（model / schema / repository / service / api）。
- 候选权限码（未落地，勿提前写入种子）：`conversation:list`（列表/详情/轨迹查询）等；写入权限码目录与角色矩阵后再启用前端路由守卫。
- 与 Agent 关系：对话记录应关联 `agent_id`（逻辑引用或外键，候选 `ON DELETE SET NULL`），并保存当时 Agent 版本与模型标识以便追溯。
- 数据来源：由 Agent 运行时或 API 网关写入；本期无运行时，故不建表。

## 三、UI 设计

### 3.1 视觉规范

沿用 `docs/design/ui/ChenguangAgentDesign.md`：主色 `#2C3E50`、强调 `#EFA47F`、辅助 `#1ABC9C`、中性 `#F5F5F5`、危险 `#D7393B`；240px 侧边栏、12 栅格、卡片 4px 圆角/16px 内边距、固定表头斑马纹、hover 操作按钮；参考原型 `docs/ui/v7_conversations.html`。

### 3.2 页面结构

**`/conversations` 列表页：**

1. 页头：标题「对话日志」+ 面包屑。
2. 工具栏：关键词搜索（会话 ID / 用户 / 内容摘要）、Agent 筛选、状态筛选、时间范围。
3. 表格列：会话 ID、Agent、用户/渠道、轮次数量、状态（进行中/已完成/失败）、总 Token、耗时、开始时间、操作（查看详情）。
4. 分页器；加载/空状态/错误重试。

**`/conversations/:id` 详情页：**

- 头部：会话 ID、Agent 名称与版本、模型、状态、开始/结束时间、Token 与成本汇总。
- 对话轮次时间线：用户输入 / 助手回复气泡、引用知识库片段、工具调用记录、错误提示。
- Trace 面板：每轮耗时、模型、Token 明细、工具调用参数与结果（可折叠）。
- 返回列表按钮。

### 3.3 交互与权限

- 仅登录访问；无业务权限码；业务 401 由 `apiClient` 清态跳 `/login`。
- Mock 模式：`mock/conversation.ts` 返回内存数据并模拟网络延迟；不演示 403。
- 真实模式：后端未实现时页面请求失败应提示「服务未开放/加载失败」并支持重试，不得白屏。

## 四、数据库设计

### 4.1 概念模型（类图）

> 本期不落库。下图为未来后端化时的**候选概念模型草案**，需在需求对齐与独立 PRD 通过后定稿，不代表 V2 实现范围。

```mermaid
classDiagram
    class Conversation {
      +bigint id
      +string session_key
      +bigint agent_id
      +string agent_version
      +string user_identifier
      +string channel
      +string status
      +int turn_count
      +int total_tokens
      +datetime started_at
      +datetime ended_at
    }
    class ConversationTurn {
      +bigint id
      +bigint conversation_id
      +int turn_index
      +string role
      +text content
      +json references
      +json tool_calls
      +int prompt_tokens
      +int completion_tokens
      +int latency_ms
      +string status
      +datetime created_at
    }
    class Agent {
      +bigint id
      +string name
      +string version
    }
    Conversation "1" *-- "0..*" ConversationTurn : 包含轮次(CASCADE)
    Conversation "0..*" --> "0..1" Agent : 逻辑关联 agent_id
```

### 4.2 物理模型（ER 图）

> 本期无物理表。以下为候选草案，字段名、类型与索引需后端化前评审确定。

```mermaid
erDiagram
    CONVERSATIONS {
        bigint id PK "候选主键"
        varchar session_key "会话标识"
        bigint agent_id FK "关联Agent 候选SET NULL"
        varchar agent_version "当时Agent版本"
        varchar user_identifier "用户/渠道标识"
        varchar channel "渠道"
        varchar status "状态"
        int turn_count "轮次数量"
        int total_tokens "总Token"
        datetime started_at "开始时间"
        datetime ended_at "结束时间"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    CONVERSATION_TURNS {
        bigint id PK "候选主键"
        bigint conversation_id FK "所属会话 CASCADE"
        int turn_index "轮次序号"
        varchar role "user/assistant/system/tool"
        text content "消息内容"
        json references "知识库引用"
        json tool_calls "工具调用轨迹"
        int prompt_tokens "输入Token"
        int completion_tokens "输出Token"
        int latency_ms "耗时"
        varchar status "状态"
        datetime created_at "创建时间"
    }
    AGENTS {
        bigint id PK "主键"
        string name "Agent名称"
        string version "版本"
    }
    CONVERSATIONS ||--o{ CONVERSATION_TURNS : "包含"
    AGENTS |o--o{ CONVERSATIONS : "被关联(agent_id 可空)"
```

### 4.3 数据库结论

- **V2 本期：无新表、无迁移**（PRD 2.2 非目标：仅有前端 Mock、没有后端接口的模块）。
- 候选模型仅用于后续需求对齐讨论；确认后需补充完整字段表、索引、保留清理策略与隐私脱敏要求，并通过 Alembic 迁移。

## 五、实施任务（仅 V2 范围内）

### Task 1：确认前端仅登录可见且不误控权

**Files:**
- Verify: `app/src/App.tsx`、`app/src/layouts/DashboardLayout.tsx`、`app/src/components/PermissionGuard.tsx`
- Verify: `app/src/pages/conversation/List.tsx`、`Detail.tsx`

**Interfaces:**
- Consumes: `AuthGuard`（登录态守卫）、菜单过滤规则（`rbac-plan.md` FE-03）
- Produces: `/conversations`、`/conversations/:id` 仅要求登录；`viewer`/`operator`/`admin` 均可见菜单与页面。

- [ ] **Step 1: 核对路由** 确认 `App.tsx` 未对 `/conversations*` 套用 `PermissionGuard` 业务权限码。
- [ ] **Step 2: 核对菜单** 确认侧边栏「对话日志」不依赖 `hasPermission` 业务码，仅受登录态控制。
- [ ] **Step 3: 人工验证** 用 `viewer` 账号登录可正常进入列表与详情（Mock 模式）。
- [ ] **Step 4: 提交** 如无需改动则在验收记录中注明本轮无代码变更。

### Task 2：补充 Mock 模式回归与真实模式降级提示

**Files:**
- Verify/Modify: `app/src/services/api/conversation.ts`、`app/src/pages/conversation/*`（仅在缺失错误处理时修改）

**Interfaces:**
- Consumes: `apiClient` 统一错误处理（`rbac-plan.md` Task 8）
- Produces: Mock 模式页面完整可用；真实模式后端无接口时展示可重试错误而非崩溃。

- [ ] **Step 1: Mock 回归** `VITE_USE_MOCK=true` 下验证列表筛选、分页、详情 Trace 展示（PRD 验收 #16）。
- [ ] **Step 2: 真实模式检查** 确认无后端路由时 404/异常被页面捕获并提示。
- [ ] **Step 3: 运行** `cd app && npm run lint && npm run build` 通过。
- [ ] **Step 4: 提交** 单行中文摘要（如有改动）。

### Task 3：后续后端化前置条件登记（不实施）

**Files:**
- Reference: 本计划第三章、第四章；`docs/prd/PROJECT_SPEC_V2.md` 2.2

**Interfaces:**
- Produces: 后端化前置清单：独立 PRD、权限码（`conversation:*`）、数据保留/脱敏策略、Alembic 迁移、`init_data.py` 权限同步、对话写入链路。

- [ ] **Step 1: 在后续迭代评审中确认** 是否将本计划升级为完整实施版。
- [ ] **Step 2: 本期内不新增任何表/接口/权限码**，验收时核对 V2 变更清单无对话日志后端项。

## 六、验收对照

| 验收项 | 覆盖 |
|---|---|
| 仅登录路由不被 403 拦截（PRD #13–#15 边界） | Task 1 |
| Mock 模式页面可用（PRD #16） | Task 2 |
| V2 非目标未越界（无新表/接口/权限码） | Task 3 |

## 七、风险与依赖

- 对话日志依赖未来 Agent 运行时产生数据；在运行时之前后端化会缺少数据来源。
- 对话内容涉及用户数据与隐私，持久化前需完成脱敏、访问控制与保留期限设计。
- 现有真实 API 服务文件已存在但无后端路由，需避免误以为功能已交付；PRD 已明确本期不控权、不实现。
- 统计模块（`analytics-plan.md`）与对话日志的 Token/成本数据存在依赖关系，后续需统一数据口径。
