# 模型供应商模块（Provider）设计与实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 本文档为设计/实施计划，只描述架构、UI、数据库与任务边界，**不包含实现代码**。

**Goal:** 完成模型供应商模块的前后端分离设计：维护供应商连接信息（名称、类型、端点、密钥、连接状态），支持连接测试与关联模型计数，并在 V2 RBAC 下接入 `provider:*` 权限码与前端权限联动。

**Architecture:** 后端 `src/modules/provider` 五件套提供 `/api/v1/providers` 的 CRUD 与连接测试；供应商 1:N 关联 `models` 表（`models.provider_id`，级联删除）。前端为 `/models/providers` 页面，通过 `app/src/services/model.ts`（Mock/真实切换）调用接口，页面与按钮由 `AuthContext` 权限控制。静态原型沿用 `docs/ui/v3_models.html` 的视觉体系。

**Tech Stack:** 后端 Python 3.13 + FastAPI + SQLAlchemy 2.0（async）+ Pydantic v2；前端 React 19 + TypeScript + Vite + React Router v7 + Tailwind + shadcn；测试 pytest + pytest-asyncio。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（权限映射、UI 权限要求、验收 #9/#12/#13）；`docs/PROJECT_SPEC.md`（模块基线）

## Global Constraints

- 前后端分离（PC React Web，无移动端/小程序）；后端五件套 `model / schema / repository / service / api`。
- 接口统一响应 `{"code": 200, "message": "success", "data": ...}`；业务异常 `BizException` 返回 HTTP 200 + 业务 code。
- 所有接口默认要求登录；权限码：`provider:list / provider:create / provider:update / provider:delete / provider:test`；`is_superuser`、`*`、`资源:*` 与精确匹配生效。
- 表结构沿用现有 `model_providers`，V2 不新增表、不改字段、不做迁移。
- **SQLite 外键前置条件**：本地 `sqlite+aiosqlite` 默认未开启 `PRAGMA foreign_keys=ON`，`models.provider_id` 的 `ON DELETE CASCADE` 与 `agents.model_id` 的 `ON DELETE SET NULL` 默认不生效；实现删除供应商时必须在 Service 显式删除其下模型并将引用 Agent 的 `model_id` 置 NULL（由本模块 Service 自行实现，不依赖 `model-plan.md` Task 2），或在连接层开启 SQLite 外键（连接级 PRAGMA，不属于表结构迁移），测试夹具需覆盖级联清理与 Agent 引用置空。
- API 密钥 `api_key` 不返回给前端（响应 Schema `ProviderRead` 不含该字段）；**V2 不实现加密存储**（现状为明文/演示存储），仅约束「只写不读」，加密与密钥托管列为后续范围。
- 前端必须按响应体 `code` 处理 401/403；无权限按钮隐藏或禁用（体验优化，安全边界以后端为准）；Mock 模式不演示 403。
- 本阶段只产出文档，不编写实现代码。

## Review Focus

- **删除供应商连带模型**：删除一个已有模型关联的供应商时，`models.provider_id` 设为 `ON DELETE CASCADE`（本地 SQLite 默认未开启外键，由 Service 显式清理其下模型，并将引用这些模型的 `agents.model_id` 置 NULL）；操作前页面必须展示关联模型数（`model_count`）并二次确认，避免误删。（Task 2 / 测试 `test_delete_provider_cascades_models`）
- **密钥泄露边界**：列表、详情、创建/更新响应都不得回显 `api_key` 明文或密文；仅写入时提交。（Task 1 / 测试 `test_provider_read_never_exposes_api_key`）
- **重名与空字段更新**：创建同名供应商返回业务错误 `40001`，更新名称撞已有名称同样返回 `40001`；更新请求中 `None` 字段不得覆盖原值，`api_key` 为 `None` 或空串 `""` 均视为未修改（前端留空时不提交该字段）。（Task 1 / 测试 `test_duplicate_provider_name_rejected`、`test_update_duplicate_name_rejected`、`test_update_ignores_none_fields`、`test_update_blank_api_key_keeps_existing`）
- **关联模型计数**：列表与详情返回的 `model_count` 必须等于该供应商下模型数量（无模型为 0），删除确认弹窗依赖该值。（Task 1 / 测试 `test_provider_model_count_accurate`）
- **连接测试状态落库**：测试成功/失败需要把 `status` 更新为 `connected` / `error`，失败也返回业务响应而非 500。（Task 2 / 测试 `test_connection_test_updates_status`）
- **权限边界**：`viewer` 可查看列表与详情但创建/编辑/删除/测试均 403；`operator` 不可写供应商也不可测试连接（PRD 3.5 矩阵）。（Task 3 / 测试 `test_provider_permission_matrix`）

