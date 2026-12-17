# 辰光Agent平台 — 项目需求说明书 V2

| 项目 | 内容 |
|---|---|
| 文档版本 | V2.0（草案） |
| 编写日期 | 2026-12-17 |
| 基线文档 | `docs/PROJECT_SPEC.md`（V1） |
| 文档状态 | 已审查通过（2026-12-17） |
| 本文档用途 | V2 迭代需求对齐与验收依据，覆盖 RBAC（认证 + 授权）完整需求与「智能助手」规划占位 |

---

## 一、V2 变更摘要

V1 已交付 Agent / 模型 / 供应商 / Prompt / 知识库 / 工具 / 用户 / 角色 / 权限等业务模块，并完成登录（验证码 + JWT + bcrypt）和用户-角色-权限的基础管理界面。V2 新增两项内容：

| 序号 | 需求 | 本期范围 |
|---|---|---|
| 1 | **RBAC 模块**：认证（登录）+ 授权（判断某用户是否有权限操作某资源） | ✅ 本期实现 |
| 2 | **智能助手** | ⏸ 规划中，后续实现（本文档仅保留占位与待对齐事项） |

**关键结论（基于现有代码盘点）**：

1. **认证已基本具备**：`POST /api/v1/auth/login`（验证码校验 + 用户名密码校验 + JWT 签发）与 `get_current_user`（`src/core/deps.py`）已实现。
2. **授权仅有数据模型，未落地**：`users` / `roles` / `permissions` / `user_roles` / `role_permissions` 表及 CRUD 已存在，但除 `GET /api/v1/users/me` 与知识库上传接口外，其余后端业务接口均未要求登录，也没有任何接口校验 `permission.code`。
3. **前端无权限控制**：`AuthGuard` 只判断本地是否存在 token；侧边栏菜单、路由、页面按钮均未按权限控制；`apiClient` 未处理业务错误码 401/403（后端 `BizException` 统一返回 HTTP 200 + body.code，现有前端只对 HTTP status 401 做跳转）。
4. **权限种子数据不完整**：`init_data.py` 仅种了 12 个权限码（7 个功能码 + `agent:*` 等 5 个通配码），且 `operator` 角色仅被分配了 `user:list` / `role:list` / `permission:list`，没有业务模块权限。
5. **现有认证实现的两处待整改项**：① 缺 token 时 `OAuth2PasswordBearer` 默认抛出 FastAPI 原生 HTTP 401（`{"detail":"Not authenticated"}`），未走统一响应体；② 验证码错误当前返回 `10002`，与登录「用户不存在 `10002`」撞码。
6. **权限种子同步存在早退守卫**：`init_data.py:seed_auth` 开头 `if await _count(db, User): return` 会导致已有数据库重跑脚本时跳过全部 RBAC 同步。

本期采用方案 A：**保留现有用户/角色/权限表结构与系统管理页面，重点补齐「接口鉴权 + 权限校验 + 前端权限联动 + 种子数据」**，不做数据级权限与模型重构。

---

## 二、目标与非目标

### 2.1 本期目标

- G1：所有业务接口默认要求登录，未登录/登录失效统一返回 `code=401`。
- G2：所有需要权限的接口按「资源:操作」权限码校验，已登录但无权限统一返回 `code=403`。
- G3：超级管理员（`is_superuser=true`）自动拥有全部权限；权限匹配支持 `资源:*` 通配。
- G4：提供当前用户能力接口 `GET /api/v1/users/me`，返回用户角色与有效权限码，供前端做菜单、路由、按钮级控制。
- G5：统一完整的权限码清单与内置角色授权矩阵，并通过 `init_data.py` 幂等初始化/补齐。
- G6：前端完成登录后权限加载、菜单过滤、路由守卫、按钮级权限控制及 401/403 统一处理。

### 2.2 非目标（本期不做）

- ❌ 数据级/行级权限（如「只能查看自己创建的数据」）、部门、用户组、角色继承、权限继承树。
- ❌ 登录方式扩展：OAuth2/SSO/扫码登录、刷新令牌（Refresh Token）、服务端 token 黑名单/强制下线。
- ❌ 密码找回、首次登录改密、密码复杂度策略。
- ❌ 审计日志落库、API Key 鉴权接入（前端虽有 `/system/audit`、`/system/api-keys` 等页面，但后端尚无对应模块）。
- ❌ 重构现有 RBAC 表结构（不新增表、不改关联关系）。
- ❌ 智能助手的具体功能实现。
- ❌ 会话/对话/统计等仅有前端 Mock、没有后端接口的模块的鉴权（后端接口实现时再补充权限码）。

### 2.3 约束

- 接口统一返回格式保持 `{"code": 200, "message": "success", "data": ...}`；业务异常继续由 `BizException` 返回 **HTTP 200 + 业务 code**（沿用 `src/core/exceptions.py` 现状）。
- 不破坏现有登录流程、现有页面调用方式与 Mock 模式。
- 后端遵循现有五件套分层（model / schema / repository / service / api），依赖注入使用 `Depends`。

---

## 三、RBAC 模块需求

### 3.1 概念模型

沿用现有模型：

```
Users ──M:N (user_roles)──> Roles ──M:N (role_permissions)──> Permissions
```

- **用户（User）**：可拥有多个角色；字段 `is_active`、`is_superuser` 参与认证/授权判断。
- **角色（Role）**：权限集合，`code` 唯一。
- **权限（Permission）**：以 `code` 标识，格式约定为 `资源:操作`，例如 `agent:create`、`knowledge:list`。
- **超级管理员**：`is_superuser=true` 的用户直接放行所有权限校验（仍需登录且 `is_active=true`）。
- **通配权限**：权限码 `资源:*` 表示该资源下的全部操作，例如 `agent:*` 匹配 `agent:list`、`agent:create` 等；`*`（可选保留）匹配全部权限。现有种子数据中已有 `agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*`，本期保留且该语义生效。

### 3.2 认证需求（Authentication）

