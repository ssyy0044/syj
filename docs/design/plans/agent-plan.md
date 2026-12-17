# Agent 模块设计与实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 本文档为设计/实施计划，只描述架构、UI、数据库与任务边界，**不包含实现代码**。

**Goal:** 完成 Agent 管理模块的前后端分离设计：管理 Agent 基本信息、类型、关联模型与 JSON 配置（模型参数、Prompt、RAG、工具、高级设置），支持启动/停止、发布版本快照、版本历史与回滚，并在 V2 RBAC 下接入 `agent:list/create/update/delete/publish` 权限码与前端权限联动。

**Architecture:** 后端 `src/modules/agent` 五件套提供 `/api/v1/agents` 10 条路由；`agents.model_id` 外键引用 `models.id`（`ON DELETE SET NULL`），`agents` 1:N `agent_versions`（级联删除）；`config` 为 JSON 复合配置，其中对 Prompt（`promptTemplateId`）、知识库（`knowledgeBaseIds`）、工具（`toolIds`）的引用为逻辑引用，非数据库外键。前端 `/agents` 系列页面通过 `app/src/services/agent.ts` 交互，静态原型参考 `docs/ui/v2_agents.html`。

**Tech Stack:** 后端 Python 3.13 + FastAPI + SQLAlchemy 2.0（async）+ Pydantic v2；前端 React 19 + TypeScript + Vite + React Router v7 + Tailwind + shadcn；测试 pytest + pytest-asyncio。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（权限映射、UI 权限、验收 #9/#12/#13）；`docs/PROJECT_SPEC.md`（模块基线）

## Global Constraints

- 前后端分离（PC React Web，无移动端/小程序）；后端五件套分层。
- 响应体 `{"code": 200, "message": "success", "data": ...}`；业务异常 `BizException` 返回 HTTP 200 + 业务 code。
- 所有接口默认要求登录；权限码 `agent:list / agent:create / agent:update / agent:delete / agent:publish`；保留通配码 `agent:*` 参与匹配。
- 表结构沿用现有 `agents`、`agent_versions`，V2 不新增表、不改字段、不做迁移。
- **SQLite 外键前置条件**：本地 `sqlite+aiosqlite` 默认未开启 `PRAGMA foreign_keys=ON`。`agent_versions` 删除当前经 ORM 关系级联（`cascade="all, delete-orphan"` + `repo.delete()`）已可工作，需保持并用测试锁定、**不得改用 `delete_by_id` 绕过级联**；`agents.model_id` 的 `ON DELETE SET NULL` 在删除模型时不会自动触发，需在模型删除 Service 显式将引用 Agent 的 `model_id` 置 NULL，或在连接层开启 SQLite 外键（连接级 PRAGMA，不属于表结构迁移），测试夹具需覆盖。
- 前端按响应体 `code` 处理 401/403；无权限按钮隐藏或禁用；Mock 模式返回超管/全量权限。
- 本阶段只产出文档，不编写实现代码。

## Review Focus

- **启停状态机与业务码**：启动已运行 Agent 返回 `45002`；停止已停止 Agent 返回 `45003`；`draft`/`error` 状态可启动，发布后状态重置为 `inactive` 需手动启动；不存在返回 `45001`。（Task 2 / 测试 `test_start_stop_state_machine`、`test_publish_sets_status_inactive`）
- **发布与回滚的版本快照**：发布生成新版本号（`v0.1 → v0.2 …`）、保存当前 `config` 快照、`is_current` 唯一、记录 `published_by/published_at`；回滚仅接受本 Agent 的 `version_id`（否则 `45004`），恢复 `config/version` 并切换 current。（Task 1 / 测试 `test_publish_creates_current_version_snapshot`、`test_rollback_rejects_other_agent_version`）
- **配置 JSON 结构与嵌套字段**：`config` 包含 `model / prompt / rag / tools / advanced` 五段，创建/更新允许只传部分段；`None` 不覆盖已有段，显式对象可替换对应段；响应按 JSON 原样返回。（Task 1 / 测试 `test_agent_config_sections_round_trip`）
- **模型引用失效与非法 `model_id`**：创建/更新时传入不存在的 `model_id` 返回明确业务码 **`45005`「关联模型不存在」**；`model_id` 可为 NULL；删除模型后 Agent `model_id` 变为 NULL 仍可读取与发布。（Task 3 / 测试 `test_invalid_model_id_rejected`、`test_agent_model_id_set_null_after_model_delete`）
- **权限边界**：`operator` 可 list/create/update/publish，不可 delete；`viewer` 仅 list（含详情/版本）；启停归 `agent:update`、发布/回滚归 `agent:publish`、删除归 `agent:delete`。（Task 4、Task 5 / 测试 `test_agent_permission_matrix`）

