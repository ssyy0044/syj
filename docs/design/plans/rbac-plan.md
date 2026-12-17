# RBAC 模块（认证 + 授权）设计与实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 本文档为设计/实施计划，只描述架构、UI、数据库与任务边界，**不包含实现代码**。标有「本期」的任务为 `docs/prd/PROJECT_SPEC_V2.md` 范围内的交付物；「预留」为后续迭代范围。

**Goal:** 在保留现有 `users / roles / permissions / user_roles / role_permissions` 表结构与系统管理页面的前提下，补齐后端接口鉴权、资源-操作级权限校验、前端菜单/路由/按钮级权限联动与可幂等同步的种子数据，使 V2 的 AUTH / AUTHZ / SEED / FE 验收项全部落地。

**Architecture:** 前后端分离。后端 FastAPI 应用在每个业务路由通过统一依赖 `require_permission(code)` 完成「认证（JWT）→ 超级管理员放行 → 权限码匹配（精确 / `资源:*` / `*`）」三级校验；认证失败与无权限统一以 HTTP 200 + 业务 `code=401/403` 返回。前端在 `AuthContext` 中维护登录态与 `/users/me` 返回的权限集合，由 `AuthGuard`、`PermissionGuard`、`DashboardLayout` 与页面按钮共用同一套 `hasPermission` 匹配规则。

**Tech Stack:** 后端 Python 3.13 + FastAPI + SQLAlchemy 2.0（async）+ Pydantic v2 + PyJWT（HS256）+ bcrypt + Redis/fakeredis；前端 React 19 + TypeScript + Vite + React Router v7 + Tailwind CSS + shadcn/Radix；测试 pytest + pytest-asyncio。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（基线：`docs/PROJECT_SPEC.md`）

## Global Constraints

- 架构已确定：前后端分离（PC Web，React 生态），**无**移动端（鸿蒙 / Android / iOS）与微信小程序。
- 技术栈固定：后端 Python + FastAPI + SQLAlchemy + Pydantic；前端 React + TypeScript + Vite；不引入其他后端框架或全局状态库（权限上下文用 React Context）。
- 接口统一响应体 `{"code": 200, "message": "success", "data": ...}`；业务异常继续由 `BizException` 返回 **HTTP 200 + 业务 code**（`src/core/exceptions.py` 现状）。
- 所有业务接口默认要求登录；公开接口白名单仅 `GET /health`、`POST /api/v1/auth/login`、`GET /api/v1/captcha`、`POST /api/v1/captcha`。
- 权限匹配规则前后端一致：`is_superuser=true`、`*`、`<资源>:*` 前缀、精确匹配码，任一满足即放行。
- V2 **不新增表、不修改现有表字段、不做 Alembic 迁移**；保留既有权限码与通配码（`agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*`）。
- 保持现有路由声明顺序：`/users/me` 在 `/users/{user_id}` 之前；`/users/search`、`/roles/search`、`/permissions/search` 在各自 `/{id}` 之前。
- **SQLite 外键前置条件**：本地 `sqlite+aiosqlite` 默认未开启 `PRAGMA foreign_keys=ON`，`user_roles / role_permissions` 的数据库级 `ON DELETE CASCADE` 默认不生效；实现删除用户、角色时必须在 Service 显式清理 `user_roles / role_permissions`，**删除权限时显式清理 `role_permissions`**（`BaseRepository.delete_by_id` 直接 SQL DELETE 不会触发级联），或在连接层开启 SQLite 外键（连接级 PRAGMA，不属于表结构迁移），测试夹具需覆盖关联清理行为。
- 不改动现有 Mock 模式（`VITE_USE_MOCK=true`）下的页面可用性；Mock 默认 `is_superuser=true` / 全量权限。
- 本阶段只产出文档，不编写任何实现代码。
- 提交规范：单行中文摘要；分支 `Feat_xxx`；产物按 `/rongchuang-review-commit-push` 流程双智能体审核后提交推送。

## Review Focus

- **缺 Authorization 头的请求**：必须进入 `get_current_user` 并返回 HTTP 200 + body `code=401`「未登录或登录已过期」，而不是 FastAPI 原生 HTTP 401 `{"detail":"Not authenticated"}`。（Task 2 / 测试 `test_missing_token_returns_biz_401`）
- **当前用户接口路径顺序**：`/users/me`、`/users/search`、`/roles/search`、`/permissions/search` 若排到动态 `/{id}` 之后会被错误捕获为 `user_id="me"` 等。（Task 4 / 测试 `test_route_order_me_and_search_not_shadowed`）
- **权限实时生效**：给用户新增角色/权限或禁用账号后，其**携带未过期旧 token** 的下一次请求必须立即按数据库最新状态放行或拒绝，不依赖重新登录。（Task 7 / 测试 `test_permission_change_takes_effect_without_relogin`）
- **刷新页面水合竞态**：有本地 token 但权限上下文为空时，必须先渲染加载态并拉取 `/users/me`；期间不得把无权限菜单/路由误判为 403；拉取遇 401 清登录态跳转 `/login`。（Task 9、Task 10 / 前端手工验收 #17）
- **旧库种子同步**：在已有用户和权限的 V1 数据库中重跑 `init_data.py`，不能因早退守卫跳过同步，也不能恢复管理员手工移除的既有角色-权限关联或重复创建演示账号。（Task 6 / 测试 `test_seed_sync_on_v1_snapshot`）

---

## 一、模块边界与范围

### 1.1 本期范围（对应 PRD 第三章）

| 子能力 | 归属代码模块 | 本期交付 |
|---|---|---|
| 认证（登录、验证码、JWT 解析、`/users/me`） | `src/modules/auth`、`captcha`、`user`、`src/utils/jwt_utils.py`、`src/core/deps.py` | AUTH-01 ~ AUTH-08 |
| 授权（权限基础设施、路由保护） | `src/core/permissions.py`（新增）、各模块 `api.py` | AUTHZ-01 ~ AUTHZ-07 |
| 提权保护 | `user/service.py`、`role/service.py` | AUTHZ-08（Q7 已确认纳入） |
| 种子同步 | `init_data.py` | SEED-01 ~ SEED-07 |
| 前端权限联动 | `app/src/services/`、`contexts/`、`components/`、`layouts/`、各页面、`App.tsx` | FE-01 ~ FE-08、FE-01a |
| 测试 | `test/test_rbac.py`（新增） | 验收 #1 ~ #18（后端部分） |

### 1.2 非范围（PRD 2.2 明确不做）

数据级/行级权限、部门/用户组/角色继承、OAuth2/SSO/扫码、Refresh Token、服务端 token 黑名单、密码找回与复杂度策略、审计日志落库、API Key 鉴权、重构 RBAC 表结构、智能助手实现、仅有前端 Mock 的会话/统计模块鉴权。

### 1.3 需求方确认结论（PRD 第六章 Q1–Q10）