| 编号 | 需求 |
|---|---|
| AUTH-01 | 登录接口保持 `POST /api/v1/auth/login`，请求体 `{username, password, captcha_key, captcha_code}`，响应 `{access_token, token_type: "bearer"}`。 |
| AUTH-02 | 登录前校验验证码（Redis/fakeredis，5 分钟过期，一次性使用）。失败返回：验证码不存在/已过期 `10001`；验证码错误 `10005`（V2 调整，原代码错误地返回了与「用户不存在」冲突的 `10002`）。 |
| AUTH-03 | 校验用户存在、`is_active=true`、密码正确（bcrypt）；失败返回既有业务码 `10002`/`10004`/`10003`。 |
| AUTH-04 | 登录成功更新 `last_login`，签发 JWT（HS256，默认 30 分钟有效，payload 含 `sub`=用户 id、`username`、`email`）。 |
| AUTH-05 | 受保护接口从 `Authorization: Bearer <token>` 解析 token。缺少 token、token 非法/过期、用户不存在、用户被禁用，统一返回业务码 `401`、消息「未登录或登录已过期」。实现须将 `OAuth2PasswordBearer` 配置为 `auto_error=False`，由 `get_current_user` 统一抛 `BizException`（现状缺 token 时由 FastAPI 返回 HTTP 401 + `{"detail":"Not authenticated"}`，需整改）。 |
| AUTH-06 | 退出登录由前端清除本地 token 与用户信息（`authService.logout()`）；本期不提供服务端登出接口，JWT 到期前保持有效（已知限制，写入文档）。 |
| AUTH-07 | `GET /api/v1/users/me` 升级为「当前登录用户能力接口」：仅要求登录，不要求额外权限；返回当前用户基本信息、`is_superuser`、角色列表、有效权限码集合。 |
| AUTH-08 | `GET /api/v1/users/me` 的 `permissions` 字段为当前用户全部角色权限码的去重并集；超级管理员返回系统全部权限码且 `is_superuser=true`。 |

`GET /api/v1/users/me` 响应示例：

```json
{
  "code": 200,
  "message": "success",
  "data": {
    "id": 1,
    "username": "admin",
    "email": "admin@example.com",
    "is_active": true,
    "is_superuser": true,
    "roles": [
      { "id": 1, "code": "admin", "name": "管理员", "description": "系统管理员,拥有全部权限" }
    ],
    "permissions": ["user:list", "user:create", "agent:list", "agent:*"]
  }
}
```

> 说明：超级管理员下 `permissions` 可返回系统全部权限码；普通用户返回角色关联的权限码原始集合（可能包含 `资源:*` 通配码），前端与后端使用同一套匹配规则（精确匹配 / `资源:*` / `*` / `is_superuser`）。

**公开接口（无需登录）**：

| 接口 | 说明 |
|---|---|
| `GET /health` | 健康检查 |
| `POST /api/v1/auth/login` | 登录 |
| `GET /api/v1/captcha` | 获取验证码 |
| `POST /api/v1/captcha` | 校验验证码 |

除以上接口外，**所有后端接口默认要求登录**。

### 3.3 授权需求（Authorization）

| 编号 | 需求 |
|---|---|
| AUTHZ-01 | 默认拒绝：未显式标注权限的受保护接口也不能匿名访问；所有业务接口必须挂载统一权限依赖（或仅登录依赖）。 |
| AUTHZ-02 | 后端提供统一的权限校验依赖，供路由声明所需权限，语义为：`require_permission("<code>")`。校验顺序：先认证（401）→ 超管放行 → 权限匹配（不通过返回 403）。 |
| AUTHZ-03 | 权限匹配规则：用户拥有精确匹配的权限码；或拥有 `<资源>:*` 通配码；或拥有 `*`；或 `is_superuser=true`。任一满足即放行。`<资源>:*` 按资源前缀匹配该资源下的全部权限码（包括未来新增的该资源操作，例如 `agent:*` 匹配 `agent:list`、`agent:create`，也匹配未来新增的 `agent:export`）。 |
| AUTHZ-04 | 无权限返回业务码 `403`，消息「无权限执行此操作」，`data=null`；不向客户端泄露服务端堆栈或内部信息。 |
| AUTHZ-05 | 每个接口只声明一个必需权限码（见 3.4 路由-权限映射表）；若接口同时涉及多种能力，按最小必要原则选择最贴近的权限码。 |
| AUTHZ-06 | 权限数据实时以数据库为准（每次请求从当前用户角色/权限关联读取），管理员修改角色权限后无需用户重新登录即可生效（前端菜单在下次刷新/重新拉取 `/users/me` 后生效）。 |
| AUTHZ-07 | 用户自身的角色/权限变更、账号禁用立即影响后续接口调用（`get_current_user` 每次查库校验 `is_active`）。 |
| AUTHZ-08 | **提权保护（草案，待确认，见 Q7）**：非超管用户不得通过 `PUT /users/{id}/roles` 分配 `admin` 角色；非超管用户不得通过 `PUT /roles/{id}/permissions` 修改 `admin` 角色的权限；不允许删除当前登录用户自己；内置角色 `admin` 不允许删除。违反上述规则返回 `code=403`。 |

### 3.4 权限码清单与路由映射

#### 3.4.1 权限码目录

权限码采用 `资源:操作` 命名。本期完整权限码如下（含既有保留项）：