---

## 一、模块范围

- Agent 列表（分页/关键词搜索）、详情、创建、更新、删除。
- 生命周期：启动/停止（`active / inactive`），状态枚举 `active / inactive / error / draft`。
- 版本管理：发布新版本（记录 changelog、生成配置快照）、版本列表、回滚到指定版本。
- 配置管理（JSON）：
  - `model`：`{modelId, temperature, maxTokens, topP}` 等模型调用参数；
  - `prompt`：`{systemPrompt, promptTemplateId}`；
  - `rag`：`{enabled, knowledgeBaseIds, ...}`；
  - `tools`：`{enabled, toolIds}`；
  - `advanced`：`{welcomeMessage, suggestedQuestions, ...}`。
- 权限接入与前端按钮控制。

非范围：Agent 运行时推理/对话执行、真实启动加载模型与连接、监控指标实时采集（`/agents/:id/test`、`/agents/:id/monitor` 当前为前端 Mock/本地交互，无对应后端接口）、多 Agent 编排、工作流引擎。

## 二、架构设计

### 2.1 后端结构

| 层 | 文件 | 职责 |
|---|---|---|
| API | `src/modules/agent/api.py` | `/api/v1/agents` 10 条路由；挂载 `require_permission`；创建/发布记录当前用户（`created_by/published_by`） |
| Service | `src/modules/agent/service.py` | 不存在 `45001`、已在运行 `45002`、已停止 `45003`、版本不存在 `45004`、关联模型不存在 `45005`；状态机、配置更新、版本号递增 `_next_version`、发布/回滚 current 切换 |
| Repository | `src/modules/agent/repository.py` | `AgentRepository`（分页搜索、按状态查询）、`AgentVersionRepository`（按 agent 倒序版本、`clear_current`） |
| Model | `src/modules/agent/model.py` | ORM `Agent`、`AgentVersion` |
| Schema | `src/modules/agent/schema.py` | `AgentConfigSchema`、`AgentCreate/Update/Read`、`AgentVersionRead`、`PublishRequest`、`RollbackRequest` |

### 2.2 接口清单与权限（PRD 3.4.2）

| 方法与路径 | 说明 | 所需权限 |
|---|---|---|
| `GET /api/v1/agents` | Agent 列表 | `agent:list` |
| `GET /api/v1/agents/{agent_id}` | Agent 详情 | `agent:list` |
| `GET /api/v1/agents/{agent_id}/versions` | 版本列表 | `agent:list` |
| `POST /api/v1/agents` | 创建 Agent | `agent:create` |
| `PUT /api/v1/agents/{agent_id}` | 更新 Agent | `agent:update` |
| `POST /api/v1/agents/{agent_id}/start` | 启动 Agent | `agent:update` |
| `POST /api/v1/agents/{agent_id}/stop` | 停止 Agent | `agent:update` |
| `POST /api/v1/agents/{agent_id}/publish` | 发布版本 | `agent:publish` |
| `POST /api/v1/agents/{agent_id}/rollback` | 回滚版本 | `agent:publish` |
| `DELETE /api/v1/agents/{agent_id}` | 删除 Agent | `agent:delete` |