- Q1：新增 `viewer` 只读内置角色。Q2：`operator` 采用 3.5 授权矩阵。Q3：超管 `is_superuser=true` 直接放行，`admin` 角色含全部权限码。Q4：401/403 保持 HTTP 200 + body.code。Q5：采用 3.4 映射。Q6：智能助手后续对齐。Q7：提权保护纳入本期。Q8：`viewer`/`operator` 保留系统管理只读列表权限。Q9：Mock 返回超管/全量权限。Q10：验证码错误业务码调整为 `10005`。

---

## 二、架构设计

### 2.1 整体结构

```
浏览器（React 19 + TS + Vite，PC）
  ├─ AuthContext：token + currentUser + permissions + hydrated 状态
  ├─ AuthGuard / PermissionGuard：路由级守卫（登录态 / 权限码 / 加载态 / 403）
  ├─ DashboardLayout：侧边栏菜单按权限过滤
  ├─ 页面：按钮级 hasPermission 控制
  └─ apiClient（fetch 封装）：注入 Bearer token，按响应体 code 统一处理 401/403
            │  HTTPS/JSON  /api/v1/*
            ▼
FastAPI（Python 3.13，异步）
  ├─ 公开路由：/health、/auth/login、GET/POST /captcha
  ├─ 受保护路由：Depends(get_current_user) 或 Depends(require_permission(code))
  ├─ core/permissions.py：权限匹配、有效权限提取、require_permission 工厂
  ├─ core/deps.py：get_current_user（查库校验 is_active，加载 roles/permissions）
  ├─ BizException 全局处理器：HTTP 200 + {code,message,data}
  ├─ 业务五件套：api → service → repository → model / schema
  └─ infra：SQLAlchemy async（本地 SQLite / 可选 MySQL）、Redis/fakeredis（验证码）
```

### 2.2 后端组件职责

| 文件 | 职责 | 变更类型 |
|---|---|---|
| `src/core/exceptions.py` | 定义 401、403、10001–10005 业务码常量与统一消息 | 修改 |
| `src/core/permissions.py` | ① 权限匹配（精确 / `资源:*` 前缀 / `*` / 超管）；② 提取用户有效权限码（去重排序；超管返回系统全部码）；③ 依赖工厂 `require_permission(code)`；④ 内部依赖 `get_current_user`，失败抛 `BizException(403, "无权限执行此操作")` | 新增 |
| `src/utils/jwt_utils.py` | `OAuth2PasswordBearer(tokenUrl=..., auto_error=False)`，缺 token 时交由 `get_current_user` 统一处理 | 修改 |
| `src/core/deps.py` | `get_current_user` 对 token 缺失/非法/过期/用户不存在/用户禁用统一抛 `BizException(401, "未登录或登录已过期")`；每次请求查库校验 `is_active` | 修改 |
| `src/modules/captcha/service.py` | 验证码内容错误改为 `10005`「验证码错误」；不存在/过期保持 `10001` | 修改 |
| `src/modules/user/schema.py` | 新增 `CurrentUserRead`（`id/username/email/is_active/is_superuser/roles/permissions`）与精简角色结构 `RoleBrief`（`id/code/name/description`）；保留 `UserRead` 供其他接口使用 | 修改 |
| `src/modules/user/api.py` | `GET /users/me` 升级为 `CurrentUserRead` 且仅要求登录；其余用户接口挂载权限依赖；保持路由顺序 | 修改 |
| `src/modules/{role,permission}/api.py` | 按 2.6 映射表为角色/权限路由挂载 `Depends(require_permission("<code>"))` | 修改 |
| `src/modules/{provider,model,prompt,knowledge,tool,agent}/api.py` | 由各业务模块计划的路由权限任务负责挂载（provider Task 3、model Task 3、prompt Task 3、knowledge Task 3、tool Task 3、agent Task 4）；RBAC 计划只提供 `require_permission` 并在 Task 7 做全量验收 | 跨计划 |
| `src/modules/user/service.py`、`role/service.py` | 提权保护：非超管不可分配 `admin` 角色、不可修改 `admin` 角色权限；**任何用户（含超管）不可删除当前登录用户自己、不可删除内置 `admin` 角色**（返回 403） | 修改 |
| `src/modules/permission/service.py` | 删除权限时显式清理 `role_permissions` 关联（本地 SQLite 未开外键时不残留孤立关联） | 修改 |
| `init_data.py` | 权限目录补全、`viewer` 角色、默认授权矩阵、幂等同步；改造早退守卫 | 修改 |
| `test/test_rbac.py` | 认证/授权/路由遍历/种子同步测试 | 新增 |

### 2.3 前端组件职责

| 文件/模块 | 职责 | 变更类型 |
|---|---|---|
| `app/src/services/api/client.ts` | 统一按响应体 `code` 处理：`401` 清除 token 与用户缓存并跳转 `/login`；`403` 抛出可识别的 `ForbiddenError`（供页面提示「无权限执行此操作」或跳 403 页） | 修改 |
| `app/src/services/api/system.ts` | 新增 `CurrentUser extends BackendUser` 类型（增加 `is_superuser`、`roles: RoleBrief[]`、`permissions: string[]`，仅用于 `/users/me`，不污染 `UserRead` 场景的 `BackendUser`）；现有 `apiSystemService.getCurrentUser()` 保留兼容并委托/标注弃用，唯一水合入口为 `authService.getCurrentUser()` | 修改 |
| `app/src/services/auth.ts`、`api/auth.ts`、`mock/auth.ts` | 提供 `authService.getCurrentUser()`（真实模式复用 `apiSystemService.getCurrentUser()` 的单一实现，Mock 返回超管/全量权限）与 `logout()`；**登录后由 AuthContext 调用 `getCurrentUser()` 触发水合**，退出时清空权限缓存 | 修改 |
| `app/src/pages/Login.tsx` | 登录改用 `useAuth().login`，成功后完成 `/users/me` 水合再跳转 | 修改 |
| `app/src/main.tsx` | 在应用根节点挂载 `AuthProvider` | 修改 |
| `app/src/contexts/AuthContext.tsx` | 登录态与权限上下文：`user`、`permissions`、`isSuperuser`、`status`（loading/ready/error/unauthenticated）、`login`、`logout`、`refreshMe`、`hasPermission`；启动/刷新时有 token 且上下文为空则拉取 `/users/me` | 新增 |
| `app/src/hooks/usePermission.ts` | 基于上下文导出 `hasPermission(code)` / `usePermission()`，规则与后端一致 | 新增 |
| `app/src/components/AuthGuard.tsx` | 路由级守卫：loading 渲染加载态；未登录跳 `/login`；缺权限渲染 403 页；水合失败渲染可重试错误 | 修改 |
| `app/src/components/PermissionGuard.tsx` | 子路由/页面级权限守卫，接收所需权限码（可多码全部满足） | 新增 |
| `app/src/components/Forbidden.tsx`（或页面） | 403 无权限页面 | 新增 |
| `app/src/layouts/DashboardLayout.tsx` | 菜单按 3.3 规则过滤；分组仅全子项不可见时隐藏；「模型管理」改为含 `/models` 与 `/models/providers` 子项的分组（或仅 `provider:list` 时父项直达 `/models/providers`）；退出登录改用 `useAuth().logout` 清空内存权限上下文 | 修改 |
| `app/src/App.tsx` | 按本计划 3.2 与各业务模块计划 3.1 的路由-权限映射表为路由接入守卫（含 create/edit 子路由） | 修改 |
| 各业务页面（`app/src/pages/**`） | 操作按钮按权限显示/禁用 | 修改 |

