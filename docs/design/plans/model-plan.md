# 模型管理模块（Model）设计与实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 本文档为设计/实施计划，只描述架构、UI、数据库与任务边界，**不包含实现代码**。

**Goal:** 完成大语言模型管理模块的前后端分离设计：维护模型标识、所属供应商、能力标签、上下文长度、状态、价格与默认模型，并在 V2 RBAC 下接入 `model:*` 权限码与前端权限联动；明确 `models` 表与供应商、Agent 的关系。

**Architecture:** 后端 `src/modules/model` 五件套提供 `/api/v1/models` CRUD；`models.provider_id` 外键关联供应商（CASCADE），`agents.model_id` 外键引用模型（SET NULL）；`capabilities` 以逗号分隔字符串落库，Schema 层转换为 `list[str]`，`provider_name` 由 `lazy="selectin"` 关联计算。前端页面 `/models`、`/models/create`、`/models/:id/edit`、`/models/:id/test` 通过 `app/src/services/model.ts` 与后端交互，静态原型参考 `docs/ui/v3_models.html`。

**Tech Stack:** 后端 Python 3.13 + FastAPI + SQLAlchemy 2.0（async）+ Pydantic v2；前端 React 19 + TypeScript + Vite + React Router v7 + Tailwind + shadcn；测试 pytest + pytest-asyncio。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（权限映射、UI 权限、验收 #9/#12/#13）；`docs/PROJECT_SPEC.md`（模块基线）

## Global Constraints

- 前后端分离（PC React Web，无移动端/小程序）；后端五件套分层。
- 响应体 `{"code": 200, "message": "success", "data": ...}`；业务异常 `BizException` 返回 HTTP 200 + 业务 code。
- 所有接口默认要求登录；权限码 `model:list / model:create / model:update / model:delete`；保留通配码 `model:*` 参与匹配。
- 表结构沿用现有 `models`，V2 不新增表、不改字段、不做迁移。
- **SQLite 外键前置条件**：本地 `sqlite+aiosqlite` 默认未开启 `PRAGMA foreign_keys=ON`，`agents.model_id` 的 `ON DELETE SET NULL` 默认不生效；实现删除模型时必须在 Service 显式将引用该模型的 `agents.model_id` 置 NULL，或在连接层开启 SQLite 外键（连接级 PRAGMA，不属于表结构迁移），测试夹具需覆盖该行为。
- 前端按响应体 `code` 处理 401/403；无权限按钮隐藏或禁用；Mock 模式返回超管/全量权限。
- 本阶段只产出文档，不编写实现代码。

## Review Focus

- **默认模型唯一性**：创建/更新时把某模型设为 `is_default=true`，必须先把其他默认模型置为 `false`，最终全表最多一个默认模型。（Task 1 / 测试 `test_set_default_unsets_previous`）
- **能力标签往返一致**：DB 为逗号分隔字符串，接口为 `list[str]`；空值、含空格、空数组场景不能产生 `[""]` 或多余空项。（Task 1 / 测试 `test_capabilities_round_trip`）
- **重复 `model_id`、不存在供应商与模型不存在**：分别返回 `41001`、`41002`；模型不存在（详情/更新/删除）返回 `41003`，不得抛 500。（Task 1 / 测试 `test_duplicate_model_id_rejected`、`test_create_with_missing_provider_rejected`、`test_model_not_found_returns_41003`）
- **删除模型对 Agent 的影响**：`agents.model_id` 外键 `ON DELETE SET NULL`，删除已被 Agent 引用的模型后 Agent 的 `model_id` 变为 NULL 且不报错；页面需提示影响。（Task 2 / 测试 `test_delete_model_sets_agent_reference_null`）
- **按供应商筛选分页**：`GET /models?provider_id=x` 走独立查询，`page=1`、`page_size=total`，不返回错误的空页；无 `model:list` 时 403。（Task 2、Task 3、Task 4 / 测试 `test_list_by_provider_returns_all`、`test_model_permission_matrix`）

---

## 一、模块范围

- 模型列表（分页/关键词搜索、按供应商筛选）、详情、创建、更新、删除。
- 模型属性：显示名称、模型标识（唯一）、供应商、能力标签（`function_call / vision / streaming` 等）、上下文长度、状态（`available / unavailable / rate_limited`）、输入/输出价格（每 1K tokens）、货币、是否默认、描述。
- 权限接入与前端按钮控制；模型页的权限与供应商页面分离（`model:list` vs `provider:list`）。