### 2.3 业务规则

- 错误码：`45001` Agent 不存在；`45002` Agent 已在运行中；`45003` Agent 已停止；`45004` 版本不存在；`45005` 关联模型不存在（`model_id` 非空但模型记录不存在）。
- 创建：初始 `status="draft"`、`version="v0.1"`，`created_by` 记录当前用户；`type` 枚举 `conversation / tool / analysis / creative / workflow`；`model_id` 非空时校验模型存在，否则返回 `45005`。
- 更新：`name/description/type/model_id/config` 可选，`None` 不覆盖；不自动发布；`model_id` 非空时校验模型存在，否则返回 `45005`。
- 启动：`status == active` → `45002`；否则置 `active`（真实加载逻辑为预留 TODO）。
- 停止：`status == inactive` → `45003`；否则置 `inactive`。
- 发布：版本号递增（`_next_version`，失败回退 `v1.0`）；清空旧 current；写入 `AgentVersion(version, config=agent.config 快照, changelog, is_current=true, published_by, published_at)`；主表 `version` 更新、`status="inactive"`（发布后需手动启动）。
- 回滚：目标版本必须属于该 Agent；恢复 `agent.config = target.config`、`agent.version = target.version`，清空 current 后将目标 `is_current=true`；不改变 `status`。
- 版本列表按 `id` 倒序（关系 `order_by=id.desc()`）。
- 删除 Agent 级联删除其版本。

## 三、UI 设计

### 3.1 页面与路由

| 页面路由 | 页面文件 | 进入权限 | 页面内受控操作 |
|---|---|---|---|
| `/agents` | `app/src/pages/agent/List.tsx` | `agent:list` | 新建 `agent:create`；编辑/启停 `agent:update`；发布 `agent:publish`（回滚在版本页 `agent:publish`）；删除 `agent:delete` |
| `/agents/create` | `app/src/pages/agent/Create.tsx` | `agent:create` | — |
| `/agents/:id` | `app/src/pages/agent/Detail.tsx` | `agent:list` | 编辑/启停 `agent:update`；发布 `agent:publish`；删除 `agent:delete` |
| `/agents/:id/edit` | `app/src/pages/agent/Create.tsx`（复用） | `agent:update` 且 `agent:list` | 保存 `agent:update`；发布 `agent:publish` |
| `/agents/:id/test` | `app/src/pages/agent/Test.tsx` | `agent:list` | —（前端对话调试 Mock） |
| `/agents/:id/versions` | `app/src/pages/agent/Versions.tsx` | `agent:list` | 回滚 `agent:publish` |
| `/agents/:id/monitor` | `app/src/pages/agent/Monitor.tsx` | `agent:list` | —（监控 Mock） |

### 3.2 页面结构与视觉

沿用设计规范（`#2C3E50 / #EFA47F / #1ABC9C / #F5F5F5 / #D7393B`、240px 侧边栏、12 栅格、4px 卡片、固定表头斑马纹、hover 操作、确认弹窗）；参考 `docs/ui/v2_agents.html`。

**`/agents` 列表页：**

1. 页头：标题「Agent 管理」+ 面包屑 + 「新建 Agent」按钮（`agent:create`）。
2. 工具栏：搜索（名称/描述）、类型筛选（conversation/tool/analysis/creative/workflow）、状态筛选（active/inactive/error/draft）。
3. 表格列：名称、描述、类型 badge、状态 badge（active 绿 / inactive 灰 / error 红 / draft 琥珀）、关联模型、当前版本、成功率、近 7 天调用、创建者、操作。
4. 操作列：启动/停止切换（`agent:update`）、编辑（`agent:update`）、发布（`agent:publish`，弹窗填写 changelog）、版本（`agent:list`）、删除（`agent:delete` 确认弹窗）；回滚操作位于 `/agents/:id/versions` 版本页。
5. 加载骨架/空状态/错误重试。

**`/agents/create` 与 `/agents/:id/edit`（向导/分区表单）：**