### 2.4 认证与授权时序

```mermaid
sequenceDiagram
    participant U as 浏览器
    participant AC as apiClient
    participant API as FastAPI 路由
    participant DEP as require_permission
    participant DB as 数据库
    U->>AC: 提交登录表单
    AC->>API: POST /api/v1/auth/login
    API->>DB: 校验验证码(Redis) → 用户 → bcrypt → 更新 last_login
    API-->>AC: {code:200, data:{access_token, token_type:"bearer"}}
    AC->>API: GET /api/v1/users/me (Bearer)
    API->>DEP: get_current_user → 查库校验 is_active
    DEP->>DB: 读取用户 + 角色 + 权限码
    API-->>AC: {user, roles, permissions, is_superuser}
    U->>AC: 访问受保护页面/操作
    AC->>API: GET /api/v1/agents (Bearer)
    API->>DEP: 认证(401) → 超管放行 → 匹配权限码
    alt 有权限
        API-->>AC: {code:200, data:...}
    else 无权限
        API-->>AC: HTTP 200 {code:403, message:"无权限执行此操作", data:null}
        AC-->>U: 抛出无权限错误并提示
    end
```

### 2.5 错误码约定

| 业务 code | 含义 | 触发场景 | HTTP |
|---|---|---|---|
| `200` | 成功 | 正常返回 | 200 |
| `401` | 未登录或登录已失效 | 无 token、token 非法/过期、token 中用户不存在、用户被禁用 | 200 |
| `403` | 无权限 | 已登录但缺少接口所需权限；提权保护规则命中 | 200 |
| `10001` | 验证码不存在或已过期 | 登录验证码不存在/过期 | 200 |
| `10002` | 用户不存在 | 登录用户名不存在 | 200 |
| `10003` | 密码错误 | 登录密码不匹配 | 200 |
| `10004` | 用户已被禁用 | 登录账号 `is_active=false` | 200 |
| `10005` | 验证码错误 | 登录验证码内容不匹配 | 200 |

### 2.6 接口-权限映射

**认证与用户（`/api/v1/users`、`/api/v1/auth`、`/api/v1/captcha`）**

| 方法与路径 | 所需权限 |
|---|---|
| `POST /api/v1/auth/login`、`GET/POST /api/v1/captcha`、`GET /health` | 公开（无需登录） |
| `GET /users/me` | 仅登录 |
| `POST /users` | `user:create` |
| `GET /users/search`、`GET /users`、`GET /users/{user_id}`、`GET /users/{user_id}/roles` | `user:list` |
| `PUT /users/{user_id}/roles` | `user:assign` |
| `DELETE /users/{user_id}` | `user:delete` |

**角色（`/api/v1/roles`）**：`GET /roles/search`、`GET /roles/`、`GET /roles/{role_id}` → `role:list`；`POST /roles` → `role:create`；`PUT /roles/{role_id}` → `role:update`；`PUT /roles/{role_id}/permissions` → `role:assign`；`DELETE /roles/{role_id}` → `role:delete`。

**权限（`/api/v1/permissions`）**：`GET /permissions/`、`GET /permissions/search`、`GET /permissions/{permission_id}` → `permission:list`；`POST` → `permission:create`；`PUT /{id}` → `permission:update`；`DELETE /{id}` → `permission:delete`。

**业务模块（详表见各模块计划）**

| 模块 | 权限码 → 路由 |
|---|---|
| 供应商 `/providers` | `provider:list`：GET 列表/详情；`provider:create`：POST；`provider:update`：PUT；`provider:delete`：DELETE；`provider:test`：POST `/{id}/test` |
| 模型 `/models` | `model:list`：GET 列表/详情；`model:create`：POST；`model:update`：PUT；`model:delete`：DELETE |
| Prompt `/prompts` | `prompt:list`：GET 列表/详情/versions；`prompt:create`：POST；`prompt:update`：PUT；`prompt:publish`：POST publish/rollback；`prompt:delete`：DELETE |
| 知识库 `/knowledge-bases` | `knowledge:list`：GET 列表/详情/documents/segments；`knowledge:create`：POST 知识库；`knowledge:update`：PUT 知识库/config/segments；`knowledge:upload`：POST documents 与 retry；`knowledge:delete`：DELETE 知识库/document/segment；`knowledge:retrieve`：POST retrieval-test |
| 工具 `/tools` | `tool:list`：GET 列表/详情；`tool:create`：POST；`tool:update`：PUT、enable、disable；`tool:test`：POST test；`tool:delete`：DELETE |
| Agent `/agents` | `agent:list`：GET 列表/详情/versions；`agent:create`：POST；`agent:update`：PUT、start、stop；`agent:publish`：POST publish/rollback；`agent:delete`：DELETE |

### 2.7 权限码目录与默认授权矩阵（种子数据设计）

**权限码目录（V2 完整 44 个细粒度码 + 5 个保留通配码；`*` 为可选不落种子）**

| 资源 | 细粒度权限码 |
|---|---|
| 用户 | `user:list`、`user:create`、`user:update`（预留）、`user:delete`、`user:assign` |
| 角色 | `role:list`、`role:create`、`role:update`、`role:delete`、`role:assign` |
| 权限 | `permission:list`、`permission:create`、`permission:update`、`permission:delete` |
| 供应商 | `provider:list`、`provider:create`、`provider:update`、`provider:delete`、`provider:test` |
| 模型 | `model:list`、`model:create`、`model:update`、`model:delete` |
| Prompt | `prompt:list`、`prompt:create`、`prompt:update`、`prompt:delete`、`prompt:publish` |
| 知识库 | `knowledge:list`、`knowledge:create`、`knowledge:update`、`knowledge:delete`、`knowledge:upload`、`knowledge:retrieve` |
| 工具 | `tool:list`、`tool:create`、`tool:update`、`tool:delete`、`tool:test` |
| Agent | `agent:list`、`agent:create`、`agent:update`、`agent:delete`、`agent:publish` |
| 通配（保留） | `agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*` |

**默认授权矩阵（admin 全量；operator / viewer 见 PRD 3.5）**

- `admin`：全部权限码（含既有 5 个通配码与 V2 新增细粒度码）。
- `operator`：`user:list`、`role:list`、`permission:list`、`provider:list`、`model:list`；`prompt` 的 list/create/update/publish；`knowledge` 的 list/create/update/upload/retrieve；`tool` 的 list/create/update/test；`agent` 的 list/create/update/publish。不含任何 `*:delete`，不含用户/角色/权限的 create/update/delete/assign，不含供应商/模型写操作与 `provider:test`。
- `viewer`：仅全部 `*:list` 类 9 个码（`user:list`、`role:list`、`permission:list`、`provider:list`、`model:list`、`prompt:list`、`knowledge:list`、`tool:list`、`agent:list`），不含 `knowledge:retrieve` 及其他非 list 操作。

**种子同步规则（SEED-01 ~ SEED-07）**

