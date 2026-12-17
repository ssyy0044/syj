# 工具管理模块（Tool）设计与实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 本文档为设计/实施计划，只描述架构、UI、数据库与任务边界，**不包含实现代码**。

**Goal:** 完成工具管理模块的前后端分离设计：注册与维护内置/HTTP API/自定义函数工具，管理工具配置与 Function Calling 定义，支持启用/禁用/测试与运行统计展示，并在 V2 RBAC 下接入 `tool:list/create/update/delete/test` 权限码与前端权限联动。

**Architecture:** 后端 `src/modules/tool` 五件套提供 `/api/v1/tools` 8 条路由；工具以 `type` 区分 `builtin / http_api / custom_function`，`config` 与 `function_definition` 以 JSON 存储（开放式结构），运行统计 `call_count_7d / success_rate / avg_latency` 落表展示。Agent 通过配置 JSON 的 `toolIds` 逻辑引用工具，非数据库外键。前端 `/tools`、`/tools/create`、`/tools/:id` 通过 `app/src/services/tool.ts` 交互，静态原型参考 `docs/ui/v6_tools.html`。

**Tech Stack:** 后端 Python 3.13 + FastAPI + SQLAlchemy 2.0（async）+ Pydantic v2；前端 React 19 + TypeScript + Vite + React Router v7 + Tailwind + shadcn；测试 pytest + pytest-asyncio。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（权限映射、UI 权限、验收 #9/#12/#13）；`docs/PROJECT_SPEC.md`（模块基线）

## Global Constraints

- 前后端分离（PC React Web，无移动端/小程序）；后端五件套分层。
- 响应体 `{"code": 200, "message": "success", "data": ...}`；业务异常 `BizException` 返回 HTTP 200 + 业务 code。
- 所有接口默认要求登录；权限码 `tool:list / tool:create / tool:update / tool:delete / tool:test`；保留通配码 `tool:*`。
- 表结构沿用现有 `tools`，V2 不新增表、不改字段、不做迁移。
- 前端按响应体 `code` 处理 401/403；无权限按钮隐藏或禁用；Mock 模式返回超管/全量权限。
- 本阶段只产出文档，不编写实现代码。

## Review Focus

- **工具名称唯一**：创建同名工具或更新名称为已存在名称均返回 `44001`；不存在返回 `44002`；更新/启停/测试/删除不存在 ID 均返回 `44002` 而非 500。（Task 1 / 测试 `test_duplicate_tool_name_rejected`、`test_update_duplicate_tool_name_rejected`、`test_tool_not_found_returns_44002`）
- **启停状态幂等**：对已启用工具再次启用、已禁用工具再次禁用保持成功且不改变其他字段；测试不改变启用状态（测试只返回结果与延迟）。（Task 2 / 测试 `test_enable_disable_idempotent`、`test_test_tool_does_not_change_status`）
- **测试输入输出契约**：`test` 接口接收 `{input: dict}`，返回 `{success, output?, error?, latency_ms}`；执行异常必须包装为 `success=false` + error，不抛 500 泄露堆栈。（Task 2 / 测试 `test_tool_test_failure_returns_structured_error`）
- **Function Calling 定义与配置 JSON 原样往返**：`config`、`function_definition` 存入与返回保持 JSON 结构一致，`None` 更新不覆盖，空对象可清空。（Task 1 / 测试 `test_json_fields_round_trip`）
- **权限边界**：`operator` 可 list/create/update/test，不可 delete；`viewer` 仅 list（含详情）；`tool:update` 同时覆盖更新、启用、禁用。（Task 3、Task 4 / 测试 `test_tool_permission_matrix`）

---

## 一、模块范围

- 工具列表（分页/关键词搜索）、详情、注册、更新、删除。
- 启用/禁用状态切换；工具调用测试（返回成功/失败、输出、错误、耗时）。
- 运行统计字段展示（近 7 天调用次数、成功率、平均延迟；本期为存储值展示，不实现实时统计任务）。
- 权限接入与前端按钮控制。