| 资源 | 权限码 | 名称 | 说明 |
|---|---|---|---|
| 用户 | `user:list` | 查看用户 | 用户列表、搜索、详情、用户角色查询 |
| | `user:create` | 创建用户 | 创建用户 |
| | `user:update` | 修改用户 | **预留**（当前无更新用户接口，保留既有权限码） |
| | `user:delete` | 删除用户 | 删除用户 |
| | `user:assign` | 分配用户角色 | 给用户分配角色 |
| 角色 | `role:list` | 查看角色 | 角色列表、搜索、详情 |
| | `role:create` | 创建角色 | 创建角色 |
| | `role:update` | 修改角色 | 更新角色信息 |
| | `role:delete` | 删除角色 | 删除角色 |
| | `role:assign` | 分配角色权限 | 给角色分配权限 |
| 权限 | `permission:list` | 查看权限 | 权限列表、搜索、详情 |
| | `permission:create` | 创建权限 | 创建权限 |
| | `permission:update` | 修改权限 | 更新权限 |
| | `permission:delete` | 删除权限 | 删除权限 |
| 供应商 | `provider:list` | 查看供应商 | 供应商列表、详情 |
| | `provider:create` | 创建供应商 | 创建供应商 |
| | `provider:update` | 修改供应商 | 更新供应商 |
| | `provider:delete` | 删除供应商 | 删除供应商 |
| | `provider:test` | 测试供应商连接 | 测试连接 |
| 模型 | `model:list` | 查看模型 | 模型列表、详情 |
| | `model:create` | 添加模型 | 创建模型 |
| | `model:update` | 修改模型 | 更新模型 |
| | `model:delete` | 删除模型 | 删除模型 |
| Prompt | `prompt:list` | 查看Prompt | 列表、详情、版本列表 |
| | `prompt:create` | 创建Prompt | 创建 |
| | `prompt:update` | 修改Prompt | 更新 |
| | `prompt:delete` | 删除Prompt | 删除 |
| | `prompt:publish` | 发布Prompt | 发布新版本、回滚版本 |
| 知识库 | `knowledge:list` | 查看知识库 | 知识库列表/详情、文档列表、分段列表、文档分段 |
| | `knowledge:create` | 创建知识库 | 创建知识库 |
| | `knowledge:update` | 修改知识库 | 更新知识库、更新分段/检索配置、编辑分段 |
| | `knowledge:delete` | 删除知识库及内容 | 删除知识库、删除文档、删除分段 |
| | `knowledge:upload` | 上传/重试文档 | 上传文档、重试失败文档 |
| | `knowledge:retrieve` | 检索测试 | 检索测试 |
| 工具 | `tool:list` | 查看工具 | 列表、详情 |
| | `tool:create` | 注册工具 | 创建工具 |
| | `tool:update` | 修改/启停工具 | 更新工具、启用工具、禁用工具 |
| | `tool:delete` | 删除工具 | 删除工具 |
| | `tool:test` | 测试工具 | 调用工具测试 |
| Agent | `agent:list` | 查看Agent | 列表、详情、版本列表 |
| | `agent:create` | 创建Agent | 创建Agent |
| | `agent:update` | 修改/启停Agent | 更新Agent、启动Agent、停止Agent |
| | `agent:delete` | 删除Agent | 删除Agent |
| | `agent:publish` | 发布/回滚Agent | 发布版本、回滚版本 |
| 通配（既有） | `agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*` | 模块管理员 | 等价于对应资源下全部操作，保留兼容 |
| 通配（可选） | `*` | 全部权限 | 等价于超管，非必须种子数据 |

> 说明：`init_data.py` 现有 `user:list/create/update/delete`、`role:list/assign`、`permission:list` 保持兼容；V2 种子数据补齐上表所有缺失权限码。

#### 3.4.2 路由-权限映射表

**用户模块（`/api/v1/users`）**

| 方法与路径 | 所需权限 |
|---|---|
| `GET /users/me` | 仅登录（无权限码要求） |
| `POST /users` | `user:create` |
| `GET /users/search` | `user:list` |
| `GET /users` | `user:list` |
| `GET /users/{user_id}` | `user:list` |
| `GET /users/{user_id}/roles` | `user:list` |
| `PUT /users/{user_id}/roles` | `user:assign` |
| `DELETE /users/{user_id}` | `user:delete` |

**角色模块（`/api/v1/roles`）**

| 方法与路径 | 所需权限 |
|---|---|
| `GET /roles/search` | `role:list` |
| `GET /roles/` | `role:list` |
| `GET /roles/{role_id}` | `role:list` |
| `POST /roles` | `role:create` |
| `PUT /roles/{role_id}` | `role:update` |
| `PUT /roles/{role_id}/permissions` | `role:assign` |
| `DELETE /roles/{role_id}` | `role:delete` |

**权限模块（`/api/v1/permissions`）**

| 方法与路径 | 所需权限 |
|---|---|
| `GET /permissions/` | `permission:list` |
| `GET /permissions/search` | `permission:list` |
| `GET /permissions/{permission_id}` | `permission:list` |
| `POST /permissions` | `permission:create` |
| `PUT /permissions/{permission_id}` | `permission:update` |
| `DELETE /permissions/{permission_id}` | `permission:delete` |

**供应商模块（`/api/v1/providers`）**

| 方法与路径 | 所需权限 |
|---|---|
| `GET /providers` | `provider:list` |
| `GET /providers/{provider_id}` | `provider:list` |
| `POST /providers` | `provider:create` |
| `PUT /providers/{provider_id}` | `provider:update` |
| `DELETE /providers/{provider_id}` | `provider:delete` |
| `POST /providers/{provider_id}/test` | `provider:test` |

**模型模块（`/api/v1/models`）**

| 方法与路径 | 所需权限 |
|---|---|
| `GET /models` | `model:list` |
| `GET /models/{model_id}` | `model:list` |
| `POST /models` | `model:create` |
| `PUT /models/{model_id}` | `model:update` |
| `DELETE /models/{model_id}` | `model:delete` |

**Prompt 模块（`/api/v1/prompts`）**

| 方法与路径 | 所需权限 |
|---|---|
| `GET /prompts` | `prompt:list` |
| `GET /prompts/{prompt_id}` | `prompt:list` |
| `GET /prompts/{prompt_id}/versions` | `prompt:list` |
| `POST /prompts` | `prompt:create` |
| `PUT /prompts/{prompt_id}` | `prompt:update` |
| `POST /prompts/{prompt_id}/publish` | `prompt:publish` |
| `POST /prompts/{prompt_id}/rollback` | `prompt:publish` |
| `DELETE /prompts/{prompt_id}` | `prompt:delete` |

**知识库模块（`/api/v1/knowledge-bases`）**

| 方法与路径 | 所需权限 |
|---|---|
| `GET /knowledge-bases` | `knowledge:list` |
| `GET /knowledge-bases/{kb_id}` | `knowledge:list` |
| `GET /knowledge-bases/{kb_id}/documents` | `knowledge:list` |
| `GET /knowledge-bases/{kb_id}/documents/{doc_id}/segments` | `knowledge:list` |
| `GET /knowledge-bases/{kb_id}/segments` | `knowledge:list` |
| `POST /knowledge-bases` | `knowledge:create` |
| `PUT /knowledge-bases/{kb_id}` | `knowledge:update` |
| `PUT /knowledge-bases/{kb_id}/config` | `knowledge:update` |
| `PUT /knowledge-bases/{kb_id}/segments/{seg_id}` | `knowledge:update` |
| `POST /knowledge-bases/{kb_id}/documents` | `knowledge:upload` |
| `POST /knowledge-bases/{kb_id}/documents/{doc_id}/retry` | `knowledge:upload` |
| `DELETE /knowledge-bases/{kb_id}` | `knowledge:delete` |
| `DELETE /knowledge-bases/{kb_id}/documents/{doc_id}` | `knowledge:delete` |
| `DELETE /knowledge-bases/{kb_id}/segments/{seg_id}` | `knowledge:delete` |
| `POST /knowledge-bases/{kb_id}/retrieval-test` | `knowledge:retrieve` |