- 基本信息：名称、描述、类型、关联模型（下拉，来自 `/models`；无 `model:list` 时展示已保存 `model_id` 并提示无模型列表权限）。
- 配置分段（对应 `AgentConfigSchema`）：
  - 模型参数：modelId、temperature、maxTokens、topP；
  - Prompt：systemPrompt、promptTemplateId（Prompt 下拉）；
  - 知识库：启用开关、knowledgeBaseIds 多选；
  - 工具：启用开关、toolIds 多选；
  - 高级：welcomeMessage、suggestedQuestions。
- 底部操作：保存（`agent:update` / `agent:create`）、发布（`agent:publish`，弹窗填写 changelog）。
- 编辑态需要 `agent:list` 回填详情。

**`/agents/:id` 详情页：** 头部基本信息 + 状态与启停/发布操作；配置摘要卡片；跳转测试/版本/监控/编辑入口（按权限）。

**`/agents/:id/versions` 版本页：** 版本表格（版本号、changelog、发布人、发布时间、当前标识、操作「回滚」`agent:publish` + 确认弹窗），点击查看配置快照。

**`/agents/:id/test` 与 `/agents/:id/monitor`：** 前端 Mock 交互页面，需要 `agent:list`，不设写权限。

### 3.3 交互与权限

- 菜单「Agent 管理」按 `agent:list` 过滤；create/edit 子路由按 3.1 守卫。
- 发布后提示「已发布版本 vX.Y，Agent 已停止，需手动启动」。
- 删除 Agent 确认弹窗提示版本记录一并删除；`operator` 不显示删除按钮。
- 业务 401 由 `apiClient` 清态跳 `/login`；403 提示「无权限执行此操作」。
- Mock 模式：`mock/agent.ts` 保持现有增删改查/发布/回滚/启停模拟，不演示 403。

## 四、数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class Agent {
      +bigint id
      +string name
      +string description
      +string type
      +string status
      +bigint model_id
      +json config
      +decimal success_rate
      +int call_count_7d
      +string version
      +string created_by
      +datetime created_at
      +datetime updated_at
    }
    class AgentVersion {
      +bigint id
      +bigint agent_id
      +string version
      +json config
      +string changelog
      +bool is_current
      +string published_by
      +datetime published_at
      +datetime created_at
      +datetime updated_at
    }
    class AgentConfig {
      +json model
      +json prompt
      +json rag
      +json tools
      +json advanced
    }
    class LLMModel {
      +bigint id
      +string model_id
      +string name
    }
    class Prompt {
      +bigint id
      +string name
      +string version
    }
    class KnowledgeBase {
      +bigint id
      +string name
    }
    class Tool {
      +bigint id
      +string name
      +string status
    }
    Agent "1" *-- "0..*" AgentVersion : 发布快照(CASCADE)
    Agent "1" *-- "0..1" AgentConfig : config JSON
    Agent "0..*" --> "0..1" LLMModel : model_id SET NULL
    AgentConfig "0..*" ..> "0..1" Prompt : promptTemplateId 逻辑引用
    AgentConfig "0..*" ..> "0..*" KnowledgeBase : knowledgeBaseIds 逻辑引用
    AgentConfig "0..*" ..> "0..*" Tool : toolIds 逻辑引用