---

## 一、模块范围

- 供应商列表（分页/关键词搜索）、详情、创建、更新、删除。
- 连接测试：根据供应商类型调用对应探测逻辑（当前为模拟返回，后续可替换真实 SDK/HTTP 探测），更新 `status`。
- 供应商下关联模型数量统计（`model_count`）。
- 权限接入与前端按钮控制。

非范围：模型本身的管理（见 `model-plan.md`）、供应商密钥轮换审计、配额与计费。

## 二、架构设计

### 2.1 后端结构

| 层 | 文件 | 职责 |
|---|---|---|
| API | `src/modules/provider/api.py` | 路由 `/api/v1/providers`；每条路由挂载 `require_permission`；`GET /providers/{provider_id}` 用于详情 |
| Service | `src/modules/provider/service.py` | 名称查重（业务码 `40001`）、不存在校验（`40002`）、非 None 字段更新、连接测试并更新状态、组装 `model_count` |
| Repository | `src/modules/provider/repository.py` | 继承 `BaseRepository[ModelProvider]`，提供按名称查询、分页搜索、按供应商统计模型数量（供 `model_count`） |
| Model | `src/modules/provider/model.py` | ORM `ModelProvider` → 表 `model_providers` |
| Schema | `src/modules/provider/schema.py` | `ProviderCreate`、`ProviderUpdate`、`ProviderRead`（不含 `api_key`） |

依赖关系：`api → ProviderService(Depends(get_db)) → ProviderRepository → ModelProvider`；`models` 表通过 `provider_id` 外键引用供应商（模型模块 `LLMModel.provider` 为 `lazy="selectin"`）。

### 2.2 接口清单与权限

| 方法与路径 | 说明 | 所需权限（V2） | 请求/响应要点 |
|---|---|---|---|
| `GET /api/v1/providers` | 分页搜索供应商 | `provider:list` | Query：`page`、`page_size`、`keyword`；返回 `PageResult<ProviderRead>` |
| `GET /api/v1/providers/{provider_id}` | 供应商详情 | `provider:list` | 返回 `ProviderRead`（含 `model_count`） |
| `POST /api/v1/providers` | 创建供应商 | `provider:create` | Body：`name`、`type`、`endpoint`、`api_key?`、`description?`；初始 `status=disconnected` |
| `PUT /api/v1/providers/{provider_id}` | 更新供应商 | `provider:update` | Body 全可选；仅更新非 None 字段；忽略 `status` 直接修改 |
| `DELETE /api/v1/providers/{provider_id}` | 删除供应商 | `provider:delete` | 删除其下模型并将引用 Agent 的 `model_id` 置 NULL（DB `ON DELETE CASCADE`；SQLite 默认关闭外键时由 Service 显式处理） |
| `POST /api/v1/providers/{provider_id}/test` | 测试连接 | `provider:test` | 返回 `{success, message, latency_ms?}` 并更新 `status` |

### 2.3 业务规则

- `type` 枚举：`openai / anthropic / aliyun / azure / local / custom`。
- `status` 枚举：`connected / disconnected / error`；新建默认 `disconnected`；连接测试成功置 `connected`，异常置 `error`。
- `name` 业务唯一（Service 层创建与更新查重，返回 `40001`「供应商已存在」）；不存在返回 `40002`「供应商不存在」。
- `api_key` 只写不读：任何读取接口不返回；更新时 `None` 或空串 `""` 均视为未提供并保留原值（前端留空时不提交该字段）；V2 不做加密存储。
- 删除供应商：本地 SQLite 未开启外键，Service 需显式删除其下所有模型，并将引用这些模型的 `agents.model_id` 置 NULL（本模块自行实现，不依赖 `model-plan.md` Task 2），避免悬空引用；随后删除供应商记录。
- 删除供应商为危险操作：数据库外键 `ON DELETE CASCADE`（MySQL）会删除其模型，本地 SQLite 下由 Service 显式清理并置空 Agent `model_id`；前端需提示关联模型数并确认。

## 三、UI 设计

### 3.1 页面与路由

