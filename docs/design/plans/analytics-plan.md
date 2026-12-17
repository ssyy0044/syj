# 数据统计模块（Analytics）规划与现状设计计划

> **For agentic workers:** 本模块当前仅有前端页面与 Mock 数据，**后端无接口、无数据表**；`docs/prd/PROJECT_SPEC_V2.md` 明确本期不做该模块的鉴权（后端接口实现时再补权限码）。本文档记录现状页面设计、数据口径草案与后续后端落地前的对齐事项，不包含实现代码。

**Goal:** 明确数据统计模块当前「前端 Mock 页面」的边界与设计基线，统一使用量、成本、评测等指标口径的后续规划入口，避免与 V2 RBAC 范围混淆。

**Architecture:** 现状为前端 React 页面（`app/src/pages/analytics/`：Usage、Costs、Evaluation）+ 服务抽象（`app/src/services/analytics.ts` 在 Mock/API 间切换，目前真实 API 无对应后端路由）。未来若后端化，应新建统计聚合模块（五件套）或从对话日志/Agent 运行记录离线聚合，并纳入 RBAC 权限码。

**Tech Stack:** 前端 React 19 + TypeScript + Vite + React Router v7 + Tailwind + shadcn（现状）；后端候选 Python 3.13 + FastAPI + SQLAlchemy 2.0 + Pydantic v2（未实现）。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md` 2.2 非目标、3.9.1 前端路由表（`/analytics`、`/analytics/costs`、`/analytics/evaluation` 仅登录）；`docs/PROJECT_SPEC.md` 模块基线

## Global Constraints

- 本期**不新增**后端接口、数据表、权限码；`init_data.py` 不种入 `analytics:*` 权限码。
- 前端路由 `/analytics`、`/analytics/costs`、`/analytics/evaluation` 仅需登录，不控权限；不得被 403 拦截。
- 架构已确定：前后端分离（PC React Web，无移动端/小程序）；未来后端遵循五件套分层与统一响应体/`BizException` 约定。
- 前端继续支持 `VITE_USE_MOCK` 切换；Mock 模式返回超管/全量权限且不演示 403。
- 本阶段只产出文档，不编写实现代码。

## Review Focus

- **不误控权**：三个统计路由仅登录可见，任意已登录账号（含 `viewer`）可进入；菜单不按业务权限码过滤。
- **指标口径一致性**：使用量（调用次数/Token）、成本（模型价格 × Token）、成功率等指标需与模型价格字段、Agent 统计字段、未来对话日志口径一致，避免同一指标多处定义。
- **无数据源时的表现**：真实模式无后端接口时页面提示可重试错误而非空白/崩溃；Mock 模式图表与表格正常渲染。
- **时间范围与性能**：未来后端化需明确聚合粒度（日/周/月）、时区、缓存与分页/导出策略。
- **未来权限预留**：若后端化，定义权限码（建议资源前缀 `analytics`，如 `analytics:list`）后再启用路由与按钮守卫。

---

## 一、模块范围（现状）

- 页面：
  - `/analytics` — 使用统计（Usage）：总览卡片、按 Agent/模型统计、趋势图、成功率等；
  - `/analytics/costs` — 成本分析（Costs）：按模型/供应商成本、币种、趋势；
  - `/analytics/evaluation` — 效果评估（Evaluation）：评测任务/指标/对比。
- 前端代码：`app/src/pages/analytics/Usage.tsx`、`Costs.tsx`、`Evaluation.tsx`、`index.ts`；`app/src/services/analytics.ts`、`services/mock/analytics.ts`、`services/api/analytics.ts`、`services/types/analytics.ts`。
- 静态原型：`docs/ui/v8_analytics.html`（数据统计页，图表/统计卡片/表格样式）。
- 后端：无 `src/modules/analytics` 模块、无路由、无表。

非范围（本期）：运行数据采集链路、离线聚合任务、报表导出、评测执行引擎、权限码控制。

## 二、架构设计（现状与未来边界）

### 2.1 现状数据流

```
React 页面 (Usage / Costs / Evaluation)
  └─ analyticsService（services/analytics.ts）
        ├─ VITE_USE_MOCK != 'false' → mock/analytics.ts（内存 Mock 数据，模拟延迟）
        └─ 真实模式 → services/api/analytics.ts → apiClient → 后端（当前无对应路由）