```

### 4.2 物理模型（ER 图）

```mermaid
erDiagram
    AGENTS {
        bigint id PK "主键 自增"
        varchar name "Agent 名称"
        text description "描述 可空"
        varchar type "conversation/tool/analysis/creative/workflow"
        varchar status "active/inactive/error/draft 默认draft"
        bigint model_id FK "关联模型 可空 SET NULL"
        json config "Agent 完整配置"
        decimal success_rate "成功率% 默认0"
        int call_count_7d "近7天调用次数 默认0"
        varchar version "当前版本号 默认v0.1"
        varchar created_by "创建者"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    AGENT_VERSIONS {
        bigint id PK "主键 自增"
        bigint agent_id FK "所属Agent CASCADE"
        varchar version "版本号"
        json config "该版本配置快照"
        varchar changelog "变更说明 可空"
        boolean is_current "是否当前版本 默认false"
        varchar published_by "发布者"
        datetime published_at "发布时间"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    MODELS {
        bigint id PK "主键"
        varchar model_id UK "模型标识"
        varchar name "模型名称"
    }
    AGENTS ||--o{ AGENT_VERSIONS : "拥有版本"
    MODELS |o--o{ AGENTS : "被引用(model_id)"
```

### 4.3 物理表结构

**agents**

| 字段 | 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| id | BIGINT（SQLite INTEGER） | PK, AUTO_INCREMENT | 主键 |
| name | VARCHAR(200) | NOT NULL | Agent 名称 |
| description | TEXT | NULL | 描述 |
| type | VARCHAR(50) | NOT NULL | `conversation / tool / analysis / creative / workflow` |
| status | VARCHAR(50) | NOT NULL, DEFAULT `draft` | `active / inactive / error / draft` |
| model_id | BIGINT | NULL, FK → `models.id` ON DELETE SET NULL | 关联模型 |
| config | JSON | NULL | Agent 完整配置（五段） |
| success_rate | NUMERIC(5,2) | NOT NULL, DEFAULT 0 | 成功率 % |
| call_count_7d | INTEGER | NOT NULL, DEFAULT 0 | 近 7 天调用次数 |
| version | VARCHAR(50) | NOT NULL, DEFAULT `v0.1` | 当前版本号 |
| created_by | VARCHAR(100) | NULL | 创建者 |
| created_at / updated_at | DATETIME | DEFAULT now | 时间戳 |

**agent_versions**

| 字段 | 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| id | BIGINT | PK, AUTO_INCREMENT | 主键 |
| agent_id | BIGINT | NOT NULL, FK → `agents.id` ON DELETE CASCADE | 所属 Agent |
| version | VARCHAR(50) | NOT NULL | 版本号 |
| config | JSON | NULL | 该版本配置快照 |
| changelog | VARCHAR(500) | NULL | 变更说明 |
| is_current | BOOLEAN | NOT NULL, DEFAULT false | 是否当前版本（业务保证至多一个 true） |
| published_by | VARCHAR(100) | NULL | 发布者 |
| published_at | DATETIME | NULL | 发布时间 |
| created_at / updated_at | DATETIME | DEFAULT now | 时间戳 |

**关系与约束：**

- `agent_versions.agent_id` → `agents.id` ON DELETE CASCADE；版本列表默认按 `id` 倒序。
- `agents.model_id` → `models.id` ON DELETE SET NULL；删除模型不删除 Agent。
- `config` 无独立子表，Prompt/知识库/工具引用保存在 JSON 中（逻辑引用，不级联、不外键约束）。
- `is_current` 唯一性由 Service 发布/回滚流程维护；无数据库唯一索引（**V2 不做迁移**）。
- 统计数据 `success_rate / call_count_7d` 为静态字段，无采集任务。

### 4.4 Schema 数据约定

- `AgentConfigSchema`（全部可选）：`model: dict?`、`prompt: dict?`、`rag: dict?`、`tools: dict?`、`advanced: dict?`。
- `AgentCreate`：`name`、`description?`、`type`、`model_id?`、`config?`。
- `AgentUpdate`：`name / description / type / model_id / config` 均可选。
- `AgentRead`：`id / name / description / type / status / model_id / config / success_rate / call_count_7d / version / created_by / created_at / updated_at`。
- `AgentVersionRead`：`id / agent_id / version / config / changelog / is_current / published_by / published_at`。
- `PublishRequest`：`changelog: str = ""`；`RollbackRequest`：`version_id: int`。

## 五、实施任务分解（不含代码）

### Task 1：发布/回滚版本快照与配置 JSON 语义

**Files:**
- Modify: `src/modules/agent/service.py`、`schema.py`、`repository.py`
- Test: `test/test_agent.py`（新增）

**Interfaces:**
- Consumes: `AgentRepository`、`AgentVersionRepository`、`BizException`
- Produces: 错误码 `45001/45004`；发布生成唯一 current 版本快照（仅 `config`）；回滚校验 Agent 归属并恢复 `config/version`；配置分段部分合并/覆盖规则。

- [ ] **Step 1: 写测试断言**：`test_publish_creates_current_version_snapshot`；`test_rollback_rejects_other_agent_version`（`45004`）；`test_agent_config_sections_round_trip`（部分段更新不丢其他段、None 不覆盖、显式空对象可清空段）；`test_update_does_not_auto_publish`。现有 Service 已满足项作为回归锁定用例，真实缺口预期失败。
- [ ] **Step 2: 基线确认** 运行 `pytest test/test_agent.py -v`：已满足项通过并锁定，真实缺口用例失败。
- [ ] **Step 3: 修正 Service 与 Schema 配置合并逻辑**，发布/回滚在同一事务内完成 current 切换。
- [ ] **Step 4: 运行** 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 2：启停状态机与发布状态联动

**Files:**
- Modify: `src/modules/agent/service.py`
- Test: `test/test_agent.py`

**Interfaces:**
- Consumes: Task 1 的 `AgentService`
- Produces: `45002/45003` 状态校验；发布后 `status=inactive`；启停幂等语义按业务码约定实现。

- [ ] **Step 1: 写测试断言**：`test_start_stop_state_machine`（active 再启动 `45002`；inactive 再停止 `45003`；draft 可启动）；`test_publish_sets_status_inactive`；`test_versions_sorted_desc`。现有状态机与排序作为回归锁定，真实缺口预期失败。
- [ ] **Step 2: 基线确认** 运行确认真实缺口失败。
- [ ] **Step 3: 修正状态机与版本列表顺序**。
- [ ] **Step 4: 运行** 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 3：关联模型与删除行为

**Files:**
- Modify: `src/modules/agent/service.py`、`api.py`
- Test: `test/test_agent.py`

**Interfaces:**
- Consumes: `ModelRepository.get_by_id`（校验 `model_id` 存在）；**跨计划依赖 `model-plan.md` Task 2**（删除模型时显式将引用该模型的 Agent `model_id` 置 NULL；本任务不修改模型模块文件，仅验证该行为）
- Produces: 创建/更新传入不存在 `model_id` 返回 `45005`「关联模型不存在」；删除模型后 Agent `model_id=NULL` 可正常读取/发布；删除 Agent 保持 ORM 关系级联清理其版本记录（`repo.delete()`，不得改用 `delete_by_id`）。

- [ ] **Step 1: 写测试断言**：`test_agent_model_id_set_null_after_model_delete`（依赖 `model-plan.md` Task 2 的模型删除实现）；`test_delete_agent_cascades_versions`（回归锁定 ORM 级联，删除后版本记录为空）；`test_invalid_model_id_rejected`（创建与更新不存在模型均返回 `45005`）。
- [ ] **Step 2: 基线确认** 运行确认现有代码无模型存在性校验（返回 500/外键异常或成功）的真实缺口；ORM 级联删除版本应已通过并作为回归锁定；若模型删除置空尚未实现则先完成 `model-plan.md` Task 2。
- [ ] **Step 3: 补充模型存在性校验（`45005`）**；确认删除 Agent 保持 ORM 级联（不得改走 `delete_by_id`），如选择 SQL 删除则需显式删除 `agent_versions` 或启用 SQLite 外键 PRAGMA；验证删除模型路径置空 Agent `model_id`（由 `model-plan.md` Task 2 实施）。
- [ ] **Step 4: 运行** 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 4：路由权限挂载

**Files:**
- Modify: `src/modules/agent/api.py`
- Test: `test/test_rbac.py`

**Interfaces:**
- Consumes: `require_permission`（`rbac-plan.md` Task 3）、`get_current_user`（`created_by/published_by`）
- Produces: 10 条路由按 2.2 挂载；start/stop 用 `agent:update`；publish/rollback 用 `agent:publish`。

- [ ] **Step 1: 写失败测试**：`test_agent_permission_matrix`（viewer 仅 GET；operator 可 create/update/publish、不可 delete；`agent:*` 放行全部）。
- [ ] **Step 2: 运行** 确认失败。
- [ ] **Step 3: 挂载权限依赖**，保持路由顺序。
- [ ] **Step 4: 运行** `pytest test/test_agent.py test/test_rbac.py -v` 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 5：前端 Agent 页面权限联动与 API 对接

**Files:**
- Modify: `app/src/pages/agent/List.tsx`、`Create.tsx`、`Detail.tsx`、`Test.tsx`、`Versions.tsx`、`Monitor.tsx`、`app/src/services/api/agent.ts`
- Note: `app/src/services/types/agent.ts` 为旧 camelCase 类型（当前页面未引用，实际消费 `services/api/agent.ts` 的 snake_case 类型），本次不修改并标注待清理
- Verify: `docs/ui/v2_agents.html`

**Interfaces:**
- Consumes: `usePermission()`（`rbac-plan.md` Task 9）、`agentService`
- Produces: 路由权限映射按 3.1（含 `/agents/create` 与 `/agents/:id/edit`；`App.tsx` 守卫接入由 `rbac-plan.md` Task 10 统一实施，本任务核对）；按钮 `agent:create/update/publish/delete` 控制；启停切换、发布 changelog 弹窗、回滚确认、发布后提示。

- [ ] **Step 1: 核对缺口**（按钮权限、配置分区与 `AgentConfigSchema` 对齐、无 `model:list` 时模型选择降级展示）。
- [ ] **Step 2: 修改页面与服务类型**。
- [ ] **Step 3: 运行** `cd app && npm run lint && npm run build` 通过。
- [ ] **Step 4: 人工验收** 权限显隐、启停/发布/回滚交互、403 行为。
- [ ] **Step 5: 提交** 单行中文摘要。

## 六、验收对照

| 验收项 | 覆盖 |
|---|---|
| 路由权限遍历、`agent:*` 通配（PRD #7/#9） | RBAC 参数化测试 + Task 4 |
| viewer/operator 矩阵（#12） | Task 4 `test_agent_permission_matrix` |
| 前端路由/按钮权限（#13–#15） | Task 5 |
| 发布/回滚快照与状态机 | Task 1、Task 2 |
| 模型引用与级联删除 | Task 3 |
| Mock 模式兼容（#16） | Task 5 人工验收 |

## 七、风险与依赖

- 依赖 `rbac-plan.md` 的权限基础设施与前端权限上下文；`operator` 不可删除 Agent，`viewer` 不可启停。
- `config` 为无 Schema 约束的 JSON，历史/dirty 数据可能导致配置页解析失败；前端需容错并保留原始 JSON。
- 发布快照仅保存 `config`，不含 `name/description/type/model_id`；回滚也只恢复 `config/version`。若需完整快照属扩展需求，不在本期。
- 启动/停止与测试/监控缺少真实运行时后端能力（`TODO`/Mock）；`success_rate`、`call_count_7d` 无采集任务。
- 与 Prompt/知识库/工具为逻辑引用，删除关联资源不会校验或清理 Agent 配置；运行时需做存在性校验。
- 本地 SQLite 默认未开启外键约束：删除 Agent 的版本清理依赖 ORM 关系级联（现状已可用，需测试锁定且不得改用 `delete_by_id`）；`agents.model_id` 的 `ON DELETE SET NULL` 需在删除模型 Service 显式置空或连接层开启 `PRAGMA foreign_keys=ON`，否则测试与 MySQL 生产行为不一致。
- 新增 `45005` 关联模型不存在错误码为 Agent 模块自定义错误码，需同步到 `src/core/exceptions.py` 或模块内常量约定，避免魔法数字散落。