| 页面路由 | 页面文件 | 进入权限 | 原型参考 |
|---|---|---|---|
| `/models/providers` | `app/src/pages/model/Providers.tsx` | `provider:list` | `docs/ui/v3_models.html`（模型管理页签/供应商视图，沿用视觉规范） |

### 3.2 视觉与布局

沿用 `docs/design/ui/ChenguangAgentDesign.md`：主色 `#2C3E50`、强调 `#EFA47F`、辅助 `#1ABC9C`、中性 `#F5F5F5`、危险 `#D7393B`；左侧 240px 侧边栏 + 主区 12 栅格；卡片 4px 圆角/16px 内边距；表格固定表头、斑马纹 `#F9F9F9`；行尾操作按钮 hover 显示；删除为红色文字无底色。

**页面结构：**

1. 页头：标题「模型供应商」+ 面包屑「模型管理 > 供应商」+ 右侧「新建供应商」按钮（`provider:create`）。
2. 工具栏：关键词搜索（回车或 500ms 防抖）、类型筛选。
3. 数据表格列：名称、类型（badge）、端点（截断显示）、状态（`connected` 绿 / `disconnected` 灰 / `error` 红）、关联模型数、描述、操作。
4. 操作列：测试连接（`provider:test`）、编辑（`provider:update`）、删除（`provider:delete`）；无权限隐藏或禁用。
5. 新建/编辑弹窗：名称、类型下拉、端点、API Key（密码输入，不回显已存值，编辑时占位提示「留空则不修改」）、描述；blur 校验必填与 URL 格式。
6. 删除确认弹窗：展示「将同时删除该供应商下的 N 个模型」（N=`model_count`），确认按钮亮红。
7. 状态反馈：加载骨架、空状态（「暂无供应商」+ 新建入口）、错误可重试。

### 3.3 交互与权限

- 搜索：500ms 防抖，触发前取消上一次请求；分页保留。
- 行点击进入详情查看；操作按钮为行尾独立操作。
- 连接测试中按钮 loading，返回后更新该行状态；失败提示 message。
- 菜单「模型管理」改为分组/子菜单：子项「模型」（`/models`，`model:list`）与「模型供应商」（`/models/providers`，`provider:list`）；父分组显示条件 `model:list || provider:list`，仅有 `provider:list` 时点击父项直达 `/models/providers`，保证供应商用户可达。
- 无权限：无 `provider:create` 不显示「新建供应商」；无 `provider:test/update/delete` 对应操作隐藏/禁用；直接访问 `/models/providers` 无 `provider:list` 渲染 403 页。
- 业务 401 由 `apiClient` 统一清态跳转 `/login`；403 提示「无权限执行此操作」。
- Mock 模式：`app/src/services/mock/model.ts`（或供应商对应 mock）返回全量数据且不演示 403。

## 四、数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class ModelProvider {
      +bigint id
      +string name
      +string type
      +string status
      +string endpoint
      +string api_key
      +string description
      +datetime created_at
      +datetime updated_at
      +int model_count
    }
    class LLMModel {
      +bigint id
      +string name
      +string model_id
      +bigint provider_id
      +string capabilities
      +int context_length
      +string status
    }
    ModelProvider "1" --> "0..*" LLMModel : 提供(provider_id CASCADE)