非范围：供应商连接管理（见 `provider-plan.md`）、真实模型推理调用、模型连通性测试后端接口（当前前端 `/models/:id/test` 使用 Mock/本地交互，无后端测试接口；PRD 映射表未列该接口）、价格汇率换算。

## 二、架构设计

### 2.1 后端结构

| 层 | 文件 | 职责 |
|---|---|---|
| API | `src/modules/model/api.py` | `/api/v1/models` 5 条路由；挂载 `require_permission`；列表支持 `provider_id` 查询参数 |
| Service | `src/modules/model/service.py` | 唯一性校验（`41001`）、供应商存在校验（`41002`）、默认模型互斥、capabilities 序列化、`provider_name` 映射 |
| Repository | `src/modules/model/repository.py` | `BaseRepository[LLMModel]`、按 `model_id` 查询、`get_default_model`、按供应商查询 |
| Model | `src/modules/model/model.py` | ORM `LLMModel` → 表 `models`；`provider` 关系 `lazy="selectin"` |
| Schema | `src/modules/model/schema.py` | `ModelCreate / ModelUpdate / ModelRead`；`capabilities` 对外为字符串数组 |

### 2.2 接口清单与权限

| 方法与路径 | 说明 | 所需权限 | 请求/响应要点 |
|---|---|---|---|
| `GET /api/v1/models` | 模型列表 | `model:list` | Query：`page`、`page_size`、`keyword`、`provider_id?`；返回 `PageResult<ModelRead>` |
| `GET /api/v1/models/{model_id}` | 模型详情 | `model:list` | 返回 `ModelRead` |
| `POST /api/v1/models` | 添加模型 | `model:create` | Body：`name`、`model_id`、`provider_id`、`capabilities[]`、`context_length`、`input_price`、`output_price`、`currency`、`is_default`、`description?` |
| `PUT /api/v1/models/{model_id}` | 更新模型 | `model:update` | 全可选；`provider_id` 与 `model_id` 不在更新字段内；`None` 不覆盖；`is_default=true` 触发互斥 |
| `DELETE /api/v1/models/{model_id}` | 删除模型 | `model:delete` | 删除后 Agent 的 `model_id` 置空（DB `SET NULL`；SQLite 默认未开外键时由 Service 显式置空） |

### 2.3 业务规则

- `model_id` 全局唯一，重复返回 `41001`；`provider_id` 不存在返回 `41002`；模型不存在返回 `41003`。
- `is_default` 全表至多一个为 true；创建/更新为 true 时自动取消其他默认。
- `capabilities` 落库为逗号分隔字符串（`String(500)`），响应转为数组；未提供/空数组存 NULL 并返回空数组。
- 状态枚举：`available / unavailable / rate_limited`，默认 `available`。
- 价格字段 `Numeric(10, 6)`，响应转 float；货币默认 `USD`。
- 删除模型不阻塞 Agent：`agents.model_id` 允许 NULL，删除时置 NULL（DB `ON DELETE SET NULL` 需 SQLite 外键开启，或由 Service 显式更新）。

## 三、UI 设计

### 3.1 页面与路由

| 页面路由 | 页面文件 | 进入权限 | 页面内受控操作 |
|---|---|---|---|
| `/models` | `app/src/pages/model/List.tsx` | `model:list` | 新建 `model:create`；编辑 `model:update`；删除 `model:delete` |
| `/models/create` | `app/src/pages/model/Create.tsx` | `model:create` | — |
| `/models/:id/edit` | `app/src/pages/model/Create.tsx`（复用） | `model:update` 且 `model:list` | 保存 `model:update` |
| `/models/:id/test` | `app/src/pages/model/Test.tsx` | `model:list` | —（对话测试为页面内交互，无后端写接口） |
| `/models/providers` | `app/src/pages/model/Providers.tsx` | `provider:list`（见供应商计划） | 见 `provider-plan.md` |

### 3.2 页面结构与视觉

沿用设计规范（主色 `#2C3E50`、强调 `#EFA47F`、辅助 `#1ABC9C`、中性 `#F5F5F5`、危险 `#D7393B`；240px 侧边栏、12 栅格、卡片 4px/16px、表格斑马纹与 hover 操作、删除确认弹窗）；参考 `docs/ui/v3_models.html`。

