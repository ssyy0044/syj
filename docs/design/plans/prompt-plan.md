# Prompt 管理模块设计与实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 本文档为设计/实施计划，只描述架构、UI、数据库与任务边界，**不包含实现代码**。

**Goal:** 完成 Prompt 模板管理模块的前后端分离设计：支持模板元数据、正文、变量定义、标签与分类的维护，发布生成版本快照、查看版本历史与回滚，并在 V2 RBAC 下接入 `prompt:list/create/update/delete/publish` 权限码与前端权限联动。

**Architecture:** 后端 `src/modules/prompt` 五件套提供 `/api/v1/prompts` CRUD、发布、版本列表、回滚；`prompts` 1:N `prompt_versions`（`prompt_id` 级联删除，版本列表按 id 倒序）。`tags` 与 `variables` 以 JSON 列存储；`Prompt.variables` 定义变量结构（name/type/description/default_value/required）。前端 `/prompts`、`/prompts/create`、`/prompts/:id/edit`、`/prompts/:id/versions` 通过 `app/src/services/prompt.ts` 交互，静态原型参考 `docs/ui/v4_prompts.html`。

**Tech Stack:** 后端 Python 3.13 + FastAPI + SQLAlchemy 2.0（async）+ Pydantic v2；前端 React 19 + TypeScript + Vite + React Router v7 + Tailwind + shadcn；测试 pytest + pytest-asyncio。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（权限映射、UI 权限、验收 #9/#12/#13）；`docs/PROJECT_SPEC.md`（模块基线）

## Global Constraints

- 前后端分离（PC React Web，无移动端/小程序）；后端五件套分层。
- 响应体 `{"code": 200, "message": "success", "data": ...}`；业务异常 `BizException` 返回 HTTP 200 + 业务 code。
- 所有接口默认要求登录；权限码 `prompt:list / prompt:create / prompt:update / prompt:delete / prompt:publish`；保留通配码 `prompt:*` 参与匹配。
- 表结构沿用现有 `prompts`、`prompt_versions`，V2 不新增表、不改字段、不做迁移。
- **SQLite 外键前置条件**：本地 `sqlite+aiosqlite` 默认未开启 `PRAGMA foreign_keys=ON`，`prompt_versions.prompt_id` 的 `ON DELETE CASCADE` 默认不生效；实现删除 Prompt 时必须在 Service 显式删除其版本记录，或在连接层开启 SQLite 外键（连接级 PRAGMA，不属于表结构迁移），测试夹具需覆盖级联清理。
- 前端按响应体 `code` 处理 401/403；无权限按钮隐藏或禁用；Mock 模式返回超管/全量权限。
- 本阶段只产出文档，不编写实现代码。

## Review Focus

- **发布必须生成快照并切换当前版本**：发布时 `version` 自增、旧版本 `is_current=false`、新版本 `is_current=true` 且记录 `published_by/published_at`，主表 `content/version/status` 同步更新；失败不得留下两个 current 版本。（Task 1 / 测试 `test_publish_creates_version_and_switches_current`）
- **回滚只允许本 Prompt 的版本**：`version_id` 不存在或属于其他 Prompt 返回 `42002`，且不得修改当前 Prompt 之外的数据；回滚后主表 content/version 与目标版本一致、`is_current` 唯一。（Task 1 / 测试 `test_rollback_rejects_other_prompt_version`）
- **变量与标签 JSON 往返**：`variables` 与 `tags` 未提供时返回空数组而非 `null`，更新时 `None` 不覆盖，显式空数组可清空。（Task 1 / 测试 `test_variables_and_tags_round_trip`）
- **更新草稿后版本状态**：更新内容不自动生成版本；已发布 Prompt 更新后 `status` 与 `version` 的现有语义需保持（更新只改字段，不偷偷发布）。（Task 1 / 测试 `test_update_does_not_auto_publish`）
- **权限边界**：`viewer` 仅能读列表/详情/版本；`operator` 可 list/create/update/publish，不可 delete；`prompt:publish` 独立于 `prompt:update`，仅有 update 无 publish 时发布/回滚按钮禁用且接口 403。（Task 3、Task 4 / 测试 `test_prompt_permission_matrix`）

---

## 一、模块范围