```

### 2.2 页面与路由

| 页面路由 | 页面文件 | 进入权限 | 说明 |
|---|---|---|---|
| `/analytics` | `app/src/pages/analytics/Usage.tsx` | 仅登录 | 使用统计总览、按 Agent/模型统计 |
| `/analytics/costs` | `app/src/pages/analytics/Costs.tsx` | 仅登录 | 成本分析 |
| `/analytics/evaluation` | `app/src/pages/analytics/Evaluation.tsx` | 仅登录 | 效果评估 |

### 2.3 未来后端化规划（待需求对齐，不纳入 V2）

- 候选后端模块：`src/modules/analytics`（model / schema / repository / service / api）。
- 候选权限码（未落地，勿提前写入种子）：`analytics:list` 等；写入权限目录与角色矩阵后再启用前端守卫。
- 数据来源候选：
  - 使用量：未来对话日志（`conversation-plan.md` 候选 `Conversation/ConversationTurn`）与 Agent 调用统计；
  - 成本：Token 用量 × 模型价格（`models.input_price / output_price / currency`，注意币种换算）；
  - 成功率与延迟：Agent/Tool 运行记录；当前 `agents.success_rate / call_count_7d`、`tools.call_count_7d / success_rate / avg_latency` 为静态字段，无采集任务。

## 三、UI 设计

### 3.1 视觉规范

沿用 `docs/design/ui/ChenguangAgentDesign.md`：主色 `#2C3E50`、强调 `#EFA47F`、辅助 `#1ABC9C`、中性 `#F5F5F5`、危险 `#D7393B`；240px 侧边栏、12 栅格、卡片 4px 圆角/16px 内边距、表格固定表头斑马纹；参考原型 `docs/ui/v8_analytics.html`。图表配色与可读性遵循 dataviz 规范（若后续新增图表实现）。

### 3.2 页面结构

**`/analytics` 使用统计：**

1. 页头：标题「数据统计」+ 面包屑 + 时间范围选择（近 7 天 / 近 30 天 / 自定义）。
2. 统计卡片：总调用次数、总 Token、成功数/成功率、活跃 Agent 数。
3. 标签/页签或分区：按 Agent 统计表格、按模型统计表格、趋势图。
4. 加载/空状态/错误重试。

**`/analytics/costs` 成本分析：**

- 总成本卡片（按币种）、按模型/供应商成本表格、成本趋势图、时间筛选；标注价格口径（每 1K tokens）与币种。

**`/analytics/evaluation` 效果评估：**

- 评测任务列表与状态、指标卡片（准确率/相关性/满意度等 Mock 指标）、评测结果对比；后续与真实评测引擎对齐。

### 3.3 交互与权限

- 仅登录访问；无业务权限码；业务 401 由 `apiClient` 清态跳 `/login`。
- Mock 模式返回现有统计与图表数据，不演示 403；真实模式无后端接口时提示可重试错误。
- 时间范围切换触发重新查询，请求可取消/防抖，避免竞态覆盖。

## 四、数据库设计

### 4.1 概念模型（类图）

> 本期不落库。下图为未来后端化时的**候选概念模型草案**，需在需求对齐与独立 PRD 通过后定稿。

```mermaid
classDiagram
    class DailyMetric {
      +bigint id
      +date stat_date
      +bigint agent_id
      +bigint model_id
      +int call_count
      +int success_count
      +int prompt_tokens
      +int completion_tokens
      +decimal total_cost
      +string currency
      +int avg_latency_ms
    }
    class EvaluationTask {
      +bigint id
      +bigint agent_id
      +string name
      +string status
      +json metrics
      +datetime started_at
      +datetime finished_at
    }
    class Agent {
      +bigint id
      +string name
      +string version
    }
    class LLMModel {
      +bigint id
      +string name
      +decimal input_price
      +decimal output_price
      +string currency
    }
    DailyMetric "0..*" --> "0..1" Agent : 按 Agent 聚合
    DailyMetric "0..*" --> "0..1" LLMModel : 按模型聚合
    EvaluationTask "0..*" --> "0..1" Agent : 评测对象
```

### 4.2 物理模型（ER 图）

> 本期无物理表。以下为候选草案，字段名、粒度与索引需后端化前评审确定。