非范围：真实工具执行引擎（HTTP 调用/内置工具/受限自定义函数沙箱）、统计采集任务、Agent 运行时编排工具调用、工具版本管理。

## 二、架构设计

### 2.1 后端结构

| 层 | 文件 | 职责 |
|---|---|---|
| API | `src/modules/tool/api.py` | `/api/v1/tools` 8 条路由；挂载 `require_permission`；创建记录 `created_by` |
| Service | `src/modules/tool/service.py` | 名称唯一 `44001`、不存在 `44002`、非 None 更新、启停状态、测试执行与结果包装 |
| Repository | `src/modules/tool/repository.py` | `BaseRepository[Tool]`、按名称/分页查询 |
| Model | `src/modules/tool/model.py` | ORM `Tool` → 表 `tools` |
| Schema | `src/modules/tool/schema.py` | `FunctionDefinitionSchema`、`ToolCreate/Update/Read`、`ToolTestRequest/Response` |

### 2.2 接口清单与权限

| 方法与路径 | 说明 | 所需权限 | 请求/响应要点 |
|---|---|---|---|
| `GET /api/v1/tools` | 工具列表 | `tool:list` | `PageResult<ToolRead>` |
| `GET /api/v1/tools/{tool_id}` | 工具详情 | `tool:list` | `ToolRead` |
| `POST /api/v1/tools` | 注册工具 | `tool:create` | Body：`name`、`description?`、`type`、`config?`、`function_definition?`；初始 `status=disabled` |
| `PUT /api/v1/tools/{tool_id}` | 更新工具 | `tool:update` | `name/description/config/function_definition` 可选；`type` 创建后不可变 |
| `POST /api/v1/tools/{tool_id}/enable` | 启用工具 | `tool:update` | 置 `status=enabled`，返回 `ToolRead` |
| `POST /api/v1/tools/{tool_id}/disable` | 禁用工具 | `tool:update` | 置 `status=disabled`，返回 `ToolRead` |
| `POST /api/v1/tools/{tool_id}/test` | 调用工具测试 | `tool:test` | Body：`input: dict`；返回 `{success, output?, error?, latency_ms}` |
| `DELETE /api/v1/tools/{tool_id}` | 删除工具 | `tool:delete` | 返回成功 bool |

### 2.3 业务规则

- 工具类型 `type`：`builtin`（内置工具）、`http_api`（HTTP API 调用）、`custom_function`（自定义函数）；创建时必填。
- 状态 `status`：`enabled / disabled / error`，新建默认 `disabled`；启用/禁用可重复调用（幂等）。
- `name` 全局唯一，创建或更新为已存在名称均返回 `44001`「工具已存在」；工具不存在 `44002`「工具不存在」。更新查重时需排除自身，避免原名保存误报。
- `config` 结构随类型变化（示例：HTTP API 的 method/url/headers/params；内置工具的参数映射）；`function_definition` 为 OpenAI Function Calling 格式（`name/description/parameters` JSON Schema）。
- 测试：接收任意 JSON 对象 `input`，返回 `success/output/error/latency_ms`；当前执行器为模拟/占位，异常包装为 `success=false`。
- 统计数据 `call_count_7d / success_rate / avg_latency` 由表字段直接返回（初始 0），不提供写接口。

## 三、UI 设计

### 3.1 页面与路由

| 页面路由 | 页面文件 | 进入权限 | 页面内受控操作 |
|---|---|---|---|
| `/tools` | `app/src/pages/tool/List.tsx` | `tool:list` | 新建 `tool:create`；编辑/启停 `tool:update`；测试 `tool:test`；删除 `tool:delete` |
| `/tools/create` | `app/src/pages/tool/Create.tsx` | `tool:create` | — |
| `/tools/:id` | `app/src/pages/tool/Detail.tsx` | `tool:list` | 编辑/启停 `tool:update`；测试 `tool:test`；删除 `tool:delete` |