- Prompt 列表（分页/关键词搜索）、详情、创建、更新、删除。
- 发布：基于主表当前内容创建版本快照并递增版本号（`v0.1 → v0.2 …`），填写 changelog。
- 版本列表与回滚到指定版本。
- 权限接入与前端按钮控制。

非范围：Prompt 在线调试/模型试运行（无后端接口）、Prompt 与 Agent 的强关联（Agent 配置 JSON 中以 `promptTemplateId` 逻辑引用，非外键）、版本 diff 可视化。

## 二、架构设计

### 2.1 后端结构

| 层 | 文件 | 职责 |
|---|---|---|
| API | `src/modules/prompt/api.py` | `/api/v1/prompts` 8 条路由；挂载 `require_permission`；创建/发布接收当前用户用于 `created_by/published_by`（回滚不修改发布元数据） |
| Service | `src/modules/prompt/service.py` | 不存在校验 `42001`、版本不存在 `42002`、版本号递增 `_next_version`、发布/回滚的 current 切换 |
| Repository | `src/modules/prompt/repository.py` | `BaseRepository[Prompt]`、`PromptVersionRepository`（按 prompt 查询版本、清除 current） |
| Model | `src/modules/prompt/model.py` | ORM `Prompt`、`PromptVersion` |
| Schema | `src/modules/prompt/schema.py` | `PromptCreate/Update/Read`、`PromptVariableSchema`、`PromptVersionRead`、`PublishRequest`、`RollbackRequest` |

### 2.2 接口清单与权限

| 方法与路径 | 说明 | 所需权限 | 请求/响应要点 |
|---|---|---|---|
| `GET /api/v1/prompts` | Prompt 列表 | `prompt:list` | `PageResult<PromptRead>` |
| `GET /api/v1/prompts/{prompt_id}` | Prompt 详情 | `prompt:list` | `PromptRead` |
| `GET /api/v1/prompts/{prompt_id}/versions` | 版本列表 | `prompt:list` | `PromptVersionRead[]`，id 倒序 |
| `POST /api/v1/prompts` | 创建 Prompt | `prompt:create` | Body：`name`、`description?`、`category`、`tags[]`、`content`、`variables[]`；初始 `version=v0.1`、`status=draft` |
| `PUT /api/v1/prompts/{prompt_id}` | 更新 Prompt | `prompt:update` | 全可选；`None` 不覆盖 |
| `POST /api/v1/prompts/{prompt_id}/publish` | 发布新版本 | `prompt:publish` | Body：`changelog`；生成版本、切换 current、主表 `status=published` |
| `POST /api/v1/prompts/{prompt_id}/rollback` | 回滚版本 | `prompt:publish` | Body：`version_id`；校验归属、恢复 content/version、切换 current |
| `DELETE /api/v1/prompts/{prompt_id}` | 删除 Prompt | `prompt:delete` | 级联删除版本 |

### 2.3 业务规则

- 不存在：Prompt `42001`「Prompt 不存在」，版本 `42002`「版本不存在」。
- 创建初始 `version="v0.1"`、`status="draft"`；创建者记录 `created_by`（取当前登录用户用户名）。
- 发布：`_next_version` 生成新版本；清空旧 current；写入 `PromptVersion(version, content=prompt.content, changelog, is_current=true, published_by, published_at)`；主表 `version` 更新、`status="published"`。
- 回滚：目标版本必须属于该 Prompt；更新主表 content 与 version，清空 current 后置目标 `is_current=true`；**不修改目标版本的 `published_by/published_at` 等发布元数据**，也不改变 `status`。
- 更新只修改字段，不自动发布、不生成版本；`tags/variables` 为 JSON 数组，响应统一返回数组（null → `[]`）。
- 变量类型：`string / number / boolean / text`；名称必填。

## 三、UI 设计

### 3.1 页面与路由

| 页面路由 | 页面文件 | 进入权限 | 页面内受控操作 |
|---|---|---|---|
| `/prompts` | `app/src/pages/prompt/List.tsx` | `prompt:list` | 新建 `prompt:create`；编辑 `prompt:update`；发布/回滚 `prompt:publish`；删除 `prompt:delete` |
| `/prompts/create` | `app/src/pages/prompt/Create.tsx` | `prompt:create` | — |
| `/prompts/:id/edit` | `app/src/pages/prompt/Create.tsx`（复用） | `prompt:update` 且 `prompt:list` | 保存 `prompt:update`；发布 `prompt:publish` |
| `/prompts/:id/versions` | `app/src/pages/prompt/Versions.tsx` | `prompt:list` | 回滚 `prompt:publish` |