**工具模块（`/api/v1/tools`）**

| 方法与路径 | 所需权限 |
|---|---|
| `GET /tools` | `tool:list` |
| `GET /tools/{tool_id}` | `tool:list` |
| `POST /tools` | `tool:create` |
| `PUT /tools/{tool_id}` | `tool:update` |
| `POST /tools/{tool_id}/enable` | `tool:update` |
| `POST /tools/{tool_id}/disable` | `tool:update` |
| `POST /tools/{tool_id}/test` | `tool:test` |
| `DELETE /tools/{tool_id}` | `tool:delete` |

**Agent 模块（`/api/v1/agents`）**

| 方法与路径 | 所需权限 |
|---|---|
| `GET /agents` | `agent:list` |
| `GET /agents/{agent_id}` | `agent:list` |
| `GET /agents/{agent_id}/versions` | `agent:list` |
| `POST /agents` | `agent:create` |
| `PUT /agents/{agent_id}` | `agent:update` |
| `POST /agents/{agent_id}/start` | `agent:update` |
| `POST /agents/{agent_id}/stop` | `agent:update` |
| `POST /agents/{agent_id}/publish` | `agent:publish` |
| `POST /agents/{agent_id}/rollback` | `agent:publish` |
| `DELETE /agents/{agent_id}` | `agent:delete` |

### 3.5 内置角色与默认授权矩阵

内置角色（`init_data.py`）：

| 角色编码 | 角色名称 | 说明 |
|---|---|---|
| `admin` | 管理员 | 拥有全部权限；演示账号 `admin` 同时 `is_superuser=true` |
| `operator` | 运营人员 | 日常业务操作，可管理业务资源但不可删除，不可管理用户/角色/权限/供应商/模型写操作 |
| `viewer` | 只读用户 | **V2 新增**：仅可查看各模块（仅 `*:list` 类权限），不可执行任何新增/修改/删除/发布/上传/测试/检索测试等非 list 操作 |

默认授权矩阵（✓ 表示默认授予，— 表示不授予；`admin` 拥有全部权限）：

| 权限码 | admin | operator | viewer |
|---|:---:|:---:|:---:|
| `user:list` | ✓ | ✓ | ✓ |
| `user:create` | ✓ | — | — |
| `user:update` | ✓ | — | — |
| `user:delete` | ✓ | — | — |
| `user:assign` | ✓ | — | — |
| `role:list` | ✓ | ✓ | ✓ |
| `role:create` | ✓ | — | — |
| `role:update` | ✓ | — | — |
| `role:delete` | ✓ | — | — |
| `role:assign` | ✓ | — | — |
| `permission:list` | ✓ | ✓ | ✓ |
| `permission:create` | ✓ | — | — |
| `permission:update` | ✓ | — | — |
| `permission:delete` | ✓ | — | — |
| `provider:list` | ✓ | ✓ | ✓ |
| `provider:create` | ✓ | — | — |
| `provider:update` | ✓ | — | — |
| `provider:delete` | ✓ | — | — |
| `provider:test` | ✓ | — | — |
| `model:list` | ✓ | ✓ | ✓ |
| `model:create` | ✓ | — | — |
| `model:update` | ✓ | — | — |
| `model:delete` | ✓ | — | — |
| `prompt:list` | ✓ | ✓ | ✓ |
| `prompt:create` | ✓ | ✓ | — |
| `prompt:update` | ✓ | ✓ | — |
| `prompt:delete` | ✓ | — | — |
| `prompt:publish` | ✓ | ✓ | — |
| `knowledge:list` | ✓ | ✓ | ✓ |
| `knowledge:create` | ✓ | ✓ | — |
| `knowledge:update` | ✓ | ✓ | — |
| `knowledge:delete` | ✓ | — | — |
| `knowledge:upload` | ✓ | ✓ | — |
| `knowledge:retrieve` | ✓ | ✓ | — |
| `tool:list` | ✓ | ✓ | ✓ |
| `tool:create` | ✓ | ✓ | — |
| `tool:update` | ✓ | ✓ | — |
| `tool:delete` | ✓ | — | — |
| `tool:test` | ✓ | ✓ | — |
| `agent:list` | ✓ | ✓ | ✓ |
| `agent:create` | ✓ | ✓ | — |
| `agent:update` | ✓ | ✓ | — |
| `agent:delete` | ✓ | — | — |
| `agent:publish` | ✓ | ✓ | — |

> 以上矩阵为默认值，管理员可在 `/system/roles` 中调整。

### 3.6 种子数据同步要求

| 编号 | 需求 |
|---|---|
| SEED-01 | `init_data.py` 的 RBAC 初始化需升级为**幂等同步**：按 `code` 补齐缺失的权限码；已存在的权限码不修改、不删除、不重复创建。 |
| SEED-02 | 补齐内置角色 `admin`、`operator`、`viewer`（已存在则复用，不修改既有角色的名称/描述）。 |
| SEED-03 | 角色-权限关联同步规则（避免覆盖管理员手工调整）：① 本次**新建的内置角色**按 3.5 矩阵授予（`admin` 授予系统全部权限码，含既有通配权限码；`operator`/`viewer` 按矩阵授予）；② 本次**新插入的权限码**按 3.5 矩阵授予已存在的内置角色（`admin` 获得全部新增权限码）；③ 已存在的角色-权限关联保持原样（不新增、不删除，管理员手工增删的授权不会被恢复或清除）。 |
| SEED-04 | 既有通配权限码（`agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*`）保留，继续参与权限匹配。 |
| SEED-05 | 重复执行 `python init_data.py` 不报错、不产生重复数据；第二次及以后执行新增权限数/新增角色数/新增关联数均为 0；输出同步摘要。 |
| SEED-06 | 不新增数据库表、不修改现有表字段，无需 Alembic 迁移（如实现中确需迁移，须单独说明并提供升级脚本）。 |
| SEED-07 | 改造 `seed_auth` 开头的 `if await _count(db, User): return` 早退守卫：已有数据库（已有用户）执行 `init_data.py` 时也必须执行 RBAC 权限/角色/关联同步；演示账号 `admin` 仅在用户表中不存在时创建。 |