**`/models` 列表页：**

1. 页头：标题「模型管理」+ 面包屑 + 「添加模型」按钮（`model:create`）+ 「模型供应商」入口（`provider:list` 可见）。
2. 工具栏：搜索框（名称/标识，500ms 防抖）、供应商下拉筛选、状态筛选。
3. 表格列：模型名称、模型标识、供应商、能力标签（badge：function_call / vision / streaming）、上下文长度（千 tokens 格式化）、输入/输出价格与货币、状态 badge、默认标识、操作。
4. 操作列：测试（进入 `/models/:id/test`）、编辑（`model:update`）、删除（`model:delete`，确认弹窗提示「引用该模型的 Agent 将失去模型关联」）。
5. 加载骨架、空状态（「暂无模型」+ 添加入口）、错误重试。

**`/models/create` 与 `/models/:id/edit` 表单页：**

- 分区：基本信息（名称、模型标识、供应商下拉、描述）、能力与规格（能力多选标签、上下文长度）、价格（输入/输出价格、货币、默认开关）。
- 校验：名称/标识/供应商必填；`model_id` 唯一（后端 `41001` 错误映射到字段提示）；价格为非负数；上下文长度为正整数。
- 编辑态先以 `model:list` 读取详情回填；保存需要 `model:update`。
- 无权限时不渲染页面内容，由路由守卫展示 403 页。

**`/models/:id/test` 测试页：**

- 模型信息头 + 对话输入区 + 示例 prompt 快捷按钮 + 清空会话；需要 `model:list`，不设写权限。

### 3.3 交互与权限

- 菜单「模型管理」改为分组/子菜单，包含子项「模型」（`/models`，`model:list`）与「模型供应商」（`/models/providers`，`provider:list`）；父分组在 `model:list || provider:list` 任一满足时显示，仅有 `provider:list` 时父项直达 `/models/providers`。
- 无权限操作按钮隐藏或禁用；页面 403 提示「无权限执行此操作」。
- 业务 401 由 `apiClient` 清态跳 `/login`。
- Mock 模式：`mock/model.ts` 提供现有数据与行为，不演示 403。

## 四、数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class LLMModel {
      +bigint id
      +string name
      +string model_id
      +bigint provider_id
      +string capabilities
      +int context_length
      +string status
      +decimal input_price
      +decimal output_price
      +string currency
      +bool is_default
      +string description
      +datetime created_at
      +datetime updated_at
      +string provider_name
    }
    class ModelProvider {
      +bigint id
      +string name
      +string type
      +string status
      +string endpoint
    }
    class Agent {
      +bigint id
      +string name
      +bigint model_id
      +string status
      +string version
      +json config
    }
    ModelProvider "1" --> "0..*" LLMModel : 提供
    LLMModel "0..1" <-- "0..*" Agent : 引用(model_id SET NULL)