```mermaid
erDiagram
    DAILY_METRICS {
        bigint id PK "候选主键"
        date stat_date "统计日期"
        bigint agent_id FK "Agent 可空"
        bigint model_id FK "模型 可空"
        int call_count "调用次数"
        int success_count "成功次数"
        int prompt_tokens "输入Token"
        int completion_tokens "输出Token"
        decimal total_cost "总成本"
        string currency "币种"
        int avg_latency_ms "平均延迟"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    EVALUATION_TASKS {
        bigint id PK "候选主键"
        bigint agent_id FK "评测对象Agent"
        string name "任务名称"
        string status "pending/running/completed/failed"
        json metrics "指标结果"
        datetime started_at "开始时间"
        datetime finished_at "结束时间"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    AGENTS {
        bigint id PK "主键"
        string name "Agent名称"
        string version "版本"
    }
    MODELS {
        bigint id PK "主键"
        string name "模型名称"
        decimal input_price "输入价格"
        decimal output_price "输出价格"
        string currency "币种"
    }
    AGENTS |o--o{ DAILY_METRICS : "聚合维度"
    MODELS |o--o{ DAILY_METRICS : "聚合维度"
    AGENTS ||--o{ EVALUATION_TASKS : "被评测"
```

### 4.3 数据库结论

- **V2 本期：无新表、无迁移**（PRD 2.2 非目标）。
- 候选模型仅用于后续需求对齐；确认后补充完整字段表、唯一键（如 `stat_date + agent_id + model_id` 组合唯一）、索引、数据保留与重建策略。

## 五、实施任务（仅 V2 范围内）

### Task 1：确认统计页仅登录可见且不误控权

**Files:**
- Verify: `app/src/App.tsx`、`app/src/layouts/DashboardLayout.tsx`
- Verify: `app/src/pages/analytics/Usage.tsx`、`Costs.tsx`、`Evaluation.tsx`

**Interfaces:**
- Consumes: `AuthGuard`、菜单过滤规则（`rbac-plan.md` FE-03）
- Produces: 三个统计路由仅要求登录；菜单「数据统计」对任意已登录账号可见。

- [ ] **Step 1: 核对路由** 确认 `App.tsx` 未对 `/analytics*` 套用业务权限码守卫。
- [ ] **Step 2: 核对菜单** 确认菜单项仅受登录态控制。
- [ ] **Step 3: 人工验证** `viewer` 账号登录可进入三个页面（Mock 模式）。
- [ ] **Step 4: 记录验收结果**（无改动则注明）。

### Task 2：Mock 回归与真实模式降级提示

**Files:**
- Verify/Modify: `app/src/services/api/analytics.ts`、`app/src/pages/analytics/*`（仅在缺失错误处理时修改）

**Interfaces:**
- Consumes: `apiClient` 统一错误处理（`rbac-plan.md` Task 8）
- Produces: Mock 模式图表/表格正常；真实模式无后端接口时展示可重试错误。

- [ ] **Step 1: Mock 回归** 验证三个页面筛选、时间范围切换、图表与表格渲染（PRD 验收 #16）。
- [ ] **Step 2: 真实模式检查** 确认异常被页面捕获并提示。
- [ ] **Step 3: 运行** `cd app && npm run lint && npm run build` 通过。
- [ ] **Step 4: 提交** 单行中文摘要（如有改动）。

### Task 3：后续后端化前置条件登记（不实施）

**Files:**
- Reference: 本计划第三章、第四章；`docs/prd/PROJECT_SPEC_V2.md` 2.2

**Interfaces:**
- Produces: 后端化前置清单：独立 PRD、指标口径定义（调用/Token/成本/成功率/延迟）、数据采集与聚合方案、权限码（`analytics:*`）、Alembic 迁移、`init_data.py` 权限同步。

- [ ] **Step 1: 在后续迭代评审中确认** 是否升级本计划为完整实施版。
- [ ] **Step 2: 本期内不新增任何表/接口/权限码**，验收时核对变更清单无统计后端项。

## 六、验收对照

| 验收项 | 覆盖 |
|---|---|
| 仅登录路由不被 403 拦截（PRD #13–#15 边界） | Task 1 |
| Mock 模式页面可用（PRD #16） | Task 2 |
| V2 非目标未越界（无新表/接口/权限码） | Task 3 |

## 七、风险与依赖

- 统计依赖真实运行数据（对话日志、Agent/Tool 调用记录），当前运行时能力未落地，Mock 指标不代表真实数据。
- 成本统计涉及多币种与模型价格变更历史；当前 `models` 仅存当前价格，缺少历史价格表，后续需评估按调用时价格快照或价格历史表。
- 大时间范围聚合性能与存储成本需后续设计汇总表/缓存/分区策略。
- 与对话日志模块共享数据源，需统一指标口径与权限边界（本期均仅登录、无后端）。