### 3.7 错误码约定

| 业务 code | 含义 | 触发场景 | HTTP 状态码 |
|---|---|---|---|
| `200` | 成功 | 正常返回 | 200 |
| `401` | 未登录或登录已失效 | 无 token、token 非法/过期、token 中用户不存在、用户被禁用 | 200（沿用统一响应） |
| `403` | 无权限 | 已登录但缺少接口所需权限 | 200（沿用统一响应） |
| `10001` | 验证码不存在或已过期 | 登录验证码不存在/已过期 | 200 |
| `10002` | 用户不存在 | 登录用户名不存在 | 200 |
| `10003` | 密码错误 | 登录密码不匹配 | 200 |
| `10004` | 用户已被禁用 | 登录账号 `is_active=false` | 200 |
| `10005` | 验证码错误 | 登录验证码内容不匹配（V2 从原 `10002` 独立出来，消除撞码） | 200 |

> **前端重要约定**：由于业务异常统一以 HTTP 200 + body `code` 返回，前端 `apiClient` 必须以响应体 `code` 为准处理 401/403，而不是只判断 HTTP 状态码。
>
> **401 实现注意**：`src/utils/jwt_utils.py` 的 `OAuth2PasswordBearer` 须设置 `auto_error=False`，否则缺少 `Authorization` 头时请求不会进入 `get_current_user`，而是直接返回 FastAPI 原生 HTTP 401（无统一 `code` 字段），违反 AUTH-05。

### 3.8 后端实现要求

1. **权限校验基础设施**（建议位于 `src/core/permissions.py` 或 `src/core/deps.py`）：
   - 提供权限码匹配函数（精确 / `资源:*` 前缀 / `*` / 超管）。
   - 提供依赖工厂 `require_permission(code: str)`，内部依赖 `get_current_user`，校验失败抛 `BizException(code=403, message="无权限执行此操作")`。
   - 提取用户有效权限码的工具函数（供 `/users/me` 与权限依赖共用）。
2. **路由保护**：3.4.2 所列全部路由挂载对应权限依赖；公开接口白名单仅限 3.2 所列 4 个接口及仅登录的 `/users/me`。重构/加依赖时**保持现有路由声明顺序**：`/users/me` 必须在 `/users/{user_id}` 之前，`/users/search`、`/roles/search`、`/permissions/search` 必须在各自 `/{id}` 之前，避免路径被动态段捕获。
3. **`/users/me` 升级**：新增响应 Schema（如 `CurrentUserRead`，含 `id/username/email/is_active/is_superuser/roles/permissions`），保持 `UserRead` 兼容其他接口。`roles` 使用精简角色结构（如 `id/code/name/description`，不嵌套完整权限数组），`permissions` 去重并排序稳定。
4. **401 实现整改**：`oauth2_scheme` 设置 `auto_error=False`；`get_current_user` 对 token 为空/解析失败/用户不存在/用户禁用统一抛 `BizException(code=401, message="未登录或登录已过期")`。
5. **异常定义**：在 `src/core/exceptions.py` 中增加 401/403/10005 常量与统一消息，避免散落魔法数字。
6. **验证码错误码**：`src/modules/captcha/service.py` 中验证码内容错误改为 `BizException(code=10005, message="验证码错误")`；不存在/过期保持 `10001`。
7. **提权保护**（如 Q7 通过）：在 `user.service.assign_roles`、`role.service.assign_permissions`、`user.service.delete_user`、`role.service.delete_role` 中按 AUTHZ-08 校验，必要时传入 `current_user`。
8. **性能**：`get_current_user` 已通过 `lazy="selectin"` 加载角色与权限；单次请求最多产生固定的用户 + 角色 + 权限查询，本期不引入 Redis 权限缓存（可后续优化）。
9. **测试**：新增 `test/test_rbac.py`（pytest + pytest-asyncio），至少覆盖 AUTH/AUTHZ/SEED 的关键路径（见 3.10）。

### 3.9 前端实现要求

| 编号 | 需求 |
|---|---|
| FE-01 | 登录成功后（真实 API 模式）调用 `GET /api/v1/users/me` 获取用户、角色与权限，并缓存到前端权限上下文/Store；Mock 模式下返回全量权限或 `is_superuser=true` 以保持现有页面可用（Mock 下不演示 403，见 Q9）。 |
| FE-01a | **刷新/水合**：页面刷新或直接打开受保护路由时，若本地有 token 但权限上下文为空，必须先重新拉取 `/users/me`；拉取完成前渲染加载态（不渲染菜单/页面内容、不因权限为空闪 403）；拉取遇 401 则清登录态跳登录页，其他失败展示可重试的错误提示。 |
| FE-02 | 提供统一的权限判断能力（如 `hasPermission(code)` / `usePermission()`），规则与后端一致：`is_superuser`、`*`、`资源:*` 前缀、精确匹配。 |
| FE-03 | 侧边栏菜单按权限过滤：业务菜单按对应 `xxx:list` 过滤；`/models/providers` 按 `provider:list` 过滤，父菜单「模型管理」在 `model:list || provider:list` 任一满足时显示；「系统设置」下用户/角色/权限菜单分别按 `user:list`/`role:list`/`permission:list` 过滤，其余本期仅需登录的项（api-keys/audit/alerts/settings）保持显示；仅当分组下所有子项均不可见时隐藏该分组。工作台、个人信息、个人设置仅需登录。 |
| FE-04 | 路由级守卫：直接访问无权限路由时展示 403 无权限页面（不渲染页面内容）；各 create/edit 子路由按 3.9.1 校验对应操作权限。 |
| FE-05 | 按钮级控制：创建/编辑/删除/发布/上传/测试等操作按钮按对应权限显示或禁用（见 3.9.1 映射）；前端控制仅为体验优化，安全边界以后端校验为准。 |
| FE-06 | `apiClient` 统一处理响应体业务码：`401` → 清除 token 与用户缓存并跳转 `/login`；`403` → 抛出可识别的无权限错误，由页面提示「无权限执行此操作」或跳转 403 页。 |
| FE-07 | 退出登录或登录失效时清空权限缓存；切换账号后不残留上一账号权限。 |
| FE-08 | 管理员在角色页调整权限后，被调整用户刷新页面（重新拉取 `/users/me`）即可看到新菜单/按钮。 |

