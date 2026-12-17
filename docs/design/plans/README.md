# 辰光 Agent 平台 — 模块设计计划索引

本目录存放基于 `docs/prd/PROJECT_SPEC_V2.md`（V2 需求说明书）编写的各模块架构设计、UI 设计与数据库设计计划书。**计划书只描述设计、接口、表结构与任务边界，不包含实现代码。**

## 一、总体架构基线（已确定）

| 维度 | 决策 |
|---|---|
| 架构形态 | 前后端分离；**不是**单体同构部署、**无**移动端（鸿蒙 / Android / iOS）与微信小程序，仅 PC Web |
| 前端技术栈 | React 生态：React 19 + TypeScript + Vite + React Router v7 + Tailwind CSS + shadcn/Radix；服务层 `VITE_USE_MOCK` 切换 Mock/真实 API |
| 后端技术栈 | Python 3.13 + FastAPI + SQLAlchemy 2.0（async）+ Pydantic v2；五件套分层 `model / schema / repository / service / api` |
| 数据库 | 本地开发 SQLite + aiosqlite，可选 MySQL（`docker/docker-compose.yaml`）；缓存 Redis/fakeredis；对象存储本地文件或 MinIO |
| 统一响应 | `{"code": 200, "message": "success", "data": ...}`；业务异常 `BizException` 返回 **HTTP 200 + body.code** |
| 认证授权 | JWT Bearer（HS256，30 分钟）；`require_permission("<资源:操作>")`；超管 `is_superuser` 放行；支持 `资源:*` 与 `*` 通配 |
| 数据库迁移 | Alembic；V2 RBAC 明确不新增表、不改字段、不迁移 |
| UI 设计 | 静态原型 HTML + CSS + JavaScript 位于 `docs/ui/`；设计系统见 `docs/design/ui/ChenguangAgentDesign.md`。**色板差异说明**：设计文档色板（`#2C3E50 / #EFA47F / #1ABC9C / #F5F5F5 / #D7393B`）与 `docs/ui/*.html` 现有原型实现色板（如 `#0F172A / #2563EB / #EF4444`）不一致；各计划 UI 章节以设计文档为规范基线，实施前需由设计确认统一规范或以现有原型为准，避免双轨。 |

### 全局模块关系（概念模型）

```mermaid
classDiagram
    class User
    class Role
    class Permission
    class ModelProvider
    class LLMModel
    class Prompt
    class PromptVersion
    class KnowledgeBase
    class Document
    class Segment
    class Tool
    class Agent
    class AgentVersion
    User "M" -- "N" Role : user_roles
    Role "M" -- "N" Permission : role_permissions
    ModelProvider "1" --> "0..*" LLMModel : provider_id
    LLMModel "0..1" <-- "0..*" Agent : model_id SET NULL
    Prompt "1" *-- "0..*" PromptVersion : prompt_id
    KnowledgeBase "1" *-- "0..*" Document : knowledge_base_id
    Document "1" *-- "0..*" Segment : document_id
    Agent "1" *-- "0..*" AgentVersion : agent_id
    Agent ..> Prompt : config.prompt.promptTemplateId 逻辑引用
    Agent ..> KnowledgeBase : config.rag.knowledgeBaseIds 逻辑引用
    Agent ..> Tool : config.tools.toolIds 逻辑引用
```

## 二、模块计划书清单

| 计划书 | 模块 | 范围 | 数据库实体 | 状态 |
|---|---|---|---|---|
| [rbac-plan.md](./rbac-plan.md) | RBAC（认证 + 授权） | 登录/验证码/JWT、401/403 统一处理、权限基础设施与全路由映射、提权保护、种子幂等同步、前端权限上下文/菜单/路由/按钮联动 | `users`、`roles`、`permissions`、`user_roles`、`role_permissions`（不迁移） | V2 本期实施 |
| [provider-plan.md](./provider-plan.md) | 模型供应商 | 供应商 CRUD、连接测试、关联模型计数、`provider:*` 权限 | `model_providers` | V2 本期权限接入 |
| [model-plan.md](./model-plan.md) | 模型管理 | 模型 CRUD、默认模型互斥、能力标签、`model:*` 权限 | `models` | V2 本期权限接入 |
| [prompt-plan.md](./prompt-plan.md) | Prompt 管理 | Prompt CRUD、发布版本快照、版本列表与回滚、`prompt:*` 权限 | `prompts`、`prompt_versions` | V2 本期权限接入 |
| [knowledge-plan.md](./knowledge-plan.md) | 知识库 | 知识库配置与删除（含对象存储清理）、文档上传/重试/删除、分段管理、检索测试、`knowledge:*` 权限 | `knowledge_bases`、`documents`、`segments` | V2 本期权限接入 |
| [tool-plan.md](./tool-plan.md) | 工具管理 | 工具注册/更新/启停/测试、Function Calling 定义、`tool:*` 权限 | `tools` | V2 本期权限接入 |
| [agent-plan.md](./agent-plan.md) | Agent 管理 | Agent CRUD、启停、发布/回滚版本、JSON 配置、`agent:*` 权限 | `agents`、`agent_versions` | V2 本期权限接入 |
| [assistant-plan.md](./assistant-plan.md) | 智能助手 | 规划占位，需求待对齐；本期不实现、不建表、不设权限码；类图/ER 图与静态原型待 A1–A7 对齐后补充，本期无任务/无验收项 | 无 | 规划中 |
| [conversation-plan.md](./conversation-plan.md) | 对话日志 | 仅有前端 Mock 页面；本期不控权、无后端接口与数据表；附未来候选模型草案（类图/ER 图） | 无（候选草案） | 现状 / 后续规划 |
| [analytics-plan.md](./analytics-plan.md) | 数据统计 | 仅有前端 Mock 页面；本期不控权、无后端接口与数据表；附未来候选模型草案（类图/ER 图） | 无（候选草案） | 现状 / 后续规划 |