```

说明：`model_count` 为响应层聚合字段（Service 统计该供应商下模型数量），非数据库列。

### 4.2 物理模型（ER 图）

```mermaid
erDiagram
    MODEL_PROVIDERS {
        bigint id PK "主键 自增"
        varchar name "供应商名称"
        varchar type "类型 openai/anthropic/aliyun/azure/local/custom"
        varchar status "状态 connected/disconnected/error 默认disconnected"
        varchar endpoint "API 端点地址"
        text api_key "API密钥 明文/演示存储 V2不加密 只写不读 可空"
        varchar description "描述 可空"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    MODELS {
        bigint id PK "主键 自增"
        bigint provider_id FK "所属供应商 CASCADE"
        varchar model_id UK "模型标识符"
        varchar name "显示名称"
    }
    MODEL_PROVIDERS ||--o{ MODELS : "拥有"
```

### 4.3 物理表结构（`model_providers`）

| 字段 | 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| id | BIGINT（SQLite INTEGER） | PK, AUTO_INCREMENT | 主键 |
| name | VARCHAR(100) | NOT NULL | 供应商名称（业务查重） |
| type | VARCHAR(50) | NOT NULL | `openai / anthropic / aliyun / azure / local / custom` |
| status | VARCHAR(50) | NOT NULL, DEFAULT `disconnected` | `connected / disconnected / error` |
| endpoint | VARCHAR(500) | NOT NULL | API 端点地址 |
| api_key | TEXT | NULL | API 密钥，现状明文/演示存储（V2 不加密），只写不读、不返回前端 |
| description | VARCHAR(500) | NULL | 描述 |
| created_at | DATETIME | DEFAULT now | 创建时间 |
| updated_at | DATETIME | DEFAULT now, ON UPDATE now | 更新时间 |

**关系与约束：**

- `models.provider_id` BIGINT NOT NULL，FK → `model_providers.id` ON DELETE CASCADE；删除供应商将删除其模型，并把引用这些模型的 `agents.model_id` 置 NULL（本地 SQLite 需 Service 显式处理或启用连接层外键 PRAGMA）。
- 未建显式唯一索引（`name` 唯一由 Service 校验）；如需并发强约束可后续迁移增加唯一索引，**V2 不做迁移**。
- `api_key` 只写不读：数据库注释沿用「加密存储」历史文案，但 V2 实际为明文/演示存储、不实现加密；任何读取接口不返回，传输仅写入；加密与密钥托管列为后续范围。

### 4.4 请求/响应数据约定（Schema）

- `ProviderCreate`：`name`（必填）、`type`（必填）、`endpoint`（必填）、`api_key?`、`description?`。
- `ProviderUpdate`：以上字段全部可选；`None` 表示不修改；`api_key` 为空串 `""` 时同样视为未提供、保留原值（前端留空不提交该字段）。
- `ProviderRead`：`id`、`name`、`type`、`status`、`endpoint`、`description`、`model_count`（默认 0）；**不含 `api_key`**。

## 五、实施任务分解（不含代码）

### Task 1：供应商 Service 规则与 Schema 校验

**Files:**
- Modify: `src/modules/provider/service.py`、`src/modules/provider/schema.py`、`src/modules/provider/repository.py`
- Test: `test/test_provider.py`（新增）

**Interfaces:**
- Consumes: `ProviderRepository.search_page/get_by_name/get_by_id`、`BizException`
- Produces: `ProviderService` 的 `create_provider / get_provider / list_providers / update_provider / delete_provider / test_connection`；`ProviderRead` 不含 `api_key` 且 `model_count` 为真实统计值；名称查重业务码 `40001`，不存在 `40002`；`ProviderRepository` 提供模型计数查询。

- [ ] **Step 1: 写测试断言**：`test_duplicate_provider_name_rejected`（同名创建返回 `40001`）；`test_update_duplicate_name_rejected`（更新为已有名称返回 `40001`）；`test_update_ignores_none_fields`（不传 `api_key` 时原密钥保留）；`test_update_blank_api_key_keeps_existing`（`api_key=""` 不覆盖旧密钥）；`test_provider_read_never_exposes_api_key`（序列化结果无 `api_key` 键）；`test_provider_model_count_accurate`（列表与详情 `model_count` 正确，无模型为 0）。现有 Service 已满足的项作为回归锁定用例，新增重名更新、空串保留、计数等真实缺口预期失败。
- [ ] **Step 2: 基线确认** 运行 `pytest test/test_provider.py -v`：已满足项通过并锁定，真实缺口用例失败。
- [ ] **Step 3: 完善 Service 与 Schema**：非 None 更新、`api_key` 空串归一为未提供、更新重名校验、读取脱敏、列表与详情返回 `model_count`（真实统计模型数量）。
- [ ] **Step 4: 运行** 上述测试全部通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 2：连接测试与删除影响

**Files:**
- Modify: `src/modules/provider/service.py`、`src/modules/provider/repository.py`
- Test: `test/test_provider.py`

**Interfaces:**
- Consumes: Task 1 的 `ProviderService`
- Produces: `test_connection(provider_id)` 更新 `status` 并返回 `{success, message, ...}`；删除供应商时清理其下模型并置空 Agent `model_id`（`model_count` 统计已归入 Task 1）。

- [ ] **Step 1: 写测试断言**：`test_connection_test_updates_status`（成功 `connected`、异常 `error` 且不抛 500）；`test_delete_provider_cascades_models`（删除后关联模型查询为空，且引用这些模型的 Agent `model_id` 为 NULL）。现有模拟连接测试行为作为回归锁定，级联清理与 Agent 引用置空在当前 SQLite 未开外键时可能失败。
- [ ] **Step 2: 基线确认** 运行确认真实缺口失败。
- [ ] **Step 3: 实现连接测试状态落库**；删除供应商时在 Service 显式删除其关联模型并将引用这些模型的 `agents.model_id` 置 NULL（本任务自行实现，不依赖 `model-plan.md` Task 2；或连接层启用 SQLite 外键 PRAGMA），确保本地 SQLite 与 MySQL 行为一致。
- [ ] **Step 4: 运行** 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 3：路由权限挂载与矩阵验收

**Files:**
- Modify: `src/modules/provider/api.py`
- Test: `test/test_rbac.py`（补充参数化路由覆盖自动包含）

**Interfaces:**
- Consumes: `src/core/permissions.py:require_permission`（来自 `rbac-plan.md` Task 3）
- Produces: 6 条路由按 `provider:list/create/update/delete/test` 挂载依赖。

- [ ] **Step 1: 写失败测试**：`test_provider_permission_matrix`（viewer 仅 GET；operator 所有写与 test 均 403；授权后放行）。
- [ ] **Step 2: 运行** 确认失败。
- [ ] **Step 3: 挂载权限依赖**，保持路由声明顺序不变。
- [ ] **Step 4: 运行** `pytest test/test_rbac.py test/test_provider.py -v` 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 4：前端页面权限联动与 API 对接

**Files:**
- Modify: `app/src/pages/model/Providers.tsx`、`app/src/services/api/model.ts`（从 `ProviderRead` 移除 `api_key`，编辑表单改为空值 + 「留空则不修改」占位提示）
- Verify: `docs/ui/v3_models.html` 原型一致性；`app/src/services/types/model.ts` 为旧 camelCase 类型（当前页面未引用），本次不修改，标注为待清理/废弃

**Interfaces:**
- Consumes: `usePermission().hasPermission`（来自 `rbac-plan.md` Task 9）、`modelService` 供应商方法
- Produces: `/models/providers` 路由权限映射 `provider:list`（`App.tsx` 守卫接入由 `rbac-plan.md` Task 10 统一实施，本任务核对）；新建/编辑/删除/测试按钮分别受 `provider:create/update/delete/test` 控制；删除确认展示 `model_count`。

- [ ] **Step 1: 核对并记录缺口**：按钮权限、错误提示、删除确认、加载/空状态；从 `api/model.ts` 的 `ProviderRead` 删除 `api_key`，页面编辑表单不再回填密钥；保存时若 `api_key` 为空串则不发送该字段（留空不修改）。
- [ ] **Step 2: 修改页面与 API 类型**（`app/src/services/api/model.ts` 为实际消费类型，旧 `services/types/model.ts` 不参与页面调用），不改变现有服务方法名与页面调用方式；菜单分组由 `rbac-plan.md` Task 10 在 `DashboardLayout.tsx` 统一实施，本任务仅核对 `/models/providers` 入口可达。
- [ ] **Step 3: 运行** `cd app && npm run lint && npm run build` 通过。
- [ ] **Step 4: 人工验收** 无权限账号菜单与页面行为符合 PRD #13–#15。
- [ ] **Step 5: 提交** 单行中文摘要。

## 六、验收对照

| 验收项 | 覆盖 |
|---|---|
| 后端路由权限遍历（PRD 3.10 #9） | `rbac-plan.md` 参数化测试 + Task 3 |
| viewer 仅查看、operator 写操作/测试 403（#12） | Task 3 `test_provider_permission_matrix` |
| 前端按钮与路由权限（#13–#15） | Task 4 |
| Mock 模式兼容（#16） | Task 4 人工验收 |
| 接口密钥不泄露、更新不覆盖 | Task 1 |
| 连接测试状态与删除级联 | Task 2 |

## 七、风险与依赖

- 依赖 `rbac-plan.md` 的 `require_permission` 与前端 `usePermission`；未完成前可先按 `provider:list` 等常量预留。
- `api_key` 当前为明文/演示存储，V2 仅做只写不读、不实现加密；密钥托管与轮换为后续范围。
- 连接测试为模拟实现（`TODO` 标记），真实探测需按 `type` 适配 SDK/HTTP，超时与重试策略后续补充。
- 删除级联会影响模型与引用该模型的 Agent（`agents.model_id` 为 `SET NULL`），前端需明确提示。