#### 3.9.1 前端页面路由 ↔ 权限映射

| 页面路由 | 进入所需权限 | 页面内受控操作（权限码） |
|---|---|---|
| `/` 工作台、`/profile`、`/settings` | 仅登录 | — |
| `/agents`、`/agents/:id`、`/agents/:id/test`、`/agents/:id/versions`、`/agents/:id/monitor` | `agent:list` | 新建 `agent:create`；编辑/启停 `agent:update`；发布/回滚 `agent:publish`；删除 `agent:delete` |
| `/agents/create` | `agent:create` | — |
| `/agents/:id/edit` | `agent:update` 且 `agent:list`（回填详情需要读取） | 保存 `agent:update` |
| `/models`、`/models/:id/test` | `model:list` | 新建 `model:create`；编辑 `model:update`；删除 `model:delete` |
| `/models/create` | `model:create` | — |
| `/models/:id/edit` | `model:update` 且 `model:list` | 保存 `model:update` |
| `/models/providers` | `provider:list` | 创建 `provider:create`；编辑 `provider:update`；删除 `provider:delete`；测试连接 `provider:test` |
| `/prompts`、`/prompts/:id/versions` | `prompt:list` | 新建 `prompt:create`；编辑 `prompt:update`；发布/回滚 `prompt:publish`；删除 `prompt:delete` |
| `/prompts/create` | `prompt:create` | — |
| `/prompts/:id/edit` | `prompt:update` 且 `prompt:list` | 保存/发布 `prompt:update` / `prompt:publish` |
| `/knowledge`、`/knowledge/:id`、`/knowledge/:id/documents`、`/knowledge/:id/segments` | `knowledge:list` | 新建 `knowledge:create`；编辑/配置/分段编辑 `knowledge:update`；上传/重试 `knowledge:upload`；删除知识库/文档/分段 `knowledge:delete` |
| `/knowledge/create` | `knowledge:create` | — |
| `/knowledge/:id/test` | `knowledge:retrieve`（页面需读取知识库详情，同时需 `knowledge:list`） | 执行检索测试 `knowledge:retrieve` |
| `/tools`、`/tools/:id` | `tool:list` | 新建 `tool:create`；编辑/启停 `tool:update`；测试 `tool:test`；删除 `tool:delete` |
| `/tools/create` | `tool:create` | — |
| `/conversations`、`/conversations/:id`、`/analytics`、`/analytics/costs`、`/analytics/evaluation` | 仅登录（本期后端无接口，暂不控权，后续接口落地时补权限码） | — |
| `/system/users` | `user:list` | 创建 `user:create`；分配角色 `user:assign`；删除 `user:delete` |
| `/system/roles` | `role:list` | 创建 `role:create`；编辑 `role:update`；分配权限 `role:assign`；删除 `role:delete` |
| `/system/permissions` | `permission:list` | 创建 `permission:create`；编辑 `permission:update`；删除 `permission:delete` |
| `/system/api-keys`、`/system/audit`、`/system/alerts`、`/system/settings` | 仅登录（本期前端 Mock 页面，无后端接口，暂不控权） | — |

### 3.10 验收标准

**认证**

1. 正确账号 + 正确验证码 + 正确密码登录成功，返回 `access_token`，`last_login` 被更新。
2. 验证码不存在/过期返回 `10001`；验证码错误返回 `10005`；用户不存在 `10002`；密码错误 `10003`；禁用用户 `10004`。
3. 不带 token 调用任一受保护接口返回 HTTP 200 + body `code=401`（统一响应体，而非 FastAPI 原生 `{"detail":"Not authenticated"}`）；带过期/篡改 token 返回 `code=401`；禁用用户携带有效 token 返回 `code=401`。
4. 公开接口 `/health`、`/auth/login`、`GET/POST /captcha` 不传 token 可正常访问。

**授权**

5. 使用无任何权限的普通用户访问 `GET /api/v1/agents` 返回 `code=403`；访问 `GET /api/v1/users/me` 仍成功返回其信息。
6. 给该用户分配 `agent:list` 权限后（不重新登录），立即调用 `GET /api/v1/agents` 成功；调用 `POST /api/v1/agents` 仍返回 `code=403`。
7. 用户拥有通配权限 `agent:*` 时，可执行 Agent 模块全部操作（`agent:list/create/update/delete/publish`）。
8. `is_superuser=true` 的账号可访问所有受保护接口（无需逐个授权）。
9. 参数化测试遍历 3.4.2 全部路由：无权限用户访问每个受保护路由均返回 `code=403`，授予对应权限后访问成功；公开白名单 4 个接口匿名可访问；`/users/me` 匿名返回 401、已登录返回 200。
10. `GET /api/v1/users/me` 对超级管理员返回 `is_superuser=true`、全部权限码；对普通用户返回精简角色列表（不含嵌套权限数组）及其权限码并集（去重排序）。

**种子数据**

11. 以 V1 现有数据库快照（已有用户、12 个权限码、无 `viewer` 角色）执行 `python init_data.py`：不报错、不重复创建演示用户，补齐全部新权限码与 `viewer` 角色；按 SEED-03 规则为新权限码补齐内置角色关联；管理员此前手工移除的既有角色-权限关联不被恢复；再次执行无新增数据。
12. 使用 `viewer` 账号登录：`*:list` 类接口成功，所有非 list 接口（create/update/delete/upload/publish、Agent 启停、供应商/工具测试、检索测试）返回 `code=403`；`operator` 账号按矩阵内操作成功，删除类与用户/角色/权限/供应商/模型写操作返回 `code=403`。

**前端**

13. 无权限用户登录后：侧边栏不显示无权访问的菜单；手动输入无权限路由显示 403 页面；页面内无权操作按钮不可见或禁用。
14. 页面调用接口收到业务 `code=401` 时自动清除登录态并跳转登录页；收到 `code=403` 时有明确的无权限提示。
15. 管理员调整某用户角色权限后，该用户刷新页面，菜单/按钮权限同步变化。
16. Mock 模式（`VITE_USE_MOCK=true`）下现有页面功能不受影响。
17. 已登录用户刷新浏览器或直接打开受保护路由：先显示加载态并重新拉取 `/users/me`，不闪 403；拉取成功后按权限渲染菜单/路由；若 token 已失效（401）则清除登录态并跳转 `/login`。
18. 提权保护（如 Q7 通过）：非超管用户调用 `PUT /users/{id}/roles` 分配 `admin` 角色、调用 `PUT /roles/{id}/permissions` 修改 `admin` 角色权限、删除当前登录用户自己，均返回 `code=403`；删除内置角色 `admin` 被拒绝。