```

说明：`provider_name` 为响应层计算字段；`capabilities` 数据库存逗号分隔字符串，接口为字符串数组；`Agent.model_id` 可空。

### 4.2 物理模型（ER 图）

```mermaid
erDiagram
    MODEL_PROVIDERS {
        bigint id PK "主键"
        varchar name "供应商名称"
        varchar type "供应商类型"
        varchar status "连接状态"
        varchar endpoint "API端点"
    }
    MODELS {
        bigint id PK "主键 自增"
        varchar name "模型显示名称"
        varchar model_id UK "模型标识符 如 gpt-4"
        bigint provider_id FK "所属供应商 CASCADE"
        varchar capabilities "能力标签 逗号分隔"
        int context_length "上下文窗口 默认4096"
        varchar status "状态 默认available"
        decimal input_price "输入价格/1K tokens 默认0"
        decimal output_price "输出价格/1K tokens 默认0"
        varchar currency "货币 默认USD"
        boolean is_default "是否默认模型 默认false"
        text description "模型描述"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    AGENTS {
        bigint id PK "主键"
        varchar name "Agent名称"
        bigint model_id FK "关联模型 可空 SET NULL"
        varchar status "状态"
        varchar version "版本号"
    }
    MODEL_PROVIDERS ||--o{ MODELS : "拥有"
    MODELS |o--o{ AGENTS : "被引用"
```

### 4.3 物理表结构（`models`）

| 字段 | 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| id | BIGINT（SQLite INTEGER） | PK, AUTO_INCREMENT | 主键 |
| name | VARCHAR(100) | NOT NULL | 模型显示名称 |
| model_id | VARCHAR(100) | NOT NULL, UNIQUE | 模型标识符（如 `gpt-4o`） |
| provider_id | BIGINT | NOT NULL, FK → `model_providers.id` ON DELETE CASCADE | 所属供应商 |
| capabilities | VARCHAR(500) | NULL | 逗号分隔标签：`function_call,vision,streaming` |
| context_length | INTEGER | NOT NULL, DEFAULT 4096 | 上下文窗口大小 |
| status | VARCHAR(50) | NOT NULL, DEFAULT `available` | `available / unavailable / rate_limited` |
| input_price | NUMERIC(10,6) | NOT NULL, DEFAULT 0 | 输入价格（每 1K tokens） |
| output_price | NUMERIC(10,6) | NOT NULL, DEFAULT 0 | 输出价格（每 1K tokens） |
| currency | VARCHAR(10) | NOT NULL, DEFAULT `USD` | 货币单位 |
| is_default | BOOLEAN | NOT NULL, DEFAULT false | 是否默认模型（业务层保证唯一） |
| description | TEXT | NULL | 描述 |
| created_at / updated_at | DATETIME | DEFAULT now | 时间戳 |

**关系与约束：**

- `provider_id` → `model_providers.id`，删除供应商级联删除其模型。
- `agents.model_id` → `models.id` ON DELETE SET NULL；删除模型不删除 Agent。
- `is_default` 唯一性为业务规则（Service 维护），数据库无部分唯一索引；并发场景后续可加事务/约束，**V2 不做迁移**。
- `capabilities` 无规范化子表，保持 JSON/字符串灵活存储现状。

### 4.4 Schema 数据约定

- `ModelCreate`：`name`、`model_id`、`provider_id` 必填；`capabilities: string[] = []`；`context_length = 4096`；`input_price = 0`、`output_price = 0`、`currency = "USD"`、`is_default = false`、`description?`。
- `ModelUpdate`：`name / capabilities / context_length / status / input_price / output_price / currency / is_default / description` 可选；不含 `model_id` 与 `provider_id`。
- `ModelRead`：`id / name / model_id / provider_id / provider_name / capabilities / context_length / status / input_price / output_price / currency / is_default / description`（`input_price/output_price` 为 float，`capabilities` 为数组）。

## 五、实施任务分解（不含代码）

### Task 1：模型 Service 规则与 Schema 转换

**Files:**
- Modify: `src/modules/model/service.py`、`src/modules/model/schema.py`、`src/modules/model/repository.py`
- Test: `test/test_model.py`（新增）

**Interfaces:**
- Consumes: `ProviderRepository.get_by_id`、`ModelRepository.get_by_model_id/get_default_model/search_page/get_by_provider`、`BizException`
- Produces: `create_model / get_model / list_models / update_model / delete_model`；错误码 `41001/41002/41003`；`capabilities` 与 `provider_name` 双向映射。

- [ ] **Step 1: 写测试断言**：`test_duplicate_model_id_rejected`（`41001`）；`test_create_with_missing_provider_rejected`（`41002`）；`test_model_not_found_returns_41003`（详情/更新/删除不存在模型均返回 `41003`，不抛 500）；`test_set_default_unsets_previous`；`test_capabilities_round_trip`（空数组、含空格标签不产生空元素）；`test_update_ignores_none_fields`。现有 Service 已满足的项作为回归锁定用例，真实缺口预期失败。
- [ ] **Step 2: 基线确认** 运行 `pytest test/test_model.py -v`：已满足项通过并锁定，真实缺口用例失败。
- [ ] **Step 3: 实现/修正规则**：默认互斥、能力标签序列化清洗、字段映射。
- [ ] **Step 4: 运行** 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 2：列表筛选与删除影响

**Files:**
- Modify: `src/modules/model/service.py`、`src/modules/model/repository.py`
- Test: `test/test_model.py`

**Interfaces:**
- Consumes: Task 1 的 `ModelService`
- Produces: 按 `provider_id` 查询返回完整列表的分页结果；删除模型后 Agent 引用置空。

- [ ] **Step 1: 写测试断言**：`test_list_by_provider_returns_all`；`test_delete_model_sets_agent_reference_null`。
- [ ] **Step 2: 基线确认** 运行确认筛选分页行为（现有实现已支持）与删除引用置空（SQLite 未开外键时失败）的真实结果。
- [ ] **Step 3: 修正筛选分页语义与删除路径**：删除模型时在 Service 显式将引用该模型的 Agent `model_id` 置 NULL（或启用连接层 SQLite 外键 PRAGMA），确保本地 SQLite 与 MySQL 行为一致。
- [ ] **Step 4: 运行** 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 3：路由权限挂载

**Files:**
- Modify: `src/modules/model/api.py`
- Test: `test/test_rbac.py`

**Interfaces:**
- Consumes: `require_permission`（`rbac-plan.md` Task 3）
- Produces: 5 条路由按 `model:list / model:create / model:update / model:delete` 挂载。

- [ ] **Step 1: 写失败测试**：`test_model_permission_matrix`（viewer 仅 GET；operator 写操作 403；`model:*` 放行全部）。
- [ ] **Step 2: 运行** 确认失败。
- [ ] **Step 3: 挂载权限依赖**，保持路由顺序与响应结构不变。
- [ ] **Step 4: 运行** `pytest test/test_rbac.py test/test_model.py -v` 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 4：前端模型页面权限联动与 API 类型

**Files:**
- Modify: `app/src/pages/model/List.tsx`、`Create.tsx`、`Test.tsx`、`app/src/services/api/model.ts`
- Note: `app/src/services/types/model.ts` 为旧 camelCase 类型（当前页面未引用，实际消费 `services/api/model.ts` 的 snake_case 类型），本次不修改并标注待清理
- Verify: `docs/ui/v3_models.html`

**Interfaces:**
- Consumes: `usePermission()`（`rbac-plan.md` Task 9）、`modelService`
- Produces: 路由权限映射按本计划 3.1 全表：`/models`、`/models/:id/test` 为 `model:list`，`/models/create` 为 `model:create`，`/models/:id/edit` 为 `model:update && model:list`（`App.tsx` 守卫接入与 `DashboardLayout.tsx` 菜单分组均由 `rbac-plan.md` Task 10 统一实施，本任务仅核对）；按钮 `model:create/update/delete` 控制；删除确认提示 Agent 影响。

- [ ] **Step 1: 核对缺口** 按 3.1 页面清单记录按钮权限与状态缺失。
- [ ] **Step 2: 修改页面与服务类型**，字段与 `ModelRead` 对齐；菜单分组由 `rbac-plan.md` Task 10 在 `DashboardLayout.tsx` 统一实施，本任务仅核对 `/models` 与 `/models/providers` 入口可达。
- [ ] **Step 3: 运行** `cd app && npm run lint && npm run build` 通过。
- [ ] **Step 4: 人工验收** 菜单过滤、路由 403、按钮显隐。
- [ ] **Step 5: 提交** 单行中文摘要。

## 六、验收对照

| 验收项 | 覆盖 |
|---|---|
| 路由权限遍历与 `model:*` 通配（PRD #6/#7/#9） | Task 3 + RBAC 参数化测试 |
| viewer/operator 矩阵（#12） | Task 3 |
| 前端 `/models*` 路由、按钮权限（#13–#15） | Task 4 |
| Mock 模式兼容（#16） | Task 4 人工验收 |
| 默认模型唯一、能力标签、错误码 | Task 1 |
| 删除模型对 Agent 的 SET NULL 行为 | Task 2 |

## 七、风险与依赖

- 依赖 `rbac-plan.md` 的权限基础设施与前端权限上下文。
- `capabilities` 逗号分隔字符串缺少强校验，标签含逗号会被拆分；本期按现有约定（标签不含逗号），后续如需要可改 JSON 列（属迁移范围外）。
- 默认模型唯一性仅 Service 层保证，并发创建/更新可能产生多个默认；如需强约束后续增加事务锁或部分唯一索引。
- 前端 `/models/:id/test` 无对应后端接口，依赖 Mock/本地模拟；后端模型调用能力不在本期交付。
- 本地 SQLite 默认未开启外键约束，`agents.model_id` 的 `ON DELETE SET NULL` 需在 Service 显式处理或连接层开启 `PRAGMA foreign_keys=ON`；测试夹具需覆盖，避免测试误判或生产（MySQL）与本地行为不一致。