### 3.2 页面结构与视觉

沿用设计规范（`#2C3E50 / #EFA47F / #1ABC9C / #F5F5F5 / #D7393B`、240px 侧边栏、12 栅格、4px 卡片、固定表头斑马纹、hover 操作、确认弹窗）；参考 `docs/ui/v6_tools.html`。

**`/tools` 列表页：**

1. 页头：标题「工具管理」+ 面包屑 + 「注册工具」按钮（`tool:create`）。
2. 工具栏：搜索（名称/描述）、类型筛选（builtin/http_api/custom_function）、状态筛选（enabled/disabled/error）。
3. 表格列：工具名称、描述、类型 badge、状态 badge、近 7 天调用次数、成功率、平均延迟（ms）、操作。
4. 操作列：测试（`tool:test`，打开测试抽屉）、编辑（`tool:update`）、启用/禁用切换（`tool:update`）、删除（`tool:delete`，确认弹窗）。
5. 加载骨架/空状态/错误重试。

**`/tools/create` 与 `/tools/:id` 详情/编辑：**

- 基本信息：名称、描述、类型（创建时选择，编辑只读）。
- 配置区按类型动态切换：
  - `http_api`：Method、URL、Headers（键值对）、Query/Path 参数、请求体模板、超时。
  - `builtin`：内置工具标识与参数映射。
  - `custom_function`：函数入口标识与参数定义。
- Function Calling 定义区：name、description、parameters JSON Schema（结构化表单或 JSON 编辑器，实时校验 JSON 合法性）。
- 统计区（详情页）：调用次数/成功率/平均延迟卡片、最近测试结果。
- 测试抽屉/面板：JSON 输入编辑器 + 执行按钮（`tool:test`）→ 展示 success/error/output/latency。

### 3.3 交互与权限

- 菜单「工具管理」按 `tool:list` 过滤；`/tools/create` 守卫 `tool:create`；页面内按钮按 3.1 控制。
- 启用/禁用切换中按钮 loading；测试输入非法 JSON 在前端拦截提示；接口失败以结构化结果展示。
- 无权限路由渲染 403 页；无权限按钮隐藏或禁用；接口 403 提示「无权限执行此操作」。
- 业务 401 由 `apiClient` 清态跳 `/login`。
- Mock 模式：`mock/tool.ts` 保持现有测试/增删改模拟，不演示 403。

## 四、数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class Tool {
      +bigint id
      +string name
      +string description
      +string type
      +string status
      +json config
      +json function_definition
      +int call_count_7d
      +decimal success_rate
      +int avg_latency
      +string created_by
      +datetime created_at
      +datetime updated_at
    }
    class FunctionDefinition {
      +string name
      +string description
      +json parameters
    }
    class HttpApiConfig {
      +string method
      +string url
      +json headers
      +json params
      +int timeout
    }
    class Agent {
      +bigint id
      +string name
      +json config
    }
    Tool "1" *-- "0..1" FunctionDefinition : function_definition JSON
    Tool "1" *-- "0..1" HttpApiConfig : config JSON(type=http_api)
    Agent "0..*" .. "0..*" Tool : 逻辑引用(config.tools.toolIds)