### 3.2 页面结构与视觉

沿用设计规范（`#2C3E50 / #EFA47F / #1ABC9C / #F5F5F5 / #D7393B`、240px 侧边栏、12 栅格、4px 卡片、固定表头斑马纹、hover 操作、确认弹窗）；参考 `docs/ui/v4_prompts.html`。

**`/prompts` 列表页：**

1. 页头：标题「Prompt 管理」+ 面包屑 + 「新建 Prompt」按钮（`prompt:create`）。
2. 工具栏：搜索（名称/描述/正文关键词）、分类筛选（general / customer_service / coding 等）。
3. 表格列：名称、分类（badge）、标签、当前版本、状态（draft 灰 / published 绿）、变量数量、创建者、操作（列表接口 `PromptRead` 暂未返回时间字段，不展示更新时间列；如后续扩展 Schema 再补）。
4. 操作列：编辑（`prompt:update`）、版本历史（`prompt:list`）、发布（`prompt:publish`，弹窗填写 changelog）、删除（`prompt:delete`，确认弹窗）。
5. 加载/空状态/错误重试。

**`/prompts/create` 与 `/prompts/:id/edit`：**

- 上半区：名称、描述、分类、标签（可增删 tag）。
- 主体：正文编辑器（等宽字体、字符/行数统计、变量占位提示）、变量定义表格（名称、类型下拉、说明、默认值、必填）可增删行。
- 底部操作：保存草稿（`prompt:update` 或 `prompt:create`）、发布新版本（`prompt:publish`，弹窗填写 changelog）。
- 校验：名称与正文必填；变量名称不重复。

**`/prompts/:id/versions` 版本历史页：**

- 时间线/表格展示版本号、changelog、发布人、发布时间、是否当前版本；当前版本徽标高亮；每行「回滚到此版本」按钮（`prompt:publish`）+ 确认弹窗；点击版本查看正文快照。

### 3.3 交互与权限

- 菜单「Prompt 管理」按 `prompt:list` 过滤。
- 无权限按钮隐藏或禁用；路由进入权限不足渲染 403 页；接口 403 提示「无权限执行此操作」。
- 业务 401 由 `apiClient` 清态跳 `/login`。
- Mock 模式：`mock/prompt.ts` 保持现有版本/发布/回滚模拟行为，不演示 403。

## 四、数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class Prompt {
      +bigint id
      +string name
      +string description
      +string category
      +json tags
      +string content
      +json variables
      +string version
      +string status
      +string created_by
      +datetime created_at
      +datetime updated_at
      +list~PromptVersion~ versions
    }
    class PromptVersion {
      +bigint id
      +bigint prompt_id
      +string version
      +string content
      +string changelog
      +bool is_current
      +string published_by
      +datetime published_at
      +datetime created_at
      +datetime updated_at
    }
    class PromptVariable {
      +string name
      +string type
      +string description
      +string default_value
      +bool required
    }
    Prompt "1" *-- "0..*" PromptVersion : 版本快照(CASCADE)
    Prompt "1" *-- "0..*" PromptVariable : variables JSON 内嵌