### 3.11 影响面与兼容性

- **既有数据**：不删表、不删权限码；`init_data.py` 幂等补齐（移除既有早退守卫）。
- **既有接口**：返回结构与路由不变，仅新增鉴权依赖与 `/users/me` 响应字段扩展（新增字段向后兼容）；验证码错误业务码由 `10002` 调整为 `10005`（详见 Q10）；现有前端页面在 `admin` 登录下功能不变。
- **现有测试**：`test/` 下原有测试不依赖接口鉴权，原则上不受影响；如新增测试夹具需避免污染 `chenguang.db`。
- **文档更新**：实现完成后更新 `docs/PROJECT_SPEC.md` 的 RBAC 相关内容或注明以 V2 为准；`CLAUDE.md` / `AGENTS.md` 如涉及鉴权约定需同步。

---

## 四、智能助手（规划中，待对齐）

> 本节仅登记已进入 V2 规划的需求，**本期不实现**。在需求对齐前，不预设功能细节。

| 项目 | 内容 |
|---|---|
| 状态 | 规划中 / 需求待对齐 |
| 计划 | 后续迭代实现 |
| 本期影响 | 不影响 RBAC 功能交付与验收 |
| 已知信息 | 产品规划中的新功能模块，名称「智能助手」 |

**后续需要对齐的事项（待需求方补充）**：

1. 定位与目标用户：面向平台操作者（Copilot 助手）还是面向业务终端用户的问答/客服助手？
2. 核心场景与能力边界：能做什么、不能做什么。
3. 与现有 Agent 模块的关系：是否复用 Agent 配置/发布/对话能力。
4. 入口与交互形态：独立页面、全局浮窗还是嵌入各页面。
5. 数据与权限：访问哪些数据，需要哪些 RBAC 权限码，是否受本文档 RBAC 约束（默认应受约束）。
6. 对模型/知识库/工具的依赖与验收标准。

---

## 五、风险与已知限制

| 风险/限制 | 说明 | 应对 |
|---|---|---|
| 业务鉴权返回 HTTP 200 | 沿用现有 `BizException` 约定，HTTP 状态码无法直接区分 401/403，第三方客户端/网关可能误判 | 前端按 body.code 处理；文档明确约定；后续如需可评估改为 HTTP 401/403 |
| Token 无法主动失效 | 本期不提供登出接口与黑名单，禁用用户会在每次请求查库时被拦截，但已签发 token 在 30 分钟内仍存在 | 依赖 `is_active` 实时校验；后续可加 Redis 黑名单/token 版本号 |
| 权限变更生效时机 | 后端实时生效，前端菜单需刷新/重新拉取 `/users/me` 才更新 | 验收标准已明确；后续可加页面聚焦时刷新 |
| 仅功能级权限 | 无数据级隔离（如同角色用户可互相删改业务资源） | 明确为非目标，后续按需扩展 |
| 既有通配权限与细粒度权限并存 | 权限列表可能出现 `agent:*` 与细粒度码共存 | 能力匹配语义明确，管理页面可展示说明 |
| 前端按钮控制非安全边界 | 隐藏按钮不能替代后端校验 | 后端所有受保护接口强制校验 |

---

## 六、待确认问题

| 编号 | 问题 | 当前草案决定 | 需谁确认 |
|---|---|---|---|
| Q1 | 是否新增 `viewer` 只读内置角色 | 新增（便于演示与验收 403 场景） | 需求方 |
| Q2 | `operator` 的默认权限范围（草案：业务模块可增改/发布，不可删除；系统模块只读） | 采用 3.5 矩阵 | 需求方 |
| Q3 | 超级管理员是否同时依赖 `is_superuser` 与 `admin` 角色 | `is_superuser=true` 直接放行；`admin` 角色含全部权限码 | 需求方 |
| Q4 | 401/403 是否保持 HTTP 200 + body.code | 保持现状 | 需求方 |
| Q5 | 权限映射细节：删除文档/分段归入 `knowledge:delete`；Agent 启停归入 `agent:update`；上传/重试为独立权限 `knowledge:upload`；检索测试为独立权限 `knowledge:retrieve`；工具测试为独立权限 `tool:test` | 采用 3.4 映射 | 需求方 |
| Q6 | 「智能助手」的定位、场景、与 Agent 模块关系 | 暂不实现，待后续对齐 | 需求方 |
| Q7 | 提权保护规则（AUTHZ-08）：非超管不可分配 `admin` 角色、不可修改 `admin` 角色权限、不可删除自己、不可删除内置 `admin` 角色 | 草案纳入本期；若认为超出范围可移出 | 需求方 |
| Q8 | `viewer`/`operator` 默认拥有 `user:list`/`role:list`/`permission:list`，即能看到系统管理只读列表（现有 `operator` 种子如此延续） | 保留 | 需求方 |
| Q9 | Mock 模式下权限返回策略 | Mock 默认 `is_superuser=true`/全量权限，不演示 403 | 需求方 |
| Q10 | 验证码错误业务码由 `10002` 调整为 `10005`（消除与「用户不存在」撞码） | 调整 | 需求方 |

---

## 七、审查记录

### 7.1 编写人自审（Claude）

**审查方式**：初稿完成后，由独立审查子代理对照代码逐项复核（全部后端路由、权限种子、JWT/验证码实现、前端认证与 API 客户端），编写人再逐条核实并修订。

**发现与处理记录（2026-12-17）**：