```

说明：`FunctionDefinition`、`HttpApiConfig` 为 JSON 内嵌值对象，非独立表；Agent 对 Tool 的引用存于 Agent `config` JSON，无外键。

### 4.2 物理模型（ER 图）

```mermaid
erDiagram
    TOOLS {
        bigint id PK "主键 自增"
        varchar name UK "工具名称 唯一"
        text description "工具描述 可空"
        varchar type "类型 builtin/http_api/custom_function"
        varchar status "状态 enabled/disabled/error 默认disabled"
        json config "工具配置 因类型而异"
        json function_definition "Function Calling 定义"
        int call_count_7d "近7天调用次数 默认0"
        decimal success_rate "成功率% 默认0"
        int avg_latency "平均延迟ms 默认0"
        varchar created_by "创建者"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    AGENTS {
        bigint id PK "主键"
        varchar name "Agent名称"
        json config "包含 tools.toolIds 逻辑引用"
    }
    TOOLS ||..o{ AGENTS : "逻辑引用 JSON"
```

### 4.3 物理表结构（`tools`）

| 字段 | 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| id | BIGINT（SQLite INTEGER） | PK, AUTO_INCREMENT | 主键 |
| name | VARCHAR(200) | NOT NULL, UNIQUE | 工具名称 |
| description | TEXT | NULL | 工具描述 |
| type | VARCHAR(50) | NOT NULL | `builtin / http_api / custom_function` |
| status | VARCHAR(50) | NOT NULL, DEFAULT `disabled` | `enabled / disabled / error` |
| config | JSON | NULL | 工具配置（结构随类型而异） |
| function_definition | JSON | NULL | OpenAI Function Calling 定义 |
| call_count_7d | INTEGER | NOT NULL, DEFAULT 0 | 近 7 天调用次数 |
| success_rate | NUMERIC(5,2) | NOT NULL, DEFAULT 0 | 成功率 % |
| avg_latency | INTEGER | NOT NULL, DEFAULT 0 | 平均延迟 ms |
| created_by | VARCHAR(100) | NULL | 创建者 |
| created_at / updated_at | DATETIME | DEFAULT now | 时间戳 |

**关系与约束：**

- `name` 数据库唯一约束 + Service 前置查重（返回 `44001`）。
- 无跨表外键；与 Agent 的关联存于 `agents.config` JSON（`agents.config.tools.enabled`、`agents.config.tools.toolIds`），删除工具不影响 Agent 配置，运行时需忽略缺失工具（后续运行时校验）。
- `config` / `function_definition` 为 JSON 文本列，SQLite 使用 TEXT 存储，MySQL 使用 JSON；不做字段级索引。
- `type` 创建后不可通过 `ToolUpdate` 修改（Schema 无该字段）。

### 4.4 Schema 数据约定

- `FunctionDefinitionSchema`：`name`（必填）、`description`（必填）、`parameters`（dict，JSON Schema）。
- `ToolCreate`：`name`、`description?`、`type`、`config?`、`function_definition?`；`ToolUpdate`：`name/description/config/function_definition` 可选。
- `ToolRead`：`id/name/description/type/status/config/function_definition/call_count_7d/success_rate/avg_latency/created_by`（`success_rate` 为 float）。
- `ToolTestRequest`：`input: dict`；`ToolTestResponse`：`success: bool`、`output?`、`error?`、`latency_ms: int = 0`。

## 五、实施任务分解（不含代码）

### Task 1：工具注册/更新规则与 JSON 字段往返

**Files:**
- Modify: `src/modules/tool/service.py`、`schema.py`、`repository.py`
- Test: `test/test_tool.py`（新增）

**Interfaces:**
- Consumes: `ToolRepository`、`BizException`
- Produces: 错误码 `44001/44002`；JSON 字段 None 不覆盖；创建初始 `status=disabled`。

- [ ] **Step 1: 写测试断言**：`test_duplicate_tool_name_rejected`；`test_update_duplicate_tool_name_rejected`（更新为已有名称返回 `44001`，原名保存不报错）；`test_tool_not_found_returns_44002`；`test_json_fields_round_trip`；`test_update_ignores_none_fields`。现有 Service 已满足项作为回归锁定用例，更新重名等真实缺口预期失败。
- [ ] **Step 2: 基线确认** 运行 `pytest test/test_tool.py -v`：已满足项通过并锁定，真实缺口用例失败。
- [ ] **Step 3: 补齐/修正 Service 与 Schema**。
- [ ] **Step 4: 运行** 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 2：启停幂等与工具测试结果契约

**Files:**
- Modify: `src/modules/tool/service.py`、`api.py`
- Test: `test/test_tool.py`

**Interfaces:**
- Consumes: Task 1 的 `ToolService`
- Produces: `enable_tool / disable_tool` 幂等；`test_tool` 返回结构化结果并记录耗时，不改变状态。

- [ ] **Step 1: 写测试断言**：`test_enable_disable_idempotent`；`test_tool_test_failure_returns_structured_error`；`test_test_tool_does_not_change_status`。现有启停/测试占位行为作为回归锁定，异常包装等真实缺口预期失败。
- [ ] **Step 2: 基线确认** 运行确认真实缺口失败。
- [ ] **Step 3: 修正状态切换与测试执行边界**（异常捕获、超时、耗时统计）。
- [ ] **Step 4: 运行** 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 3：路由权限挂载

**Files:**
- Modify: `src/modules/tool/api.py`
- Test: `test/test_rbac.py`

**Interfaces:**
- Consumes: `require_permission`（`rbac-plan.md` Task 3）
- Produces: 8 条路由按映射挂载；enable/disable 使用 `tool:update`，test 使用 `tool:test`。

- [ ] **Step 1: 写失败测试**：`test_tool_permission_matrix`（viewer 仅 GET；operator 可 create/update/test、不可 delete）。
- [ ] **Step 2: 运行** 确认失败。
- [ ] **Step 3: 挂载权限依赖**，保持路由顺序。
- [ ] **Step 4: 运行** `pytest test/test_tool.py test/test_rbac.py -v` 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 4：前端工具页面权限联动与 API 对接

**Files:**
- Modify: `app/src/pages/tool/List.tsx`、`Create.tsx`、`Detail.tsx`、`app/src/services/api/tool.ts`
- Note: `app/src/services/types/tool.ts` 为旧 camelCase 类型（当前页面未引用，实际消费 `services/api/tool.ts` 的 snake_case 类型），本次不修改并标注待清理
- Verify: `docs/ui/v6_tools.html`

**Interfaces:**
- Consumes: `usePermission()`（`rbac-plan.md` Task 9）、`toolService`
- Produces: 路由权限映射按本计划 3.1 全表：`/tools`、`/tools/:id` 为 `tool:list`，`/tools/create` 为 `tool:create`（`App.tsx` 守卫接入由 `rbac-plan.md` Task 10 统一实施，本任务核对）；按钮 `tool:create/update/delete/test` 控制；启停/测试 UI 状态。

- [ ] **Step 1: 核对缺口**（类型化配置表单、Function Calling 定义校验、测试抽屉结果展示）。
- [ ] **Step 2: 修改页面与服务类型**。
- [ ] **Step 3: 运行** `cd app && npm run lint && npm run build` 通过。
- [ ] **Step 4: 人工验收** 权限显隐与 403 行为。
- [ ] **Step 5: 提交** 单行中文摘要。

## 六、验收对照

| 验收项 | 覆盖 |
|---|---|
| 路由权限遍历（PRD #9） | RBAC 参数化测试 + Task 3 |
| viewer/operator 矩阵（#12） | Task 3 `test_tool_permission_matrix` |
| 前端路由/按钮权限（#13–#15） | Task 4 |
| 名称唯一、JSON 往返、测试结果契约 | Task 1、Task 2 |
| Mock 模式兼容（#16） | Task 4 人工验收 |

## 七、风险与依赖

- 依赖 `rbac-plan.md` 的权限基础设施与前端权限上下文。
- 工具测试执行器目前为模拟/占位逻辑，真实 HTTP API 调用需要 SSRF 防护、超时与重试、敏感 Header 掩码等安全设计，需另立计划。
- `config` 与 `function_definition` 无强 Schema 校验，前端保存非法结构可能导致运行时失败；后续可在 Schema 层按类型细化校验。
- Agent 配置 JSON 引用 `toolIds`，删除工具不会自动清理 Agent 配置；建议删除确认提示影响，运行时忽略不存在工具。
- 统计数据为静态字段，无采集任务，展示值可能长期为 0。