> 系统设置中的 API 密钥、审计日志、告警规则、系统配置页面当前亦为前端 Mock，本期仅需登录、不控权、无后端接口与数据表，其权限接入在对应后端模块落地时补齐（见 `rbac-plan.md` UI 章节）。

## 三、每份计划书的结构约定

各 `[模块名称]-plan.md` 统一包含：

1. **头部**：Goal / Architecture / Tech Stack / Spec / Global Constraints / Review Focus。
2. **模块范围与边界**：本期范围、非范围、依赖与约束。
3. **架构设计**：后端五件套职责、前端页面与服务职责、接口-权限映射、业务规则与错误码。
4. **UI 设计**：页面路由与权限矩阵、视觉规范（沿用 `docs/ui/*.html` 与设计系统）、页面结构、交互与权限态、Mock 兼容。
5. **数据库设计**：
   - **概念模型（类图）**：Mermaid `classDiagram`，含实体属性、关联关系与逻辑引用说明；
   - **物理模型（ER 模型）**：Mermaid `erDiagram` + 每张表的字段、类型、约束/默认、说明、关系与索引；
   - Schema 数据约定与不落库数据（Redis/对象存储）。
6. **实施任务分解**：任务文件清单、Interfaces（Consumes/Produces）、可勾选步骤（测试先行、验证、提交），**不含实现代码**。
7. **验收对照**：对应 PRD 3.10 验收编号与测试/人工验证方式。
8. **风险与依赖**：已知限制与后续演进。

> 例外：`assistant-plan.md` 按 PRD 第四章要求「不预设功能细节」，仅保留状态、待对齐事项、占位说明与本期无任务/无验收项声明；类图/ER 图/原型在需求对齐后补充。

> 开发环境说明：本地 SQLite 默认未开启 `PRAGMA foreign_keys=ON`，涉及 `ON DELETE CASCADE / SET NULL` 的模块计划均已在约束/任务/风险中列明处理前置条件（保持 ORM 关系级联并测试锁定、Service 显式清理，或在连接层开启外键 PRAGMA，非表结构迁移）；测试夹具需覆盖关联清理行为。

## 四、V2 全局验收映射

| PRD 验收项 | 主要归属计划 |
|---|---|
| #1–#4 认证 | `rbac-plan.md` |
| #5–#10 授权（含全路由遍历、`/users/me`、通配、超管） | `rbac-plan.md` + 各业务模块计划 Task 权限挂载 |
| #11 旧库种子同步、#12 viewer/operator 矩阵 | `rbac-plan.md` + 各业务模块计划 |
| #13–#15 前端菜单/路由/按钮权限、401/403、调权刷新 | `rbac-plan.md` + 各业务模块计划前端任务 |
| #16 Mock 模式兼容 | 全部模块计划的 UI 章节与 Task 前端/回归任务（业务模块「六、验收对照」含 #16） |
| #17 刷新水合 | `rbac-plan.md` |
| #18 提权保护 | `rbac-plan.md` |

## 五、跨计划任务归属与建议执行顺序

- **权限基础设施**：`rbac-plan.md` Task 3（`require_permission`、权限匹配、`/users/me`）为唯一实现入口。
- **后端路由权限挂载按模块归属**：RBAC 自身路由由 `rbac-plan.md` Task 4 负责；业务模块路由由各模块计划的权限任务负责（provider Task 3、model Task 3、prompt Task 3、knowledge Task 3、tool Task 3、agent Task 4）。`rbac-plan.md` Task 7 负责全路由参数化矩阵整合验收。
- **前端守卫/菜单/布局按入口归属**：`App.tsx` 路由守卫、「模型管理」分组菜单（`DashboardLayout.tsx`）与 403 页由 `rbac-plan.md` Task 10 统一实施，`provider-plan.md` Task 4 仅核对入口可达；业务模块页面按钮由各模块前端任务实施，`rbac-plan.md` Task 11 负责系统管理三页按钮并做全局回归验收与遗漏回补。
- **建议执行顺序**：① `rbac-plan.md` Task 1–3 → ② 各业务模块后端权限挂载任务（provider Task 3 → model Task 3 → prompt Task 3 → knowledge Task 3 → tool Task 3 → agent Task 4）与各模块功能任务（其中 `agent-plan.md` Task 3 依赖 `model-plan.md` Task 2 的删除模型置空；各模块权限矩阵测试须自建权限/角色夹具或使用独立临时库，不依赖 `init_data.py` 种子） → ③ `rbac-plan.md` Task 4、Task 8–9 → ④ `rbac-plan.md` Task 10（依赖 Task 8–9） → ⑤ 各模块前端权限任务（依赖 Task 9 `usePermission`）以及 `conversation-plan.md` / `analytics-plan.md` 的 Task 1–2 仅登录验证（依赖 Task 8、Task 10，可归入本步，不阻塞 RBAC 验收） → ⑥ `rbac-plan.md` Task 5–7、11–12（Task 5/6 须先于 Task 7 全量验收；Task 7 须在全部业务模块权限挂载完成后执行；Task 11/12 最后收口）。
- **跨计划依赖**：`agent-plan.md` Task 3 的 `test_agent_model_id_set_null_after_model_delete` 依赖 `model-plan.md` Task 2 的删除模型置空实现。

## 六、变更与维护

- 新增模块：按同一结构创建 `<module>-plan.md` 并更新本索引。
- 需求变更：先同步 `docs/prd/PROJECT_SPEC_V2.md` 或新增 PRD，再更新对应计划书。
- 文档产物审核、提交与推送按项目 `/rongchuang-review-commit-push` 流程执行。