| 序号 | 级别 | 发现的问题 | 处理结果 |
|---|---|---|---|
| 1 | 高 | 缺 token 时 `OAuth2PasswordBearer` 默认 `auto_error=True` 返回 FastAPI 原生 HTTP 401，不走统一 `BizException(401)` | 修订 AUTH-05、3.7、3.8：要求 `auto_error=False` 并由 `get_current_user` 统一抛 401；验收 #3 同步 |
| 2 | 高 | 验证码错误当前返回 `10002`，与「用户不存在 10002」撞码 | 新增错误码 `10005` 表示验证码错误；修订 AUTH-02、3.7、3.8、验收 #2，并列入 Q10 |
| 3 | 高 | 3.9.1 前端路由表遗漏 `/agents/create` 等 create/edit 子路由 | 补全全部真实前端路由及进入权限（含编辑页需同时具备 `x:update` 与 `x:list`） |
| 4 | 高 | SEED-01/03 自相矛盾：既称不覆盖手工调整、又按矩阵补齐缺失项 | 重写 SEED-03 为「新建角色全量授权 + 新插入权限码按矩阵授权 + 既有角色关联原样保留」 |
| 5 | 中 | `viewer` 定义与矩阵矛盾（只读却授予 `knowledge:retrieve`） | 从 viewer 矩阵移除 `knowledge:retrieve`，保持仅 `*:list`；验收 #12 明确非 list 接口含检索测试均 403 |
| 6 | 中 | 菜单过滤逻辑矛盾（系统设置仍有仅登录项；`/models/providers` 仅 `provider:list` 无入口） | 修订 FE-03：模型菜单按 `model:list || provider:list` 显示；分组仅在全子项不可见时隐藏 |
| 7 | 中 | 刷新页面权限上下文为空，未定义水合时序，易闪 403 | 新增 FE-01a 与验收 #17：刷新先拉 `/users/me` 并渲染加载态 |
| 8 | 中 | 提权边界未定义（可自赋 admin、改 admin 权限、删自己等） | 新增 AUTHZ-08 草案、3.8 实现点、验收 #18，并列入 Q7 待确认 |
| 9 | 中 | `seed_auth` 开头 `if await _count(db, User): return` 会跳过旧库同步 | 新增 SEED-07，要求改造早退守卫 |
| 10 | 中 | 待确认问题遗漏（viewer/operator 系统只读、权限映射细节、Mock 策略、通配匹配语义） | 补充 Q5、Q8、Q9、Q10；AUTHZ-03 写明 `资源:*` 前缀匹配含未来新增操作 |
| 11 | 低 | §一.4 权限码数量写错（11 → 应为 12：7 功能码 + 5 通配码） | 已更正，并补充现状待整改项 |
| 12 | 低 | 附录写「新增 `getMe()`」，实际 `app/src/services/api/system.ts` 已有 `getCurrentUser()` | 改为扩展已有 `getCurrentUser()` 及 `BackendUser` 类型 |
| 13 | 低 | `/users/me` 的 roles 结构与 `RoleRead` 不一致 | 明确 roles 使用精简结构（id/code/name/description，不嵌套权限数组） |
| 14 | 低 | 未约束路由声明顺序 | 3.8 增加约束：`/users/me`、`/users/search`、`/roles/search`、`/permissions/search` 保持在动态 `/{id}` 之前 |
| 15 | 低 | 验收 #9「抽检」不可靠、#11 未说明旧库快照 | 改为参数化遍历 3.4.2 全表；#11 明确基于 V1 现有数据库快照 |

**核对无误项**：3.4.2 后端路由映射与代码逐条一致（全部业务路由 + 公开接口）；权限码目录与 operator 矩阵、admin 全量覆盖一致；BizException 返回 HTTP 200、前端 `apiClient` 仅处理 HTTP 401、`get_current_user` 每次查库校验 `is_active`、`lazy="selectin"`、当前仅 `/users/me` 与知识库上传接口需登录等事实描述均核实属实。

**自审结论**：已发现的 15 项问题全部修订入文档；剩余 Q1–Q10 为需求方决策项，提交需求方审查确认。

### 7.2 需求方审查

- **审查时间**：2026-12-17
- **审查结论**：☑ 通过　☐ 修改后通过　☐ 不通过
- **审查意见**：需求方确认文档通过；Q1–Q10 按当前草案决定执行。

---

## 八、附录：V2 预计涉及文件清单（供实现阶段参考）

**后端**

| 文件 | 预计变更 |
|---|---|
| `src/core/permissions.py`（新增） | 权限匹配函数、`require_permission` 依赖、用户有效权限码提取 |
| `src/core/exceptions.py` | 增加 401/403/10005 常量与消息 |
| `src/utils/jwt_utils.py` | `OAuth2PasswordBearer` 设置 `auto_error=False` |
| `src/core/deps.py` | `get_current_user` 统一 401 处理与文案 |
| `src/modules/captcha/service.py` | 验证码错误业务码调整为 `10005` |
| `src/modules/user/schema.py` | 新增 `CurrentUserRead`（含 `is_superuser`、精简 `roles`、`permissions`） |
| `src/modules/user/api.py` | `/me` 返回扩展；为其余用户接口挂载权限依赖；保持路由顺序 |
| `src/modules/{role,permission,provider,model,prompt,knowledge,tool,agent}/api.py` | 路由挂载 `require_permission(...)` |
| `src/modules/user/service.py`、`src/modules/role/service.py` | 提权保护校验（如 Q7 通过） |
| `init_data.py` | 权限码目录补全、`viewer` 角色、默认授权矩阵、幂等同步逻辑；移除/改造早退守卫 |
| `test/test_rbac.py`（新增） | 认证/授权/种子数据测试 |

**前端**

| 文件/模块 | 预计变更 |
|---|---|
| `app/src/services/api/system.ts` | 扩展已有 `getCurrentUser()` 与 `BackendUser` 类型（增加 `is_superuser`、`roles`、`permissions`） |
| `app/src/services/api/auth.ts` / `app/src/services/auth.ts` | 登录后水合当前用户权限；导出权限获取 API |
| `app/src/services/mock/auth.ts` | Mock 模式返回全量权限/超管标识 |
| `app/src/contexts/AuthContext.tsx` 或等价模块（新增） | 启动/刷新水合、登录后加载并缓存用户与权限，提供 `hasPermission` |
| `app/src/components/AuthGuard.tsx` / `PermissionGuard`（新增） | 路由/页面级权限校验、加载态与 403 页面 |
| `app/src/layouts/DashboardLayout.tsx` | 侧边栏菜单按权限过滤 |
| 各业务页面 | create/edit 路由守卫、操作按钮按权限显示/禁用 |
| `app/src/services/api/client.ts` | 处理响应体业务码 401/403，统一跳转/提示 |
| `app/src/App.tsx` | 路由接入权限守卫（含 create/edit 子路由） |