1. 按 `code` 补齐缺失权限码；已存在的不修改、不删除、不重复创建。
2. 补齐内置角色 `admin`、`operator`、`viewer`；已存在则复用，不修改名称/描述。
3. 本次新建的内置角色按矩阵授予（`admin` 获全部权限码含通配码）；本次新插入的权限码按矩阵授予已存在的内置角色；**已存在的角色-权限关联一律原样保留**。
4. 移除 `seed_auth` 开头的 `if await _count(db, User): return` 早退守卫，改为：权限/角色/关联同步始终执行；演示账号 `admin` 仅在用户表无该用户时创建。
5. 重复执行新增权限数/角色数/关联数均为 0，并输出同步摘要。

---

## 三、UI 设计（PC Web 静态原型体系）

### 3.1 视觉规范（沿用 `docs/design/ui/ChenguangAgentDesign.md` 与现有 `docs/ui/*.html`）

| 维度 | 规范 |
|---|---|
| 主色 | `#2C3E50` 深蓝灰；强调 `#EFA47F` 暖金；辅助 `#1ABC9C` 薄荷绿；中性背景 `#F5F5F5`；危险操作 `#D7393B` |
| 字体 | 正文 Inter / 无衬线，标题与强调 Playfair Display；基础字号 16px，行高 1.5；页面主标题 32px |
| 布局 | 左侧固定侧边栏 240px（窄屏可折叠、仅图标）；主内容区 12 栅格自适应；页头面包屑以 `>` 分隔 |
| 组件 | 卡片圆角 4px、阴影、内边距 16px；表格固定表头、斑马纹 `#F9F9F9`；行尾操作按钮 hover 显示，删除为红色文字无底色 |
| 交互 | 搜索回车或 500ms 防抖（触发前取消上一次请求）；删除/危险操作二次确认弹窗；表单 blur 校验即时提示；行点击进详情 |
| 可访问性 | WCAG AA 对比度 ≥ 4.5:1；语义化标签；`prefers-reduced-motion` 降级动效 |
| 权限态 | 无权限按钮隐藏或禁用（保留布局占位可选）；无权限路由展示 403 页面，不渲染页面内容；水合加载态用骨架屏/居中加载提示 |

### 3.2 页面清单与权限

| 页面路由 | 原型参考 | 进入权限 | 页面内受控操作 |
|---|---|---|---|
| `/login` | `app/src/pages/Login.tsx`（验证码 + 用户名 + 密码） | 公开 | 登录；登录成功拉取 `/users/me` 后跳转 |
| `/` 工作台、`/profile`、`/settings` | `docs/ui/v1_dashboard.html` | 仅登录 | — |
| `/system/users` | `docs/ui/v9_system.html` + `app/src/pages/system/Users.tsx` | `user:list` | 创建 `user:create`；分配角色 `user:assign`；删除 `user:delete` |
| `/system/roles` | `docs/ui/v9_system.html` + `app/src/pages/system/Roles.tsx` | `role:list` | 创建 `role:create`；编辑 `role:update`；分配权限 `role:assign`；删除 `role:delete` |
| `/system/permissions` | `docs/ui/v9_system.html` + `app/src/pages/system/Permissions.tsx` | `permission:list` | 创建 `permission:create`；编辑 `permission:update`；删除 `permission:delete` |
| `/system/api-keys`、`/system/audit`、`/system/alerts`、`/system/settings` | `docs/ui/v9_system.html` | 仅登录（Mock 页面，本期不控权） | — |
| 403 页面 | 新增（复用布局内空状态） | 已登录但无路由权限 | 返回工作台 / 重新拉取权限 |

### 3.3 菜单过滤规则（FE-03）

- 业务菜单：`/agents` 需 `agent:list`；`/models` 需 `model:list`；`/models/providers` 需 `provider:list`。
- 「模型管理」菜单（FE-03 父菜单规则落地）：改为分组/子菜单，包含子项「模型」（`/models`，`model:list`）与「模型供应商」（`/models/providers`，`provider:list`）；父菜单在 `model:list || provider:list` 任一满足时显示；若用户仅有 `provider:list` 而无 `model:list`，父项点击直达 `/models/providers`（或默认展开并仅展示供应商子项），避免点击到无权限的 `/models` 触发 403。`/prompts` 需 `prompt:list`；`/knowledge` 需 `knowledge:list`；`/tools` 需 `tool:list`。
- 「系统设置」分组：用户/角色/权限菜单分别需 `user:list` / `role:list` / `permission:list`；api-keys / audit / alerts / settings 仅需登录保持显示；仅当分组全部子项不可见时隐藏该分组。
- **系统页跨权限依赖降级**：用户管理页加载角色下拉需 `role:list`，角色管理页加载权限列表需 `permission:list`；自定义角色仅拥有单页权限时，页面应隐藏/禁用依赖的下拉选择并提示「需要 `role:list` / `permission:list` 权限」，不得白屏或反复弹 403。默认 `admin/operator/viewer` 同时拥有三者的 `*:list` 权限，默认场景不受影响。
- 工作台、个人信息、个人设置仅需登录；会话、统计分析页面仅需登录（后端无接口，本期不控权）。
- 前端 `hasPermission(code)` 匹配顺序：`is_superuser` → 拥有 `*` → 拥有 `<资源>:*`（按 `:` 前缀匹配）→ 精确匹配；与后端 `core/permissions.py` 语义一致。

### 3.4 页面状态与关键交互

| 场景 | 表现 |
|---|---|
| 启动/刷新水合（FE-01a） | `status=loading` 时渲染全屏加载态，不渲染菜单与页面；成功后按权限渲染；`/users/me` 返回 401 则清除登录态跳 `/login`；其他失败显示错误提示 + 「重试」按钮（调用 `refreshMe`） |
| 路由无权限 | `PermissionGuard` 渲染 403 页，包含「无权限执行此操作」与返回首页按钮 |
| 接口业务 401 | `apiClient` 清 token 与权限缓存并跳 `/login`，不保留上一账号权限 |
| 接口业务 403 | 页面捕获 `ForbiddenError`，toast/提示「无权限执行此操作」，不泄露服务端内部信息 |
| 退出登录/切换账号 | 清空 token、用户与权限缓存，重新登录后重新拉取 `/users/me` |
| 角色权限调整后 | 被调整用户刷新页面（重新拉取 `/users/me`）后菜单/按钮同步变化 |
| 提权保护提示 | 非超管在用户/角色页尝试越权操作时展示 403 错误提示（前端可置灰入口，最终以后端校验为准） |
| Mock 模式 | 返回 `is_superuser=true` 与全量权限，现有页面功能不变，不出现 403 |

---

## 四、数据库设计