```

### 4.2 物理模型（ER 图）

```mermaid
erDiagram
    PROMPTS {
        bigint id PK "主键 自增"
        varchar name "Prompt 名称"
        varchar description "描述 可空"
        varchar category "分类 默认general"
        json tags "标签数组"
        text content "Prompt 正文"
        json variables "变量定义数组"
        varchar version "当前版本号 默认v0.1"
        varchar status "状态 draft/published 默认draft"
        varchar created_by "创建者"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    PROMPT_VERSIONS {
        bigint id PK "主键 自增"
        bigint prompt_id FK "所属Prompt CASCADE"
        varchar version "版本号"
        text content "该版本内容快照"
        varchar changelog "变更说明 可空"
        boolean is_current "是否当前版本 默认false"
        varchar published_by "发布者"
        datetime published_at "发布时间"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    PROMPTS ||--o{ PROMPT_VERSIONS : "拥有版本"
```

### 4.3 物理表结构

**prompts**

| 字段 | 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| id | BIGINT（SQLite INTEGER） | PK, AUTO_INCREMENT | 主键 |
| name | VARCHAR(200) | NOT NULL | Prompt 名称 |
| description | VARCHAR(500) | NULL | 描述 |
| category | VARCHAR(50) | NOT NULL, DEFAULT `general` | 分类 |
| tags | JSON | NULL | 标签数组（响应 null → []） |
| content | TEXT | NOT NULL | Prompt 正文 |
| variables | JSON | NULL | 变量定义数组 |
| version | VARCHAR(50) | NOT NULL, DEFAULT `v0.1` | 当前版本号 |
| status | VARCHAR(50) | NOT NULL, DEFAULT `draft` | `draft / published` |
| created_by | VARCHAR(100) | NULL | 创建者 |
| created_at / updated_at | DATETIME | DEFAULT now | 时间戳 |

**prompt_versions**

| 字段 | 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| id | BIGINT | PK, AUTO_INCREMENT | 主键 |
| prompt_id | BIGINT | NOT NULL, FK → `prompts.id` ON DELETE CASCADE | 所属 Prompt |
| version | VARCHAR(50) | NOT NULL | 版本号 |
| content | TEXT | NOT NULL | 该版本内容快照 |
| changelog | VARCHAR(500) | NULL | 变更说明 |
| is_current | BOOLEAN | NOT NULL, DEFAULT false | 是否当前版本（业务保证至多一个 true） |
| published_by | VARCHAR(100) | NULL | 发布者 |
| published_at | DATETIME | NULL | 发布时间 |
| created_at / updated_at | DATETIME | DEFAULT now | 时间戳 |

**关系与约束：**

- `prompt_versions.prompt_id` → `prompts.id` ON DELETE CASCADE；删除 Prompt 级联删除全部版本。
- 版本列表默认按 `id` 倒序（`Prompt.versions` 关系 `order_by=id.desc()`）。
- `is_current` 唯一性由 Service 发布/回滚流程保证；无数据库唯一索引（**V2 不做迁移**）。
- `tags`、`variables` 为 JSON 列，不设子表；变量结构属于接口契约（Schema `PromptVariableSchema`）。

### 4.4 Schema 数据约定

- `PromptVariableSchema`：`name`（必填）、`type`（默认 `string`；`string/number/boolean/text`）、`description`（默认空串）、`default_value?`、`required`（默认 true）。
- `PromptCreate`：`name`、`description?`、`category="general"`、`tags=[]`、`content`、`variables=[]`。
- `PromptUpdate`：所有字段可选。
- `PromptRead`：`id / name / description / category / tags / content / variables / version / status / created_by`。
- `PromptVersionRead`：`id / prompt_id / version / content / changelog / is_current / published_by / published_at`。
- `PublishRequest`：`changelog: str = ""`；`RollbackRequest`：`version_id: int`。

## 五、实施任务分解（不含代码）

### Task 1：Prompt 发布、回滚与 JSON 字段语义

**Files:**
- Modify: `src/modules/prompt/service.py`、`src/modules/prompt/schema.py`、`src/modules/prompt/repository.py`
- Test: `test/test_prompt.py`（新增）

**Interfaces:**
- Consumes: `PromptRepository`、`PromptVersionRepository`、`BizException`
- Produces: 错误码 `42001/42002`；发布生成新版本并唯一 current；回滚校验版本归属；tags/variables 统一数组响应。

- [ ] **Step 1: 写测试断言**：`test_publish_creates_version_and_switches_current`；`test_rollback_rejects_other_prompt_version`；`test_rollback_does_not_change_published_metadata`；`test_variables_and_tags_round_trip`（null 返回 []，None 更新不覆盖，空数组可清空）；`test_update_does_not_auto_publish`。现有 Service 已满足的项作为回归锁定用例，真实缺口预期失败。
- [ ] **Step 2: 基线确认** 运行 `pytest test/test_prompt.py -v`：已满足项通过并锁定，真实缺口用例失败。
- [ ] **Step 3: 修正 Service 与 Schema 映射**，保证发布/回滚的事务内 current 唯一。
- [ ] **Step 4: 运行** 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 2：版本列表与删除级联

**Files:**
- Modify: `src/modules/prompt/service.py`、`src/modules/prompt/repository.py`
- Test: `test/test_prompt.py`

**Interfaces:**
- Consumes: Task 1 的 `PromptService`
- Produces: 版本列表按版本记录 `id` 倒序返回；删除 Prompt 后版本记录被清理（Service 显式删除或 SQLite 外键启用）。

- [ ] **Step 1: 写测试断言**：`test_versions_sorted_desc`；`test_delete_prompt_cascades_versions`。
- [ ] **Step 2: 基线确认** 运行确认排序行为（现有实现）与版本清理（SQLite 未开外键时失败）的真实结果。
- [ ] **Step 3: 实现/修正查询与删除行为**：删除 Prompt 时在 Service 显式删除其 `prompt_versions`（或启用连接层 SQLite 外键 PRAGMA），确保本地与 MySQL 行为一致。
- [ ] **Step 4: 运行** 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 3：路由权限挂载

**Files:**
- Modify: `src/modules/prompt/api.py`
- Test: `test/test_rbac.py`

**Interfaces:**
- Consumes: `require_permission`（`rbac-plan.md` Task 3）、`get_current_user`（创建/发布记录 `created_by/published_by`，回滚无需当前用户）
- Produces: 8 条路由按映射挂载；publish/rollback 使用 `prompt:publish`，删除使用 `prompt:delete`。

- [ ] **Step 1: 写失败测试**：`test_prompt_permission_matrix`（viewer 仅 GET；operator 可 create/update/publish、不可 delete；仅有 update 无 publish 时 publish 403）。
- [ ] **Step 2: 运行** 确认失败。
- [ ] **Step 3: 挂载权限依赖**，保持路由顺序。
- [ ] **Step 4: 运行** `pytest test/test_rbac.py test/test_prompt.py -v` 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 4：前端 Prompt 页面权限联动与 API 对接

**Files:**
- Modify: `app/src/pages/prompt/List.tsx`、`Create.tsx`、`Versions.tsx`、`app/src/services/api/prompt.ts`
- Note: `app/src/services/types/prompt.ts` 为旧 camelCase 类型（当前页面未引用，实际消费 `services/api/prompt.ts` 的 snake_case 类型），本次不修改并标注待清理
- Verify: `docs/ui/v4_prompts.html`

**Interfaces:**
- Consumes: `usePermission()`（`rbac-plan.md` Task 9）、`promptService`
- Produces: `/prompts`、`/prompts/:id/versions` 权限映射 `prompt:list`，`/prompts/create` 为 `prompt:create`，`/prompts/:id/edit` 为 `prompt:update && prompt:list`（`App.tsx` 守卫接入由 `rbac-plan.md` Task 10 统一实施，本任务核对）；按钮 `prompt:create/update/publish/delete` 控制。

- [ ] **Step 1: 核对缺口**（按钮权限、发布 changelog 弹窗、回滚确认、version 徽标）。
- [ ] **Step 2: 修改页面与服务类型**。
- [ ] **Step 3: 运行** `cd app && npm run lint && npm run build` 通过。
- [ ] **Step 4: 人工验收** 权限显隐与 403 行为。
- [ ] **Step 5: 提交** 单行中文摘要。

## 六、验收对照

| 验收项 | 覆盖 |
|---|---|
| 路由权限遍历（PRD #9） | RBAC 参数化测试 + Task 3 |
| viewer/operator 矩阵（#12） | Task 3 `test_prompt_permission_matrix` |
| 前端路由/按钮权限（#13–#15） | Task 4 |
| 发布/回滚/版本语义 | Task 1、Task 2 |
| Mock 模式兼容（#16） | Task 4 人工验收 |

## 七、风险与依赖

- 依赖 `rbac-plan.md` 的权限基础设施与前端权限上下文。
- 发布与回滚存在两步写操作（清空旧 current + 写入新 current），需在同一数据库事务中提交，避免中途失败导致 current 缺失或重复。
- 版本号由字符串解析递增（`_next_version`），非语义化主次版本判断；极端格式需容错（沿用现状）。
- `content` 与 `variables` 无模板语法强校验，变量占位符与定义一致性由使用方保证，后续可增加校验。
- Agent 通过配置 JSON 的 `promptTemplateId` 逻辑引用 Prompt，删除 Prompt 不会阻断 Agent；前端删除确认建议提示影响。
- 本地 SQLite 默认未开启外键约束，`prompt_versions` 级联删除需 Service 显式清理或连接层开启 `PRAGMA foreign_keys=ON`；测试与生产（MySQL）行为需一致。