> V2 约束：不新增表、不改表字段、无迁移。以下概念模型与物理模型以现有 ORM 为准（`src/modules/user/model.py`、`role/model.py`、`permission/model.py`、`src/core/base_model.py`）。所有继承 `BaseModel` 的实体表包含公共字段：`id` BigInt 自增主键（SQLite 变体 Integer）、`created_at`、`updated_at`（`updated_at` 为 SQLAlchemy `onupdate` 应用层维护）；`user_roles / role_permissions` 为关联表，仅含复合主键，无 `id` 与时间戳字段。

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class User {
      +bigint id
      +string username
      +string email
      +string hashed_password
      +bool is_active
      +bool is_superuser
      +datetime last_login
      +datetime created_at
      +datetime updated_at
    }
    class Role {
      +bigint id
      +string code
      +string name
      +string description
      +datetime created_at
      +datetime updated_at
    }
    class Permission {
      +bigint id
      +string code
      +string name
      +string description
      +datetime created_at
      +datetime updated_at
    }
    class UserRole {
      +bigint user_id
      +bigint role_id
    }
    class RolePermission {
      +bigint role_id
      +bigint permission_id
    }
    User "1" -- "*" UserRole : 分配
    Role "1" -- "*" UserRole : 属于
    Role "1" -- "*" RolePermission : 授予
    Permission "1" -- "*" RolePermission : 被授予
    User "1" .. "*" Role : 多对多(user_roles)
    Role "1" .. "*" Permission : 多对多(role_permissions)
```

说明：`UserRole`、`RolePermission` 为关联表（复合主键）。`is_superuser` 为独立于角色关联的全局放行标记；`code` 为权限匹配的业务键。

### 4.2 物理模型（ER 图）

```mermaid
erDiagram
    USERS {
        bigint id PK "主键 自增"
        varchar username UK "用户名"
        varchar email UK "邮箱"
        varchar hashed_password "bcrypt 密码哈希"
        boolean is_active "是否启用 默认true"
        boolean is_superuser "是否超级管理员 默认false"
        datetime last_login "最后登录时间"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    ROLES {
        bigint id PK "主键 自增"
        varchar code UK "角色编码"
        varchar name "角色名称"
        varchar description "角色描述"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    PERMISSIONS {
        bigint id PK "主键 自增"
        varchar code UK "权限编码 资源:操作"
        varchar name "权限名称"
        varchar description "权限描述"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    USER_ROLES {
        bigint user_id PK,FK "用户ID 级联删除"
        bigint role_id PK,FK "角色ID 级联删除"
    }
    ROLE_PERMISSIONS {
        bigint role_id PK,FK "角色ID 级联删除"
        bigint permission_id PK,FK "权限ID 级联删除"
    }
    USERS ||--o{ USER_ROLES : "拥有"
    ROLES ||--o{ USER_ROLES : "被分配"
    ROLES ||--o{ ROLE_PERMISSIONS : "包含"
    PERMISSIONS ||--o{ ROLE_PERMISSIONS : "被包含"
```

### 4.3 物理表结构

**users**

| 字段 | 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| id | BIGINT（SQLite INTEGER） | PK, AUTO_INCREMENT | 主键 |
| username | VARCHAR(50) | NOT NULL, UNIQUE, INDEX | 用户名 |
| email | VARCHAR(100) | NOT NULL, UNIQUE, INDEX | 邮箱 |
| hashed_password | VARCHAR(255) | NOT NULL | bcrypt 哈希 |
| is_active | BOOLEAN | NOT NULL, DEFAULT true | 禁用后所有请求 401 |
| is_superuser | BOOLEAN | NOT NULL, DEFAULT false | 超管全权限放行 |
| last_login | DATETIME | NULL | 登录成功更新 |
| created_at | DATETIME | DEFAULT now | 创建时间 |
| updated_at | DATETIME | DEFAULT now, ON UPDATE now | 更新时间 |

**roles**

| 字段 | 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| id | BIGINT | PK, AUTO_INCREMENT | 主键 |
| code | VARCHAR(100) | NOT NULL, UNIQUE | 内置：`admin` / `operator` / `viewer` |
| name | VARCHAR(100) | NOT NULL | 角色名称 |
| description | VARCHAR(200) | NULL | 描述 |
| created_at / updated_at | DATETIME | DEFAULT now | 时间戳 |

**permissions**

| 字段 | 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| id | BIGINT | PK, AUTO_INCREMENT | 主键 |
| code | VARCHAR(100) | NOT NULL, UNIQUE | `资源:操作` 或 `资源:*` |
| name | VARCHAR(100) | NOT NULL | 权限名称 |
| description | VARCHAR(200) | NULL | 描述 |
| created_at / updated_at | DATETIME | DEFAULT now | 时间戳 |

**user_roles**

| 字段 | 类型 | 约束 | 说明 |
|---|---|---|---|
| user_id | BIGINT | PK, FK → users.id ON DELETE CASCADE | 用户 |
| role_id | BIGINT | PK, FK → roles.id ON DELETE CASCADE | 角色 |

**role_permissions**

| 字段 | 类型 | 约束 | 说明 |
|---|---|---|---|
| role_id | BIGINT | PK, FK → roles.id ON DELETE CASCADE | 角色 |
| permission_id | BIGINT | PK, FK → permissions.id ON DELETE CASCADE | 权限 |

### 4.4 数据规则与非持久化数据

- 验证码：Redis/fakeredis，键 `captcha:{key}`，TTL 5 分钟，一次性消费；不落库。
- JWT：无状态 HS256，payload `sub`（用户 id）、`username`、`email`，默认 30 分钟；不落库。
- 权限匹配实时查库：`get_current_user` 通过 `lazy="selectin"` 加载用户角色与角色权限，不引入 Redis 权限缓存。
- 种子数据仅操作 `permissions / roles / role_permissions / users`，幂等规则见 2.7。

---

## 五、实施任务分解（仅文档规划，不含代码）

### Task 1：错误码常量与验证码错误码整改

**Files:**
- Modify: `src/core/exceptions.py`
- Modify: `src/modules/captcha/service.py`
- Test: `test/test_rbac.py`（验证码相关用例）

**Interfaces:**
- Consumes: 现有 `BizException(code, message)`
- Produces: 常量 `ERR_UNAUTHORIZED=401`、`ERR_FORBIDDEN=403`、`ERR_CAPTCHA_EXPIRED=10001`、`ERR_USER_NOT_FOUND=10002`、`ERR_WRONG_PASSWORD=10003`、`ERR_USER_DISABLED=10004`、`ERR_CAPTCHA_WRONG=10005` 及统一消息（401「未登录或登录已过期」、403「无权限执行此操作」、10005「验证码错误」）

- [ ] **Step 1: 列出错误码用例并显式命名**：`test_captcha_expired_returns_10001`（不存在/过期 `10001`）；`test_captcha_wrong_returns_10005`（内容错误 `10005`，不再为 `10002`）；`test_login_user_not_found_10002`；`test_login_wrong_password_10003`；`test_login_disabled_user_10004`。
- [ ] **Step 2: 先行运行** `pytest test/test_rbac.py -v -k "captcha or login_user or login_wrong or login_disabled"`，确认 `test_captcha_wrong_returns_10005` 因当前返回 `10002` 而失败，其余登录错误码用例作为回归锁定通过。
- [ ] **Step 3: 补齐异常常量** 并在验证码服务中改用 `10005` 与统一消息，不散落魔法数字。
- [ ] **Step 4: 运行** `pytest test/test_rbac.py -v -k "captcha or login_user or login_wrong or login_disabled"`，确认全部通过。
- [ ] **Step 5: 提交** 单行中文摘要（如「RBAC 错误码与验证码错误码整改」）。

### Task 2：统一 401 认证处理

**Files:**
- Modify: `src/utils/jwt_utils.py`
- Modify: `src/core/deps.py`
- Test: `test/test_rbac.py`（认证用例）

**Interfaces:**
- Consumes: Task 1 的 `ERR_UNAUTHORIZED` 与统一消息；现有 `get_current_user` 返回 `User`
- Produces: `oauth2_scheme` 为 `auto_error=False`；`get_current_user` 对缺 token/解析失败/过期/用户不存在/禁用统一抛 `BizException(401, "未登录或登录已过期")`

- [ ] **Step 1: 定义测试断言**：`test_missing_token_returns_biz_401`（无 Authorization 头 → HTTP 200 且 body.code=401）、`test_invalid_or_expired_token_returns_401`、`test_disabled_user_token_returns_401`；公开接口白名单 `test_public_routes_anonymous_ok`。
- [ ] **Step 2: 运行** 上述测试确认缺 token 场景当前返回 FastAPI 原生 HTTP 401 而失败。
- [ ] **Step 3: 修改 OAuth2 scheme 与 `get_current_user`**，保证所有失败分支均走统一响应体，且每次请求查库校验 `is_active`。
- [ ] **Step 4: 运行** `pytest test/test_rbac.py -v -k "token or public"` 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 3：权限基础设施与 `/users/me` 升级

**Files:**
- Create: `src/core/permissions.py`
- Modify: `src/modules/user/schema.py`
- Modify: `src/modules/user/api.py`
- Test: `test/test_rbac.py`

**Interfaces:**
- Consumes: `get_current_user`
- Produces:
  - 权限匹配纯函数：`matcher(is_superuser: bool, user_permissions: set[str] | list[str], required_code: str) -> bool`（仅纯值入参，不依赖 ORM 对象）；规则 `is_superuser` → `*` → `<资源>:*` 前缀 → 精确。`require_permission` 层负责从 `User` 提取 `is_superuser` 与权限码集合后调用。
  - 有效权限提取：入参 `User`（含 roles/permissions）与数据库全部权限码查询结果，返回去重排序列表；普通用户为角色权限码并集，超管为系统全部权限码。
  - 依赖工厂 `require_permission(code: str)`：内部依赖 `get_current_user`，超管放行，不匹配抛 `BizException(403, "无权限执行此操作")`。
  - `CurrentUserRead`：`id/username/email/is_active/is_superuser/roles[RoleBrief]/permissions: string[]`；`RoleBrief` 仅 `id/code/name/description`，不含嵌套权限数组。

- [ ] **Step 1: 定义测试断言**：`test_me_requires_login`（匿名 401、已登录 200）；`test_me_superuser_returns_all_permissions`（`is_superuser=true` 且权限码覆盖系统全部权限）；`test_me_normal_user_roles_and_union_sorted`（roles 为精简结构、permissions 去重排序）；权限匹配纯函数单元测试 `test_permission_matcher_exact_prefix_wildcard_superuser`（精确码、`资源:*` 前缀、`*`、超管放行、不匹配拒绝）。端点级授权（授予权限立即生效、`agent:*` 全放行、超管绕过）归入 Task 7，待各业务模块路由挂载权限依赖后验证。
- [ ] **Step 2: 运行** 上述用例确认失败（权限基础设施与响应结构尚未实现）。
- [ ] **Step 3: 实现权限基础设施与 `CurrentUserRead`**，`/users/me` 保持仅登录依赖，路由顺序保持在 `/users/{user_id}` 之前。
- [ ] **Step 4: 运行** `pytest test/test_rbac.py -v -k "me or matcher"` 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 4：RBAC 模块路由权限挂载（user / role / permission）

> 任务边界：本任务只挂载 RBAC 自身路由（`users`、`roles`、`permissions`）。业务模块路由由各模块计划的权限任务挂载（provider Task 3、model Task 3、prompt Task 3、knowledge Task 3、tool Task 3、agent Task 4），RBAC Task 7 负责全路由矩阵整合验收。统一建议执行顺序（与 README 第五节一致）：RBAC Task 1–3 → 各业务模块后端权限挂载与功能任务（其中 `agent-plan.md` Task 3 依赖 `model-plan.md` Task 2；各模块权限矩阵测试须自建权限/角色夹具或使用独立临时库，不依赖 `init_data.py` 种子）→ RBAC Task 4、Task 8–9 → RBAC Task 10（须在 Task 8–9 之后）→ 各模块前端权限任务与 `conversation/analytics` 的 Task 1–2 → RBAC Task 5–7、11–12（Task 5–6 须先于 Task 7；Task 7 须在全部业务模块权限挂载完成后执行；Task 11–12 最后收口）。

**Files:**
- Modify: `src/modules/user/api.py`、`role/api.py`、`permission/api.py`
- Test: `test/test_rbac.py`

**Interfaces:**
- Consumes: Task 3 的 `require_permission(code)`
- Produces: `users / roles / permissions` 路由按 2.6 映射表挂载单一权限依赖；`GET /users/me` 仅登录；公开白名单 4 接口不挂载认证。业务模块路由挂载不在本任务范围。

- [ ] **Step 1: RBAC 路由测试**：`test_rbac_routes_403_without_permission` 遍历用户/角色/权限中**除仅登录的 `GET /users/me` 外**需权限码的全部路由，无权限普通用户访问均返回 `code=403`；`test_rbac_routes_allow_after_grant` 授予对应权限后访问不再 403；`test_route_order_me_and_search_not_shadowed` 校验 `/users/me`、`/users/search`、`/roles/search`、`/permissions/search` 可达且不被动态段捕获。全路由（含业务模块）参数化矩阵测试与端点级授权测试在 Task 7 执行。
- [ ] **Step 2: 运行** `pytest test/test_rbac.py -v -k "rbac_routes or route_order or me"` 确认未挂载路由的用例失败。
- [ ] **Step 3: 挂载 RBAC 自身路由权限依赖**，不改动路由声明顺序、不改变响应结构。
- [ ] **Step 4: 运行** `pytest test/test_rbac.py -v -k "rbac_routes or route_order or me"` 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 5：提权保护（AUTHZ-08 / Q7）

**Files:**
- Modify: `src/modules/user/service.py`、`src/modules/role/service.py`、`src/modules/permission/service.py`、`src/modules/user/api.py`、`src/modules/role/api.py`
- Test: `test/test_rbac.py`

**Interfaces:**
- Consumes: `get_current_user`、`ERR_FORBIDDEN`
- Produces: `assign_roles`、`assign_permissions`、`delete_user`、`delete_role` 接收当前用户参数；非超管分配 `admin` 角色、非超管修改 `admin` 角色权限、任何用户（含超管）删除当前登录用户自己、任何用户（含超管）删除内置 `admin` 角色均抛 `BizException(403, "无权限执行此操作")`；删除用户/角色/权限时显式清理关联表，不残留孤立 `user_roles / role_permissions`。

- [ ] **Step 1: 定义测试断言**：`test_privilege_non_superuser_cannot_assign_admin_role`、`test_privilege_non_superuser_cannot_modify_admin_permissions`、`test_privilege_user_cannot_delete_self`、`test_privilege_builtin_admin_role_cannot_be_deleted`、`test_privilege_superuser_cannot_delete_builtin_admin_role`（超管删除内置 `admin` 角色同样 403）以及 `test_privilege_superuser_cannot_delete_self`（超管删除自己同样 403）；超管执行其余允许操作成功；`test_delete_permission_cleans_role_associations`（删除权限后 `role_permissions` 无残留，不依赖 SQLite 外键）。
- [ ] **Step 2: 运行** 确认失败。
- [ ] **Step 3: 在 Service 层加入校验**，API 层传入当前登录用户；删除用户/角色时显式清理 `user_roles / role_permissions`，删除权限时显式清理 `role_permissions`（或在连接层开启 SQLite 外键），确保本地 SQLite 下不残留孤立关联记录。
- [ ] **Step 4: 运行** `pytest test/test_rbac.py -v -k "privilege or delete_permission"` 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 6：`init_data.py` 幂等同步与旧库兼容

**Files:**
- Modify: `init_data.py`
- Test: `test/test_rbac.py`（种子同步用例，使用独立临时 SQLite DB，不污染 `chenguang.db`）

**Interfaces:**
- Consumes: ORM 模型 `User/Role/Permission/user_roles/role_permissions`
- Produces: 幂等 RBAC 同步函数，返回摘要（新增权限数、新增角色数、新增关联数）；早退守卫改造为「始终同步 RBAC，仅演示账号不存在时创建」。

- [ ] **Step 1: 定义测试断言**：`test_seed_sync_on_v1_snapshot`（V1 快照：已有用户、12 个权限码、无 viewer；执行后补齐新权限码与 viewer、按矩阵为新权限码补关联、不重复创建演示用户、管理员手工移除的既有关联不被恢复）；`test_seed_idempotent_second_run`（第二次执行三类新增计数均为 0）。
- [ ] **Step 2: 运行** 确认失败。
- [ ] **Step 3: 改造种子脚本**（权限目录、三角色、矩阵、同步规则、早退守卫、摘要输出）。
- [ ] **Step 4: 运行** `pytest test/test_rbac.py -v -k seed` 通过，并核对输出摘要字段。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 7：RBAC 后端全量测试整合与角色验收

> 执行前置：各业务模块路由权限挂载任务已完成（provider Task 3、model Task 3、prompt Task 3、knowledge Task 3、tool Task 3、agent Task 4）。

**Files:**
- Create/Complete: `test/test_rbac.py`

**Interfaces:**
- Consumes: Task 1–6 全部实现 + 各业务模块路由权限挂载实现
- Produces: 覆盖 PRD 3.10 验收 #1–#12、#18 的自动化测试：全路由参数化矩阵、端点级授权（权限实时生效、`agent:*` 通配、超管放行）、角色矩阵验收。

- [ ] **Step 1: 补齐跨模块与验收用例**：
  - 全路由矩阵：`test_all_protected_routes_403_without_permission`（遍历 PRD 3.4.2 中除仅登录的 `GET /users/me` 外需权限码的全部受保护路由，无权限均 403）、`test_all_routes_allow_after_grant`（逐路由授予对应权限后不再 403）；
  - 端点级授权：`test_permission_change_takes_effect_without_relogin`（授予 `agent:list` 后不重登立即成功，未授 `agent:create` 仍 403）、`test_wildcard_permission_matches_resource`（`agent:*` 允许 Agent 全部操作）、`test_superuser_bypasses_permission_check`（超管访问全部受保护路由成功）；
  - 角色矩阵：`test_viewer_permission_matrix`（`*:list` 成功、全部非 list 路由 403）、`test_operator_permission_matrix`（按矩阵成功，删除类、用户/角色/权限/供应商/模型写操作及 `provider:test` 均 403）、`test_login_success_updates_last_login`（登录成功更新 `last_login`）。
- [ ] **Step 2: 运行** `pytest test/test_rbac.py -v` 确认全部通过。
- [ ] **Step 3: 回归** `pytest` 确认原有测试不依赖新鉴权且不污染 `chenguang.db`。
- [ ] **Step 4: 提交** 单行中文摘要。

### Task 8：前端 API 客户端与类型扩展

**Files:**
- Modify: `app/src/services/api/client.ts`、`app/src/services/api/system.ts`、`app/src/services/api/auth.ts`、`app/src/services/auth.ts`、`app/src/services/mock/auth.ts`

**Interfaces:**
- Consumes: 后端统一响应 `{code,message,data}` 与 `/users/me` 新结构
- Produces: 新增 `CurrentUser extends BackendUser`（含 `is_superuser`、`roles: RoleBrief[]`、`permissions: string[]`，仅 `/users/me` 使用，`BackendUser` 保持供用户列表等接口使用）；`apiClient` 按 body.code 处理 401（清 token/缓存并跳 `/login`）与 403（抛 `ForbiddenError`）；`authService.getCurrentUser()` 作为唯一水合入口（真实模式经 `api/auth.ts` 复用 `apiSystemService.getCurrentUser()` 的 `/users/me` 调用实现，Mock 返回全量权限/超管）与 `authService.logout()` 清空 token 与权限缓存。

- [ ] **Step 1: 手工验证用例**：模拟响应 body `{code:401}` 且 HTTP 200 → 自动清登录态跳转；模拟 `{code:403}` → 页面捕获无权限错误提示；成功响应解析 `data` 不变。
- [ ] **Step 2: 修改客户端与类型**，保持现有调用方签名兼容。
- [ ] **Step 3: 运行前端检查** `cd app && npm run lint` 与 `npm run build` 通过。
- [ ] **Step 4: 提交** 单行中文摘要。

### Task 9：AuthContext 水合与权限判断能力

**Files:**
- Create: `app/src/contexts/AuthContext.tsx`、`app/src/hooks/usePermission.ts`
- Modify: `app/src/pages/Login.tsx`、`app/src/main.tsx`（挂载 Provider）
- Note: `services/auth.ts` 与 `mock/auth.ts` 的 `getCurrentUser/logout` 改动已在 Task 8 一次性完成，本任务仅消费，不重复修改。

**Interfaces:**
- Consumes: `authService.getCurrentUser()`、Task 8 的 `CurrentUser` 类型、`apiClient` 401 处理
- Produces: `AuthProvider`、`useAuth()` 暴露 `user / permissions / isSuperuser / status / login / logout / refreshMe / hasPermission(code)`；`status ∈ loading | ready | error | unauthenticated`；`usePermission()` 导出 `hasPermission(code)`，与后端同一匹配规则。

- [ ] **Step 1: 手工验证用例（FE-01a）**：本地有 token 刷新受保护路由 → 先显示加载态并拉取 `/users/me`，不闪 403；拉取成功按权限渲染；返回 401 → 清态跳 `/login`；网络失败 → 显示可重试错误；Mock 模式返回 `is_superuser=true` 与全量权限。
- [ ] **Step 2: 实现上下文与水合逻辑**，`Login.tsx` 改用 `useAuth().login` 完成水合后跳转，确保切换账号/退出后权限不残留。
- [ ] **Step 3: 运行** `npm run lint`、`npm run build` 通过。
- [ ] **Step 4: 提交** 单行中文摘要。

### Task 10：路由守卫与菜单过滤

**Files:**
- Modify: `app/src/components/AuthGuard.tsx`、`app/src/layouts/DashboardLayout.tsx`、`app/src/App.tsx`
- Create: `app/src/components/PermissionGuard.tsx`、`app/src/components/Forbidden.tsx`

**Interfaces:**
- Consumes: Task 9 `useAuth` / `usePermission`
- Produces: `PermissionGuard` 接收 `required: string | string[]`（数组为全部满足）；403 页；侧边栏过滤函数按 FE-03 规则生成可见菜单（「模型管理」含 `/models` 与 `/models/providers` 子项，仅 `provider:list` 时父项直达 `/models/providers`）；`App.tsx` 按本计划 3.2 与各业务模块计划 3.1 的路由-权限映射表配置全部路由进入权限（含 `/agents/create` 需 `agent:create`、`/agents/:id/edit` 需 `agent:update && agent:list` 等 create/edit 子路由）；`DashboardLayout` 退出登录改用 `useAuth().logout` 清空内存权限缓存。系统用户/角色页依赖下拉的降级提示归入 Task 11。

- [ ] **Step 1: 手工验证用例**：无权限用户登录后不显示无权菜单；手动输入无权限路由显示 403 页面；`/models/providers` 在仅 `provider:list` 时可见且父菜单显示；系统设置分组仅全部子项不可见时隐藏。
- [ ] **Step 2: 实现守卫与过滤**，更新布局（含退出走 `useAuth().logout`）与路由表。
- [ ] **Step 3: 运行** `npm run lint`、`npm run build` 通过。
- [ ] **Step 4: 提交** 单行中文摘要。

### Task 11：系统页面按钮控制与全局权限按钮回归验收

> 任务边界：业务模块页面按钮由各模块计划的前端任务实施（provider Task 4、model Task 4、prompt Task 4、knowledge Task 4、tool Task 4、agent Task 5）；本任务负责系统管理三页（用户/角色/权限）的按钮控制，并对业务页面做回归验收，仅修补遗漏。

**Files:**
- Modify: `app/src/pages/system/Users.tsx`、`Roles.tsx`、`Permissions.tsx`
- Verify: `app/src/pages/agent/*`、`model/*`、`prompt/*`、`knowledge/*`、`tool/*`

**Interfaces:**
- Consumes: `usePermission().hasPermission`
- Produces: 系统页按 PRD 3.9.1 页面内受控操作映射隐藏或禁用按钮；系统用户/角色页在缺少 `role:list` / `permission:list` 时对依赖下拉（用户页角色选择、角色页权限选择）做降级提示（隐藏/禁用并提示所需权限，不白屏）；业务页面回归清单无遗漏（新建/编辑/删除/发布/上传/重试/测试/启停等入口与服务端权限码一致）。

- [ ] **Step 1: 按页面映射表逐项核对**（对照 `PRD 3.9.1`、本计划 3.2 与各模块计划 UI 章节）列出缺口，业务页面缺口记录后回补；确认系统用户/角色页在缺少 `role:list` / `permission:list` 时的下拉降级行为。
- [ ] **Step 2: 实现系统页按钮控制与依赖下拉降级**，并回补业务页遗漏，仅做体验优化，不替代后端校验；403 页与错误提示文案统一「无权限执行此操作」。
- [ ] **Step 3: 运行** `npm run lint`、`npm run build` 通过。
- [ ] **Step 4: 提交** 单行中文摘要。

### Task 12：Mock 兼容、文档同步与最终验收

**Files:**
- Verify: `app/src/services/mock/auth.ts`（Mock 全量权限/超管行为回归，不再修改）
- Modify: `docs/PROJECT_SPEC.md`（RBAC 章节注明以 V2 为准）、`CLAUDE.md`、`AGENTS.md`（如涉及鉴权约定）

**Interfaces:**
- Consumes: Task 1–11
- Produces: Mock 模式全量权限可用；文档与实现一致；验收 #13–#18 通过。

- [ ] **Step 1: 在 `VITE_USE_MOCK=true` 下回归** 现有页面功能不受影响（验收 #16）。
- [ ] **Step 2: 执行人工验收清单**：无权限菜单隐藏、无权限路由 403、按钮不可见/禁用、业务 401 跳登录、403 提示、管理员调权后刷新生效、刷新水合不闪 403。
- [ ] **Step 3: 同步项目文档**，确认无旧的「仅 HTTP 401 跳转」或「验证码错误 10002」描述残留。
- [ ] **Step 4: 全量测试**：`pytest`、`cd app && npm run lint && npm run build` 全部通过。
- [ ] **Step 5: 提交** 单行中文摘要。

---

## 六、验收对照（PRD 3.10）

| 验收编号 | 覆盖任务 | 验证方式 |
|---|---|---|
| #1–#4 认证 | Task 1、2、7 | `pytest test/test_rbac.py -k "auth or login or captcha or token or public"` |
| #5–#10 授权 | Task 3、4、7 | `pytest test/test_rbac.py -k "permission or routes or rbac_routes or route_order or effect or me or wildcard or superuser"` |
| #11 旧库种子同步 | Task 6 | `test_seed_sync_on_v1_snapshot` + 摘要输出 |
| #12 角色矩阵 | Task 6、7 | `pytest test/test_rbac.py -k "viewer_permission_matrix or operator_permission_matrix"` |
| #13–#16 前端权限与 Mock | Task 8–12 | 人工验收 + `npm run lint` / `npm run build` |
| #17 刷新水合 | Task 9、10 | 浏览器刷新与失效 token 场景 |
| #18 提权保护 | Task 5、7 | `pytest test/test_rbac.py -k privilege` |

## 七、风险与依赖

- 业务异常返回 HTTP 200：前端一切判断必须以 body.code 为准；第三方网关若按 HTTP 状态判断会误判（PRD 第五章已记录）。
- Token 无服务端失效：已签发 token 在 30 分钟内仍有效，依赖每次请求查库 `is_active` 拦截禁用用户；不提供登出接口。
- 权限变更前端生效时机：后端实时；前端需刷新或重新拉取 `/users/me`。
- 仅功能级权限：无数据级隔离。
- 路由顺序与依赖注入改造牵涉全部模块 `api.py`，必须先跑参数化路由测试锁定现有路径。
- 种子脚本测试必须使用独立临时数据库，避免污染 `chenguang.db`。
- **SQLite 外键默认关闭**：本地 `sqlite+aiosqlite` 未注册 `PRAGMA foreign_keys=ON`，而 `BaseRepository.delete_by_id` 直接执行 SQL `DELETE`；删除用户/角色/权限时关联表（`user_roles / role_permissions`）清理不应依赖数据库级联，需在 Service 显式删除关联或在连接层开启外键 PRAGMA（非表结构迁移）。测试夹具应验证关联清理，尤其是 `permission/service.py` 的删除权限路径。
