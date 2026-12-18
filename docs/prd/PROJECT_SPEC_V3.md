# 辰光Agent平台 — 项目需求说明书 V3（全量版）

| 项目 | 内容 |
|---|---|
| 文档版本 | V3.0（全量整合版） |
| 编写日期 | 2026-12-18 |
| 基线文档 | `docs/PROJECT_SPEC.md`（V1）、`docs/prd/PROJECT_SPEC_V2.md`（V2，已审查通过） |
| 文档状态 | 全量需求基线（RBAC 需求继承 V2 已确认版本） |
| 本文档用途 | 整合 V1（平台全貌：架构、模块、约定）与 V2（RBAC 认证授权增量需求 + 智能助手规划），作为后续设计、开发、测试与验收的统一依据 |

---

## 一、文档说明

### 1.1 版本演进

| 版本 | 日期 | 定位 | 主要内容 |
|---|---|---|---|
| V1 `docs/PROJECT_SPEC.md` | 2026-03-20 | 项目说明书 | 平台概述、前后端架构、目录结构、核心基类、数据模型、开发约定、环境搭建 |
| V2 `docs/prd/PROJECT_SPEC_V2.md` | 2026-12-17 | 增量需求说明书 | RBAC 认证 + 授权完整需求（权限码目录、路由映射、角色矩阵、种子同步、前端权限联动、验收标准）+ 智能助手规划占位 |
| V3（本文档） | 2026-12-18 | 全量需求说明书 | 以 V1 为骨架、V2 为增量需求，整合为单一全量 PRD |

### 1.2 整合原则与冲突处理

1. **需求以 V2 为最高优先级**：V2 中新增或修订的需求（AUTH/AUTHZ/SEED/FE 编号条目、错误码、验收标准、Q1–Q10 决议）原样继承（澄清性修订见 14.3）；V1 与之冲突之处以 V2 为准。
2. **V1 的架构与约定保留**：目录结构、分层架构、核心基类、统一响应格式、开发步骤、设计文档索引等仍有效。
3. **状态描述按代码现状更新**：V1 编写时业务模块标注为「待实现」；当前代码中 provider / model / prompt / knowledge / tool / agent 等后端模块已落地，本版状态表按现状更新（见 2.4）。
4. **本地开发环境以当前代码为准**：默认 SQLite + fakeredis + 本地文件存储（免 Docker），MySQL / Redis / MinIO 作为 `docker/docker-compose.yaml` 提供的可选真实服务（见 3.2.8、第九章）。
5. **验证码错误码**：现状代码（`src/modules/captcha/service.py`，亦即 V1 时期既有实现）中验证码错误返回的 `10002` 被 V2 修订为 `10005`，本版统一采用 `10005`（见 5.7）。
6. **章节重排**：`/rongchuang-review-commit-push` 流程见 8.3，设计文档索引见第十五章。

### 1.3 术语与约定

| 术语 | 含义 |
|---|---|
| Agent | 智能体，绑定模型、Prompt、知识库与工具的可配置 AI 应用单元 |
| Prompt | 提示词模板，支持变量与版本发布/回滚 |
| RAG / 知识库 | 检索增强生成；知识库由文档 → 分段（Segment）构成 |
| RBAC | 基于角色的访问控制：用户 —(M:N)— 角色 —(M:N)— 权限 |
| 超级管理员 | `is_superuser=true` 的用户，直接放行所有权限校验 |
| 通配权限 | `资源:*` 或 `*` 形式的权限码，匹配对应资源下全部操作 |
| 业务码 | 统一响应体 `{"code": ..., "message": ..., "data": ...}` 中的 `code` 字段；业务异常统一 HTTP 200 + 业务码 |
| Mock 模式 | 前端 `VITE_USE_MOCK=true` 时使用内存 Mock 服务，不请求真实后端 |
| 五件套 | 后端模块统一分层：`model / schema / repository / service / api` |
| snake_case 字段 | 前端业务页面与服务对接真实后端时统一使用的字段命名（如 `model_id`、`call_count_7d`） |

---

## 二、项目概述

### 2.1 产品定位

辰光Agent平台是一个**企业级 AI Agent 管理平台**，提供 Agent 全生命周期管理、知识库（RAG）管理、Prompt 工程、模型与供应商管理、工具编排、对话日志分析、数据统计与 RBAC 系统管理等能力。

平台采用**前后端分离**架构：

- **后端**：Python 3.13 + FastAPI（异步），位于根目录 `src/`
- **前端**：React 19 + TypeScript + Vite，位于 `app/` 目录
- **数据库**：默认本地 SQLite（SQLAlchemy 异步 ORM，`sqlite+aiosqlite`），可通过 Docker 切换 MySQL
- **缓存**：默认 fakeredis（内存实现，接口与 Redis 一致），可切换真实 Redis
- **对象存储**：默认本地文件系统（`STORAGE_BACKEND=local`，落 `storage/` 目录），可切换 MinIO
- **数据库迁移**：Alembic

### 2.2 用户与角色

| 角色 | 编码 | 定位 |
|---|---|---|
| 超级管理员 | `admin`（且演示账号 `is_superuser=true`） | 系统全量管理；自动拥有全部权限 |
| 运营人员 | `operator` | 日常业务操作：Prompt / 知识库 / 工具 / Agent 可增改/发布，并可执行工具测试/检索测试；以上均不可删除；用户 / 角色 / 权限 / 供应商 / 模型只读（详见 5.5 矩阵） |
| 只读用户 | `viewer`（V2 新增） | 仅可查看各模块（仅 `*:list` 类权限）；本期 RBAC 落地时新增 |
| 自定义角色 | 管理员在 `/system/roles` 创建 | 按权限码自由组合 |

> 详细授权矩阵见 5.5。

### 2.3 总体架构

```
┌────────────────────────────────────────────────────────────┐
│                    浏览器（PC Web，React 19）               │
│  Pages ──> services/<module>.ts ──> Mock 或 API 实现        │
│  AuthContext/权限上下文 ── Layout / 路由守卫 / 按钮权限控制  │
└──────────────────────────┬─────────────────────────────────┘
                           │ HTTP JSON（/api/v1，Bearer JWT）
┌──────────────────────────▼─────────────────────────────────┐
│                FastAPI 后端（src/main.py）                  │
│  Middleware（日志/CORS）→ Router(api) → Service → Repository│
│  鉴权：get_current_user → require_permission(code)          │
├────────────────────────────────────────────────────────────┤
│  SQLAlchemy 2.0 async（SQLite / MySQL）                     │
│  Redis / fakeredis（验证码）  本地存储 / MinIO（文档文件）   │
└────────────────────────────────────────────────────────────┘
```

### 2.4 当前交付状态（截至 2026-12-18）

| 层 | 状态 |
|---|---|
| 后端 — RBAC 基础模块（用户/角色/权限/认证/验证码 CRUD + 登录） | ✅ 已实现 |
| 后端 — 业务模块（供应商/模型/Prompt/知识库/工具/Agent） | ✅ 已实现（含 5.4.2 列出的全部接口；部分底层逻辑为占位/模拟，见 4.1–4.6 现状说明） |
| 后端 — V2 RBAC 授权能力（`require_permission`、401/403 统一处理、`/users/me` 升级、种子同步） | ⏳ 待实现（V2 需求已审查通过，见第五章） |
| 前端 — 全部页面 UI + Mock 数据 + 业务页面 API 类型对接 | ✅ 已实现（工作台 `/`、对话日志、数据统计、系统管理扩展页面当前仅有 Mock 数据，真实模式下对应后端接口尚未实现，仅 `VITE_USE_MOCK=true` 时可用，见 4.0 注、4.7–4.9、5.9.1） |
| 前端 — 登录/验证码、系统用户/角色/权限页对接真实后端 | ✅ 已实现 |
| 前端 — V2 权限联动（权限上下文、菜单/路由/按钮控制、业务码 401/403 处理） | ⏳ 待实现（见 5.9） |
| 智能助手 | ⏸ 规划中，本期不实现（见 4.10） |

### 2.5 本期迭代目标、非目标与约束（继承 V2 §2）

#### 2.5.1 本期目标

- **G1**：所有业务接口默认要求登录，未登录/登录失效统一返回 `code=401`。
- **G2**：所有需要权限的接口按「资源:操作」权限码校验，已登录但无权限统一返回 `code=403`。
- **G3**：超级管理员（`is_superuser=true`）自动拥有全部权限；权限匹配支持 `资源:*` 通配。
- **G4**：提供当前用户能力接口 `GET /api/v1/users/me`，返回用户角色与有效权限码，供前端做菜单、路由、按钮级控制。
- **G5**：统一完整的权限码清单与内置角色授权矩阵，并通过 `init_data.py` 幂等初始化/补齐。
- **G6**：前端完成登录后权限加载、菜单过滤、路由守卫、按钮级权限控制及 401/403 统一处理。

#### 2.5.2 非目标（本期不做）

- ❌ 数据级/行级权限（如「只能查看自己创建的数据」）、部门、用户组、角色继承、权限继承树。
- ❌ 登录方式扩展：OAuth2/SSO/扫码登录、刷新令牌（Refresh Token）、服务端 token 黑名单/强制下线。
- ❌ 密码找回、首次登录改密、密码复杂度策略。
- ❌ 审计日志落库、API Key 鉴权接入（前端虽有 `/system/audit`、`/system/api-keys` 等页面，但后端尚无对应模块）。
- ❌ 重构现有 RBAC 表结构（不新增表、不改关联关系）。
- ❌ 智能助手的具体功能实现。
- ❌ 会话/对话/统计等仅有前端 Mock、没有后端接口的模块的鉴权（后端接口实现时再补充权限码）。

#### 2.5.3 约束

- 接口统一返回格式保持 `{"code": 200, "message": "success", "data": ...}`；业务异常继续由 `BizException` 返回 **HTTP 200 + 业务 code**（沿用 `src/core/exceptions.py` 现状）。
- 不破坏现有登录流程、现有页面调用方式与 Mock 模式。
- 后端遵循现有五件套分层（model / schema / repository / service / api），依赖注入使用 `Depends`。
- 平台仅 PC Web，无移动端 / 小程序 / 单体同构部署形态。

---

## 三、系统架构

### 3.1 目录结构

```
chenguang-agent-platform/
├── .env / .env.example          # 后端环境变量
├── alembic.ini                  # Alembic 配置
├── alembic/                     # 数据库迁移脚本
│   ├── env.py                   # 迁移环境（异步引擎，复用 settings.DATABASE_URL）
│   └── versions/                # 迁移版本文件
├── requirements.txt             # Python 依赖
├── start.bat                    # 一键启动（前后端 + 数据库），必须保持 GBK 编码 + CRLF
├── bootstrap_db.py              # 建库 / 迁移 / 损坏时备份重建
├── init_data.py                 # 演示数据与 RBAC 种子初始化（幂等）
├── wait_ready.py                # 启动就绪等待
├── docker/docker-compose.yaml   # 可选基础设施：MySQL / Redis / MinIO
├── docs/                        # 文档
│   ├── PROJECT_SPEC.md          # V1 基线
│   ├── prd/PROJECT_SPEC_V2.md   # V2 增量需求
│   ├── prd/PROJECT_SPEC_V3.md   # 本文档（全量 PRD）
│   ├── design/plans/            # 各模块设计计划书
│   ├── design/ui/               # 设计系统
│   └── ui/                      # 静态 UI 原型 HTML
├── src/                         # ===== 后端源码 =====
│   ├── main.py                  # FastAPI 入口：lifespan / 中间件 / 异常处理 / 路由注册 / /health
│   ├── core/                    # 核心基础设施
│   │   ├── config.py            # 配置管理（pydantic-settings，lru_cache 单例）
│   │   ├── base_model.py        # ORM 基类（id + created_at + updated_at）
│   │   ├── base_repository.py   # 通用 Repository（CRUD + 分页搜索）
│   │   ├── base_schema.py       # 通用响应 Schema（ResponseSchema + PageResult）
│   │   ├── deps.py              # FastAPI 依赖注入（get_current_user、get_db、PageParams）
│   │   ├── exceptions.py        # 业务异常 + 全局异常处理器
│   │   └── logger.py            # Loguru 日志配置
│   ├── infra/                   # 基础设施
│   │   ├── database.py          # SQLAlchemy 异步引擎 + 会话工厂
│   │   ├── redis_cache.py       # Redis 异步客户端（本地为 fakeredis）
│   │   └── minio_client.py      # 对象存储客户端（local 文件系统 / MinIO）
│   ├── middlewares/
│   │   └── logging.py           # 请求日志中间件
│   ├── modules/                 # ===== 业务模块（五件套） =====
│   │   ├── auth/                # 登录
│   │   ├── captcha/             # 验证码
│   │   ├── user/                # 用户
│   │   ├── role/                # 角色
│   │   ├── permission/          # 权限
│   │   ├── provider/            # 模型供应商
│   │   ├── model/               # 模型
│   │   ├── prompt/              # Prompt
│   │   ├── knowledge/           # 知识库
│   │   ├── tool/                # 工具
│   │   └── agent/               # Agent
│   └── utils/
│       ├── jwt_utils.py         # JWT 编解码 + OAuth2PasswordBearer
│       └── password_utils.py    # bcrypt 密码加密
├── test/                        # pytest + pytest-asyncio 后端测试
└── app/                         # ===== 前端源码 =====
    ├── .env.local               # 前端环境变量（VITE_USE_MOCK / VITE_API_BASE；.env 可选，当前仓库未提供）
    ├── package.json
    ├── src/
    │   ├── main.tsx / App.tsx   # 入口 / 路由定义
    │   ├── layouts/DashboardLayout.tsx  # 主布局（侧边栏 + 面包屑 + 内容区）
    │   ├── pages/               # 页面组件（按模块分目录）
    │   ├── components/          # AuthGuard、Pagination、ui/（Shadcn UI）
    │   ├── services/            # 数据服务层（Mock/API 切换）
    │   └── hooks/               # 自定义 Hooks
    └── docs/                    # 前端设计文档（各模块详细设计）
```

### 3.2 后端架构

#### 3.2.1 启动入口（`src/main.py`）

```bash
# 启动命令
uvicorn src.main:app --port 8080 --reload
```

`create_app()` 中：

1. 创建 FastAPI 实例（lifespan 管理启动/关闭资源）
2. 注册 `LoggingMiddleware`（请求耗时日志）与 `CORSMiddleware`（允许 `localhost:3000`、`localhost:5173`）
3. 注册全局异常处理器（`BizException` → HTTP 200 + 错误码，`Exception` → 500）
4. 注册路由（所有模块统一 `/api/v1` 前缀）
5. lifespan 启动时配置日志、确保对象存储桶存在；关闭时释放数据库连接池

此外提供健康检查路由 `GET /health`（返回 `{"status": "ok"}`）。

#### 3.2.2 已注册的 API 路由

| 前缀 | 模块 | 代表接口 | 权限映射（本期落地） |
|---|---|---|---|
| `/api/v1/auth` | 认证 | `POST /login` | 公开 |
| `/api/v1/captcha` | 验证码 | `GET`（获取）、`POST`（验证） | 公开 |
| `/api/v1/users` | 用户 | 创建/查询/删除、`GET /me`、`GET /search`、`PUT /{id}/roles`（无更新用户接口） | 见 5.4.2 |
| `/api/v1/roles` | 角色 | CRUD、`GET /search`、`PUT /{id}/permissions` | 见 5.4.2 |
| `/api/v1/permissions` | 权限 | CRUD、`GET /search` | 见 5.4.2 |
| `/api/v1/providers` | 供应商 | CRUD、`POST /{id}/test` | 细粒度，见 5.4.2 |
| `/api/v1/models` | 模型 | CRUD | 细粒度，见 5.4.2 |
| `/api/v1/prompts` | Prompt | CRUD、`POST /{id}/publish`、`POST /{id}/rollback`、`GET /{id}/versions` | 细粒度，见 5.4.2 |
| `/api/v1/knowledge-bases` | 知识库 | CRUD、配置、文档上传/重试/删除、分段、检索测试 | 细粒度，见 5.4.2 |
| `/api/v1/tools` | 工具 | CRUD、`POST /{id}/{enable,disable,test}` | 细粒度，见 5.4.2 |
| `/api/v1/agents` | Agent | CRUD、`POST /{id}/{start,stop,publish,rollback}`、`GET /{id}/versions` | 细粒度，见 5.4.2 |

完整「方法与路径 → 所需权限」映射见 5.4.2。

#### 3.2.3 分层架构（每个模块统一五件套）

```
modules/<module_name>/
├── api.py          # 路由层：接收请求 → 调用 Service → 封装 ResponseSchema 返回
├── service.py      # 业务层：业务逻辑 + 校验 → 调用 Repository
├── repository.py   # 数据层：继承 BaseRepository，提供特定查询方法
├── model.py        # ORM 模型：继承 BaseModel
└── schema.py       # Pydantic 模型：请求体 (Create/Update) + 响应体 (Read)
```

**依赖注入链**：

```
API 层 ← Depends(get_xxx_service)
  └── Service ← __init__(db: AsyncSession)
        └── Repository ← __init__(Model, db)
              └── BaseRepository（通用 CRUD + 分页搜索）
```

#### 3.2.4 核心基类

**BaseModel**（`src/core/base_model.py`）：

- 所有 ORM 模型继承此类
- 自带字段：`id`（自增主键，MySQL 为 `BigInteger`，SQLite 通过 `with_variant` 使用 `Integer` 以支持自增）、`created_at`、`updated_at`

**BaseRepository**（`src/core/base_repository.py`）：

- 泛型类 `BaseRepository[T]`，T 必须是 BaseModel 子类
- 提供：`get_by_id`、`get_all`、`create`、`update`、`delete`、`delete_by_id`
- 核心方法 `get_page(offset, limit, keyword, search_fields)` → 通用分页 + 模糊搜索

**ResponseSchema / PageResult**（`src/core/base_schema.py`）：

```python
class ResponseSchema(BaseModel, Generic[T]):
    code: int = 200
    message: str = "success"
    data: Optional[T] = None

class PageResult(BaseModel, Generic[T]):
    items: list[T] = []
    total: int = 0
    page: int = 1
    page_size: int = 20
```

#### 3.2.5 认证机制（现状 + V2 整改方向）

1. **登录流程**：`POST /api/v1/auth/login`
   - 前端提交 `{username, password, captcha_key, captcha_code}`
   - 后端先验证验证码（Redis/fakeredis 存储，5 分钟过期；一次性使用为 V2 要求，现状见下）
   - 再校验用户名/密码（bcrypt）
   - 成功更新 `last_login`，返回 JWT token（30 分钟有效期，HS256 算法）
2. **接口鉴权**：通过 `Depends(get_current_user)` 注入
   - 从 `Authorization: Bearer <token>` 提取 token
   - 解码 JWT 获取 `user_id`
   - 查询数据库返回完整 User 对象（含角色及权限，`lazy="selectin"` 立即加载），并校验用户存在且 `is_active=true`
3. **验证码**：`GET /api/v1/captcha`
   - 生成 4 位随机字符 + UUID key
   - 存入缓存（`captcha:{uuid}` → code，5 分钟过期；现状仅校验成功后删除 key，校验失败可重试；V2 要求「一次性使用」，见 AUTH-02）
   - 返回 base64 图片 + key

> **V2 整改要求**（详见第五章）：`OAuth2PasswordBearer` 设置 `auto_error=False`，缺 token/非法/过期/用户不存在/禁用统一返回业务码 `401`；验证码内容错误改用 `10005`；业务接口统一挂载 `require_permission("<code>")`。

#### 3.2.6 数据库模型关系

```
Users ──M:N (user_roles)──> Roles ──M:N (role_permissions)──> Permissions

ModelProvider 1 ──> 0..* LLMModel
LLMModel 0..1 <── 0..* Agent (model_id 可空，删除模型时置空；现状待实现，见 4.2)

Prompt 1 ──* PromptVersion
KnowledgeBase 1 ──* Document 1 ──* Segment
Agent 1 ──* AgentVersion
Agent ..> Prompt / KnowledgeBase / Tool（配置中的逻辑引用）
```

- `user_roles`：复合主键（user_id + role_id）
- `role_permissions`：复合主键（role_id + permission_id）
- 用户-角色、角色-权限、模型-供应商、Prompt-版本关系配置 `lazy="selectin"` 立即加载；其余关系（如 Agent-版本、知识库-文档/分段）默认懒加载
- 完整表清单见第七章

#### 3.2.7 配置管理

通过 `.env` 文件 + `pydantic-settings` 管理（`core/config.py:get_settings()` 为 `lru_cache` 单例）：

```env
APP_NAME=辰光Agent
APP_ENV=dev
APP_DEBUG=true
DB_HOST=127.0.0.1
DB_PORT=3306
DB_USER=root
DB_PASSWORD=123456
DB_NAME=chenguang
REDIS_HOST=localhost
REDIS_PORT=6379
REDIS_PASSWORD=123456
REDIS_DB=0
MINIO_ENDPOINT=localhost:9000
MINIO_ACCESS_KEY=minioadmin
MINIO_SECRET_KEY=minioadmin
MINIO_BUCKET=knowledge-docs
MINIO_SECURE=false
STORAGE_BACKEND=local          # local=本地文件系统（默认，免 Docker）；minio=MinIO
STORAGE_LOCAL_DIR=./storage
LOG_LEVEL=DEBUG
LOG_DIR=logs
```

> 说明：`DB_*` / `REDIS_*` / `MINIO_*` 仅在切换真实服务时使用。本地默认使用 SQLite（`Settings.DATABASE_URL` 属性硬编码返回 `sqlite+aiosqlite:///./chenguang.db`）、fakeredis（内存实现）与本地文件存储（`STORAGE_BACKEND=local`），上述连接参数在本地默认模式下不生效。

#### 3.2.8 本地化基础设施（免 Docker）

| 依赖 | 本地默认实现 | 切换真实服务 |
|---|---|---|
| 数据库 | SQLite：`DATABASE_URL` 返回 `sqlite+aiosqlite:///./chenguang.db` | `config.py` 切换 MySQL 连接串；`docker compose -f docker/docker-compose.yaml up -d` |
| 缓存 | fakeredis（内存实现，接口与 Redis 一致） | 切换为真实 Redis 客户端 |
| 对象存储 | `STORAGE_BACKEND=local`，文件落 `STORAGE_LOCAL_DIR`（默认 `./storage`） | `STORAGE_BACKEND=minio` + MinIO 服务 |

#### 3.2.9 数据库迁移（Alembic）

```bash
# 生成迁移脚本
alembic revision --autogenerate -m "描述本次变更"
# 执行迁移
alembic upgrade head
# 回滚
alembic downgrade -1
```

`alembic/env.py` 已配置异步引擎，从 `settings.DATABASE_URL` 读取数据库 URL。V2 RBAC 明确不新增表、不修改现有表字段，无需迁移（SEED-06）。

### 3.3 前端架构

#### 3.3.1 技术栈

| 类别 | 技术 | 版本 |
|---|---|---|
| 框架 | React + TypeScript | React 19, TS 5.9 |
| 构建 | Vite | 7.x |
| 路由 | React Router | v7 |
| UI 组件库 | Shadcn UI (Radix UI) | 最新 |
| 样式 | Tailwind CSS | v4 |
| 图标 | Lucide React | 最新 |
| 状态管理 | React useState（无全局状态库） | - |
| HTTP 客户端 | 原生 fetch 封装 | - |

#### 3.3.2 启动方式

```bash
cd app
npm install
npm run dev          # 按 app/.env.local 配置运行（当前 VITE_USE_MOCK=false，连接真实后端）

# 显式连接真实后端
VITE_USE_MOCK=false VITE_API_BASE=http://localhost:8080/api/v1 npm run dev

# 显式使用 Mock 模式
VITE_USE_MOCK=true npm run dev
```

> `app/.env.local` 当前设 `VITE_API_BASE=http://localhost:8080/api/v1`、`VITE_USE_MOCK=false`，因此当前仓库直接执行 `npm run dev` 实际连接真实后端。仅当未配置环境变量时，`services/config.ts` 才回退到代码默认值（`API_BASE=http://localhost:8080/api`、`USE_MOCK=true`），即 `USE_MOCK` 仅在 `VITE_USE_MOCK` 显式为 `'false'` 时关闭。

#### 3.3.3 路由结构（`App.tsx`）

```
/login                          → Login（独立页面，无侧边栏）
/                               → AuthGuard → DashboardLayout 包裹
  ├── /                         → Dashboard（工作台）
  ├── /profile                  → Profile（个人信息）
  ├── /settings                 → Settings（个人设置）
  ├── /agents                   → AgentList
  ├── /agents/create            → AgentCreate
  ├── /agents/:id               → AgentDetail
  ├── /agents/:id/edit          → AgentCreate（复用）
  ├── /agents/:id/test          → AgentTest
  ├── /agents/:id/versions      → AgentVersions
  ├── /agents/:id/monitor       → AgentMonitor
  ├── /models                   → ModelList
  ├── /models/create            → ModelCreate
  ├── /models/:id/edit          → ModelCreate（复用）
  ├── /models/:id/test          → ModelTest
  ├── /models/providers         → ModelProviders
  ├── /prompts                  → PromptList
  ├── /prompts/create           → PromptCreate
  ├── /prompts/:id/edit         → PromptCreate（复用）
  ├── /prompts/:id/versions     → PromptVersions
  ├── /knowledge                → KnowledgeList
  ├── /knowledge/create         → KnowledgeCreate
  ├── /knowledge/:id            → KnowledgeDetail
  ├── /knowledge/:id/documents  → KnowledgeDocuments
  ├── /knowledge/:id/segments   → KnowledgeSegments
  ├── /knowledge/:id/test       → KnowledgeTest
  ├── /tools                    → ToolList
  ├── /tools/create             → ToolCreate
  ├── /tools/:id                → ToolDetail
  ├── /conversations            → ConversationList
  ├── /conversations/:id        → ConversationDetail
  ├── /analytics                → AnalyticsUsage
  ├── /analytics/costs          → AnalyticsCosts
  ├── /analytics/evaluation     → AnalyticsEvaluation
  ├── /system/users             → SystemUsers
  ├── /system/roles             → SystemRoles
  ├── /system/permissions       → SystemPermissions
  ├── /system/api-keys          → SystemApiKeys
  ├── /system/audit             → SystemAudit
  ├── /system/alerts            → SystemAlerts
  └── /system/settings          → SystemSettings
```

路由级权限要求与页面内操作权限映射见 5.9.1。

#### 3.3.4 数据服务层（核心设计）

**Mock/API 无缝切换**：

```
app/src/services/
├── config.ts              # USE_MOCK 开关 + API_BASE
├── agent.ts               # 对外暴露：export const agentService = USE_MOCK ? mock : api
├── model.ts / prompt.ts / knowledge.ts / tool.ts / conversation.ts / analytics.ts / dashboard.ts / system.ts / auth.ts
├── types/                 # TypeScript 类型定义（所有接口数据结构）
│   ├── common.ts / agent.ts / model.ts / prompt.ts / knowledge.ts / tool.ts
│   └── conversation.ts / analytics.ts / dashboard.ts / system.ts
├── mock/                  # Mock 实现（模拟延迟，内存数据操作）
│   ├── agent.ts / model.ts / ... / data/（新业务 Mock 服务使用内联中文数据，各列表约 6 条；`data/` 下 agents/models/prompts/tools/knowledge* 等为旧类型历史数据文件，目前仅 analytics/conversation/dashboard/system 的 Mock 引用 `data/`）
└── api/                   # 真实 API 实现（调用 apiClient）
    ├── client.ts          # fetch 封装（GET/POST/PUT/DELETE，自动解析 data 字段）
    ├── agent.ts / model.ts / prompt.ts / knowledge.ts / tool.ts / system.ts / auth.ts / ...
```

**切换原理**：

```typescript
// services/config.ts
export const USE_MOCK = import.meta.env.VITE_USE_MOCK !== 'false'
export const API_BASE = import.meta.env.VITE_API_BASE || 'http://localhost:8080/api'

// services/agent.ts
import { USE_MOCK } from './config'
import { mockAgentService } from './mock/agent'
import { apiAgentService } from './api/agent'
export const agentService = USE_MOCK ? mockAgentService : apiAgentService
```

**页面调用方式**：

```typescript
import { agentService } from '@/services/agent'
const data = await agentService.getAgents({ page: 1, page_size: 20 })
```

#### 3.3.5 API 客户端（`services/api/client.ts`）

基于原生 `fetch` 封装的 `ApiClient` 类：

- 支持 `get`、`post`、`put`、`delete` 方法
- GET 请求自动拼接 query params
- 自动解析响应中的 `data` 字段
- 统一 `Content-Type: application/json`（`FormData` 文件上传时自动省略，由浏览器生成 multipart boundary）
- **自动注入 `Authorization: Bearer <token>`**（从 `localStorage` 读取）
- **401 自动跳转 `/login`**（token 过期处理；现状仅识别 HTTP status，V2 要求扩展为按响应体业务码识别，见 5.9 FE-06）
- 业务错误码自动抛出 `Error`（`code !== 200` 且 `code !== 0`；`code === 0` 也按成功处理，兼容旧 Mock 接口约定）

Token 管理通过 `tokenStorage` 工具统一操作：

```typescript
import { tokenStorage } from '@/services/api/client'
tokenStorage.set(token)   // 登录后存储
tokenStorage.get()        // 读取
tokenStorage.remove()     // 退出时清除
```

#### 3.3.6 认证服务（`services/auth.ts`）

```typescript
import { authService } from '@/services/auth'

// 获取验证码（返回 { key, image } ）
const captcha = await authService.getCaptcha()

// 登录（成功后自动存储 token）
await authService.login({ username, password, captcha_key, captcha_code })

// 退出（清除 token）
authService.logout()

// 检查是否已登录
authService.isLoggedIn()
```

Mock 模式下：`getCaptcha()` 返回固定 key 与空图片的占位验证码，登录不校验验证码内容与密码强度，直接生成 mock token。V2 要求 Mock 模式下当前用户返回全量权限 / `is_superuser=true`（见 5.9 FE-01、Q9）。

#### 3.3.7 主布局（`layouts/DashboardLayout.tsx`）

- 左侧固定侧边栏：导航菜单（工作台/Agent 管理/模型管理/...）+ 系统管理子菜单
- 顶部面包屑导航（根据路由自动生成）
- 侧边栏底部用户头像下拉菜单（个人信息/设置/退出）
- 内容区通过 `<Outlet />` 渲染子路由
- V2 要求：侧边栏菜单按权限过滤（见 5.9 FE-03）

#### 3.3.8 页面组件结构

每个模块的页面文件位于 `app/src/pages/<module>/`，通过 `index.ts` 统一导出：

```typescript
// pages/agent/index.ts
export { default as AgentList } from './List'
export { default as AgentCreate } from './Create'
export { default as AgentDetail } from './Detail'
// ...
```

页面组件通用模式：

1. `useState` 管理本地状态
2. `useEffect` 中调用 service 加载数据
3. 使用 Shadcn UI 组件（Card, Table, Badge, Button 等）构建 UI
4. 列表页支持搜索、筛选、分页
5. 详情页支持编辑、删除确认对话框

### 3.4 统一响应与异常约定

**成功响应**：

```json
{ "code": 200, "message": "success", "data": { ... } }
```

**分页响应**：

```json
{
  "code": 200,
  "message": "success",
  "data": { "items": [], "total": 0, "page": 1, "page_size": 20 }
}
```

**业务异常**：`raise BizException(code=..., message=...)` → **HTTP 200** + `{"code": ..., "message": "...", "data": null}`。

**业务错误码总表**：

| 业务 code | 含义 | 触发场景 | HTTP 状态码 |
|---|---|---|---|
| `200` | 成功 | 正常返回 | 200 |
| `401` | 未登录或登录已失效 | 无 token、token 非法/过期、token 中用户不存在、用户被禁用 | 200（统一响应） |
| `403` | 无权限 | 已登录但缺少接口所需权限 | 200（统一响应） |
| `10001` | 验证码不存在或已过期 | 登录验证码不存在/已过期 | 200 |
| `10002` | 用户不存在 | 登录用户名不存在 | 200 |
| `10003` | 密码错误 | 登录密码不匹配 | 200 |
| `10004` | 用户已被禁用 | 登录账号 `is_active=false` | 200 |
| `10005` | 验证码错误 | 登录验证码内容不匹配（V2 从原 `10002` 独立出来，消除撞码） | 200 |

> **前端重要约定**：由于业务异常统一以 HTTP 200 + body `code` 返回，前端 `apiClient` 必须以响应体 `code` 为准处理 401/403，而不是只判断 HTTP 状态码。

---

## 四、业务功能模块需求

### 4.0 模块总览

| 模块 | 后端前缀 | 前端页面路由 | 后端持久化表 | 状态 |
|---|---|---|---|---|
| 模型供应商 | `/api/v1/providers` | `/models/providers` | `model_providers` | ✅ 已实现 |
| 模型管理 | `/api/v1/models` | `/models`、`/models/create`、`/models/:id/edit`、`/models/:id/test` | `models` | ✅ 已实现 |
| Prompt 管理 | `/api/v1/prompts` | `/prompts`、`/prompts/create`、`/prompts/:id/edit`、`/prompts/:id/versions` | `prompts`、`prompt_versions` | ✅ 已实现 |
| 知识库管理 | `/api/v1/knowledge-bases` | `/knowledge`、`/knowledge/create`、`/knowledge/:id`、`/knowledge/:id/documents`、`/knowledge/:id/segments`、`/knowledge/:id/test` | `knowledge_bases`、`documents`、`segments` | ✅ 已实现 |
| 工具管理 | `/api/v1/tools` | `/tools`、`/tools/create`、`/tools/:id` | `tools` | ✅ 已实现 |
| Agent 管理 | `/api/v1/agents` | `/agents`、`/agents/create`、`/agents/:id`、`/agents/:id/edit`、`/agents/:id/test`、`/agents/:id/versions`、`/agents/:id/monitor` | `agents`、`agent_versions` | ✅ 已实现 |
| 对话日志 | —（仅前端 Mock） | `/conversations`、`/conversations/:id` | 无 | ⏸ 后续规划 |
| 数据统计 | —（仅前端 Mock） | `/analytics`、`/analytics/costs`、`/analytics/evaluation` | 无 | ⏸ 后续规划 |
| 系统管理扩展 | —（仅前端 Mock） | `/system/api-keys`、`/system/audit`、`/system/alerts`、`/system/settings` | 无 | ⏸ 后续规划 |
| RBAC（用户/角色/权限/认证） | `/api/v1/users`、`/api/v1/roles`、`/api/v1/permissions`、`/api/v1/auth`、`/api/v1/captcha` | `/system/users`、`/system/roles`、`/system/permissions` | `users`、`roles`、`permissions`、`user_roles`、`role_permissions` | 基础已实现，V2 授权能力待实现（见第五章） |
| 工作台 | —（仅前端 Mock） | `/` | 无 | ⏸ 后续规划（`/dashboard/*` 后端接口未实现） |
| 智能助手 | — | — | 无 | ⏸ 规划中（见 4.10） |

> 4.1–4.6 各模块表中的权限码为 V2 引入的统一授权要求，实现细节见第五章（含 5.4.2 完整路由映射）；各模块的详细设计见 `docs/design/plans/`。工作台 `/`、对话日志、数据统计、系统管理扩展页面当前仅有前端 Mock 数据，对应后端接口尚未实现，仅在 `VITE_USE_MOCK=true` 时可用（当前 `app/.env.local` 为 `VITE_USE_MOCK=false`）。

### 4.1 模型供应商管理（provider）

**功能范围**：模型供应商的增删改查与连接测试。

**核心字段**：`name`（名称）、`type`（`openai` / `anthropic` / `aliyun` / `azure` / `local` / `custom`）、`status`、`endpoint`（API 端点地址）、`api_key`（只写不读，任何读取接口不返回前端；现状明文/演示存储，加密列为后续范围；当前前端类型仍声明该字段，待按 `provider-plan.md` Task 4 移除）、`description`。

**主要接口与权限**：

| 方法与路径 | 所需权限 |
|---|---|
| `GET /providers` | `provider:list` |
| `GET /providers/{provider_id}` | `provider:list` |
| `POST /providers` | `provider:create` |
| `PUT /providers/{provider_id}` | `provider:update` |
| `DELETE /providers/{provider_id}` | `provider:delete` |
| `POST /providers/{provider_id}/test` | `provider:test` |

**前端页面**：`/models/providers`，按 `provider:list` 进入；页面内创建/编辑/删除/测试按钮分别受 `provider:create` / `provider:update` / `provider:delete` / `provider:test` 控制。

**现状说明**：连接测试为模拟实现（直接返回成功并将 `status` 置为 `connected`，代码带 TODO），后续替换为基于 `provider.type` 的真实连接测试。

### 4.2 模型管理（model）

**功能范围**：模型（LLM）的添加、查看、修改、删除与连接测试页面支持。

**核心字段**：`name`（显示名称）、`model_id`（模型标识，如 `gpt-4o`）、`provider_id`（所属供应商）、`capabilities`（能力标签，如 `function_call,vision,streaming`）、`context_length`、`status`、`input_price`、`output_price`、`currency`、`is_default`（默认模型）、`description`。

**主要接口与权限**：

| 方法与路径 | 所需权限 |
|---|---|
| `GET /models` | `model:list` |
| `GET /models/{model_id}` | `model:list` |
| `POST /models` | `model:create` |
| `PUT /models/{model_id}` | `model:update` |
| `DELETE /models/{model_id}` | `model:delete` |

**业务规则**（设计计划基线）：

- 默认模型互斥：同一时刻仅一个模型 `is_default=true`（现状由 Service 层创建/更新时先取消旧默认，先查后改，无数据库唯一约束；高并发下存在竞态，后续可加事务锁/约束，见 `model-plan.md` 风险）。
- 删除模型后，引用该模型的 Agent 的 `model_id` 置空（`SET NULL`），避免悬空引用。**现状**：删除模型仅执行删除（未显式置空），且本地 SQLite 默认未开启外键，该规则当前不生效，待按 `model-plan.md` Task 2 落实（见第十二章风险）。

**前端页面**：`/models`、`/models/create`、`/models/:id/edit`、`/models/:id/test`。页面权限与操作权限映射见 5.9.1。其中 `/models/:id/test` 为未完成的演示页面：页面通过 `modelService.getModel` 读取模型详情，对话功能直接请求不存在的 `/api/v1/chat/stream`（硬编码地址，未走 `apiClient`），当前无论 Mock/真实模式发送消息均会失败（且 token 读取键 `token` 与 `tokenStorage` 的 `access_token` 不一致）；无独立后端测试接口与权限码，按页面所属 `model:list` 进入。

### 4.3 Prompt 管理（prompt）

**功能范围**：Prompt 模板的工程化管理，包括变量定义、版本发布与回滚。

**核心字段**：`name`、`description`、`category`、`tags`、`content`（正文）、`variables`（变量定义数组：name/type/description/default_value/required；旧 Mock 类型字段为 `defaultValue`）、`version`、`status`（`draft` / `published`）、`created_by`。

**版本管理**：`prompt_versions` 保存内容快照（`prompt_id`、`version`、`content`、`changelog`、`is_current`、`published_by`、`published_at`）；发布新版本创建快照并设为当前版本；回滚切换当前版本。

**主要接口与权限**：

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

**前端页面**：`/prompts`、`/prompts/create`、`/prompts/:id/edit`、`/prompts/:id/versions`；支持创建/编辑/发布、变量管理 + 预览、版本查看与回滚。

**现状说明**：回滚接口后端 `RollbackRequest` 需 `version_id`（int），前端当前发送 `version`（string，版本号），真实模式下调用回滚会因缺少 `version_id` 返回 422 失败（仅 Mock 模式可用），待前后端对齐修复。

### 4.4 知识库管理（knowledge / RAG）

**功能范围**：知识库创建与配置、文档上传/处理/重试/删除、分段管理、检索测试。

**核心对象**：

- **KnowledgeBase**：`name`、`description`、`status`（`ready` / `indexing` / `error` / `empty`）、`document_count`、`segment_count`、`embedding_model`、分段策略（`chunk_method`：`paragraph` / `fixed` / `sentence` 等、`chunk_size`、`chunk_overlap`）、检索策略（`retrieval_strategy`：`vector` / `hybrid` 等、`top_k`、`similarity_threshold`）、`created_by`。
- **Document**：`knowledge_base_id`、`file_name`、`file_type`（pdf/docx/md/txt/html/csv）、`file_size`、`minio_path`（对象存储路径）、`status`（`pending` / `processing` / `completed` / `failed`）、`segment_count`、`word_count`、`error_message`、`uploaded_by`、`processed_at`。
- **Segment**：`knowledge_base_id`、`document_id`、`position`、`content`、`word_count`、`token_count`、`hit_count`。

**主要接口与权限**：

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

**前端页面**：`/knowledge`、`/knowledge/create`、`/knowledge/:id`（文档管理 Tab / 概览 Tab / 配置 Tab）、`/knowledge/:id/documents`、`/knowledge/:id/segments`、`/knowledge/:id/test`（左右两栏检索测试）。

**现状说明**：`POST /knowledge-bases/{kb_id}/retrieval-test` 路由已建，但 `KnowledgeService.retrieval_test` 当前为 `# TODO 待实现` 并返回 `None`（`data: null`），真实模式下 `/knowledge/:id/test` 页面渲染结果会报错，需按 `knowledge-plan.md` Task 3 补齐；文档上传后的异步解析/分段处理同样为预留（`upload_document` 中 TODO），新上传文档状态会停留在 `pending`，后续补齐。另分段列表接口 `GET /knowledge-bases/{kb_id}/segments` 当前未接收 `document_id` 查询参数（Service 虽有该参数但路由未声明与传递），真实模式下前端按文档过滤不生效，待补齐路由参数。

### 4.5 工具管理（tool）

**功能范围**：工具注册、更新、启用/禁用、删除与调用测试；自动生成 Function Calling 定义。

**核心字段**：`name`（唯一）、`description`、`type`（`builtin` / `http_api` / `custom_function`）、`status`（`enabled` / `disabled`；ORM 取值另含 `error`，页面当前使用前两者）、`config`（HTTP API 配置或自定义函数配置）、`function_definition`（Function Calling JSON Schema）、`call_count_7d`、`success_rate`、`avg_latency`、`created_by`。

**主要接口与权限**：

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

**前端页面**：`/tools`、`/tools/create`、`/tools/:id`（详情展示统计数据，支持 JSON 参数测试工具）。

**现状说明**：工具测试为占位模拟（直接返回「测试成功」，代码带 TODO），后续按 `tool.type` 执行真实 HTTP / 自定义函数测试。

### 4.6 Agent 管理（agent）

**功能范围**：Agent 全生命周期管理——创建/编辑、详情查看、启动/停止、发布版本、版本列表与回滚、对话测试、监控。

**核心字段**：`name`、`description`、`type`（`conversation` / `tool` / `analysis` / `creative` / `workflow`）、`status`（`active` / `inactive` / `error` / `draft`）、`model_id`（外键，可空；删除模型时置空，现状待实现，见 4.2）、`config`（JSON 复合配置：后端 `AgentConfigSchema` 定义为 `model / prompt / rag / tools / advanced` 五段，每段可选；现状 `init_data.py` 与前端 Agent 表单使用扁平 snake_case 键（如 `system_prompt`、`temperature`、`max_tokens`），真实 API 创建/更新时会被 Schema 忽略而丢失，需按 `agent-plan.md` 对齐或补充转换）、`success_rate`、`call_count_7d`、`version`（语义化版本字符串，如 `v1.0`）、`created_by`。

**版本管理**：`agent_versions` 保存配置快照（`agent_id`、`version`、`config`、`changelog`、`is_current`、`published_by`、`published_at`）；发布创建 `AgentVersion` 快照并设为当前版本；回滚切换到指定版本。

**主要接口与权限**：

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

**前端页面**：`/agents`、`/agents/create`、`/agents/:id`、`/agents/:id/edit`、`/agents/:id/test`、`/agents/:id/versions`、`/agents/:id/monitor`。其中 `/agents/:id/test`（对话测试）与 `/agents/:id/monitor`（监控）为前端演示页面（对话与监控数据为本地模拟），当前无独立后端接口与权限码，按页面所属 `agent:list` 进入。

**现状说明**：启动/停止当前均仅切换 `status` 状态位（启动逻辑带 TODO，尚未加载模型、初始化连接）；回滚接口后端 `RollbackRequest` 需 `version_id`（int），前端当前发送 `version`（string，版本号），真实模式下调用回滚会因缺少 `version_id` 返回 422 失败（仅 Mock 模式可用），待前后端对齐修复。

### 4.7 对话日志（前端 Mock / 后续规划）

- 当前仅有前端 Mock 页面：`/conversations`（列表）、`/conversations/:id`（详情、链路追踪、标注、导出）。
- 仅在 `VITE_USE_MOCK=true` 时可用；当前 `app/.env.local` 为 `VITE_USE_MOCK=false`，而 `apiConversationService` 请求的后端接口尚不存在，因此默认配置下该页面不可用。
- 本期无后端接口、无数据表，仅需登录、不控权（见 5.9.1）。
- 后续后端接口落地时补充权限码与数据模型。
- 前端类型定义见 7.3。

### 4.8 数据统计（前端 Mock / 后续规划）

- 当前仅有前端 Mock 页面：`/analytics`（用量统计）、`/analytics/costs`（费用分析）、`/analytics/evaluation`（效果评估）。
- 仅在 `VITE_USE_MOCK=true` 时可用；当前 `app/.env.local` 为 `VITE_USE_MOCK=false`，而 `apiAnalyticsService` 请求的后端接口尚不存在，因此默认配置下这些页面不可用。
- 本期无后端接口、无数据表，仅需登录、不控权。
- 后续后端接口落地时补充权限码与数据模型。

### 4.9 系统管理扩展（前端 Mock / 后续规划）

- `/system/api-keys`（API Key 管理）、`/system/audit`（审计日志）、`/system/alerts`（告警规则）、`/system/settings`（系统设置）当前为前端 Mock 页面。
- 仅在 `VITE_USE_MOCK=true` 时可用；当前 `app/.env.local` 为 `VITE_USE_MOCK=false`，而 `apiSystemService` 尚缺上述页面对应的真实 API 方法，因此默认配置下这些页面不可用。
- 本期仅需登录、不控权；对应后端模块落地时补齐权限码、接口与数据表。

### 4.10 智能助手（规划中，待对齐）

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

## 五、RBAC 认证与授权需求

> 本章完整继承 `docs/prd/PROJECT_SPEC_V2.md` 第三章（2026-12-17 需求方审查通过）。

### 5.1 概念模型

沿用现有模型：

```
Users ──M:N (user_roles)──> Roles ──M:N (role_permissions)──> Permissions
```

- **用户（User）**：可拥有多个角色；字段 `is_active`、`is_superuser` 参与认证/授权判断。
- **角色（Role）**：权限集合，`code` 唯一。
- **权限（Permission）**：以 `code` 标识，格式约定为 `资源:操作`，例如 `agent:create`、`knowledge:list`。
- **超级管理员**：`is_superuser=true` 的用户直接放行所有权限校验（仍需登录且 `is_active=true`）。
- **通配权限**：权限码 `资源:*` 表示该资源下的全部操作，例如 `agent:*` 匹配 `agent:list`、`agent:create` 等；`*`（可选保留）匹配全部权限。现有种子数据中已有 `agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*`，本期保留且该语义生效。

### 5.2 认证需求（Authentication）

| 编号 | 需求 |
|---|---|
| AUTH-01 | 登录接口保持 `POST /api/v1/auth/login`，请求体 `{username, password, captcha_key, captcha_code}`，响应 `{access_token, token_type: "bearer"}`。 |
| AUTH-02 | 登录前校验验证码（Redis/fakeredis，5 分钟过期，一次性使用）。失败返回：验证码不存在/已过期 `10001`；验证码错误 `10005`（V2 调整，原代码错误地返回了与「用户不存在」冲突的 `10002`）。注：现状实现仅在校验成功后删除 key，校验失败不删除；按本需求「一次性使用」应确保验证码首次校验后即失效（成功或失败均消费），防止同一 key 暴力重试。 |
| AUTH-03 | 校验用户存在、`is_active=true`、密码正确（bcrypt）；失败返回既有业务码 `10002`/`10004`/`10003`。 |
| AUTH-04 | 登录成功更新 `last_login`，签发 JWT（HS256，默认 30 分钟有效，payload 含 `sub`=用户 id、`username`、`email`）。 |
| AUTH-05 | 受保护接口从 `Authorization: Bearer <token>` 解析 token。缺少 token、token 非法/过期、用户不存在、用户被禁用，统一返回业务码 `401`、消息「未登录或登录已过期」。实现须将 `OAuth2PasswordBearer` 配置为 `auto_error=False`，由 `get_current_user` 统一抛 `BizException`（现状缺 token 时由 FastAPI 返回 HTTP 401 + `{"detail":"Not authenticated"}`，需整改）。 |
| AUTH-06 | 退出登录由前端清除本地 token 与用户信息（`authService.logout()`）；本期不提供服务端登出接口，JWT 到期前保持有效（已知限制，写入文档）。 |
| AUTH-07 | `GET /api/v1/users/me` 升级为「当前登录用户能力接口」：仅要求登录，不要求额外权限；返回当前用户基本信息、`is_superuser`、角色列表、有效权限码集合。 |
| AUTH-08 | `GET /api/v1/users/me` 的 `permissions` 字段为当前用户全部角色权限码的去重并集；超级管理员返回系统全部权限码且 `is_superuser=true`。 |

`GET /api/v1/users/me` 响应示例（普通用户，`permissions` 为节选）：

```json
{
  "code": 200,
  "message": "success",
  "data": {
    "id": 2,
    "username": "operator",
    "email": "operator@example.com",
    "is_active": true,
    "is_superuser": false,
    "roles": [
      { "id": 2, "code": "operator", "name": "运营人员", "description": "日常业务操作人员" }
    ],
    "permissions": ["agent:create", "agent:list", "agent:publish", "agent:update", "user:list"]
  }
}
```

> 说明：超级管理员（`is_superuser=true`）下 `permissions` 返回系统全部权限码（去重并排序）；普通用户返回角色关联的权限码原始集合的去重并集（可能包含 `资源:*` 通配码），前端与后端使用同一套匹配规则（精确匹配 / `资源:*` / `*` / `is_superuser`）。

**公开接口（无需登录）**：

| 接口 | 说明 |
|---|---|
| `GET /health` | 健康检查 |
| `POST /api/v1/auth/login` | 登录 |
| `GET /api/v1/captcha` | 获取验证码 |
| `POST /api/v1/captcha` | 校验验证码 |

除以上接口外，**所有后端接口默认要求登录**（`/api/v1/users/me` 仅需登录、不要求额外权限）。

### 5.3 授权需求（Authorization）

| 编号 | 需求 |
|---|---|
| AUTHZ-01 | 默认拒绝：未显式标注权限的受保护接口也不能匿名访问；所有业务接口必须挂载统一权限依赖（或仅登录依赖）。 |
| AUTHZ-02 | 后端提供统一的权限校验依赖，供路由声明所需权限，语义为：`require_permission("<code>")`。校验顺序：先认证（401）→ 超管放行 → 权限匹配（不通过返回 403）。 |
| AUTHZ-03 | 权限匹配规则：用户拥有精确匹配的权限码；或拥有 `<资源>:*` 通配码；或拥有 `*`；或 `is_superuser=true`。任一满足即放行。`<资源>:*` 按资源前缀匹配该资源下的全部权限码（包括未来新增的该资源操作，例如 `agent:*` 匹配 `agent:list`、`agent:create`，也匹配未来新增的 `agent:export`）。 |
| AUTHZ-04 | 无权限返回业务码 `403`，消息「无权限执行此操作」，`data=null`；不向客户端泄露服务端堆栈或内部信息。 |
| AUTHZ-05 | 每个接口只声明一个必需权限码（见 5.4.2 路由-权限映射表）；若接口同时涉及多种能力，按最小必要原则选择最贴近的权限码。 |
| AUTHZ-06 | 权限数据实时以数据库为准（每次请求从当前用户角色/权限关联读取），管理员修改角色权限后无需用户重新登录即可生效（前端菜单在下次刷新/重新拉取 `/users/me` 后生效）。 |
| AUTHZ-07 | 用户自身的角色/权限变更、账号禁用立即影响后续接口调用（`get_current_user` 每次查库校验 `is_active`）。 |
| AUTHZ-08 | **提权保护（草案已确认，Q7）**：非超管用户不得通过 `PUT /users/{id}/roles` 分配 `admin` 角色；非超管用户不得通过 `PUT /roles/{id}/permissions` 修改 `admin` 角色的权限；不允许删除当前登录用户自己（本条对所有用户生效，验收 #18 以非超管场景验证）；内置角色 `admin` 不允许删除。违反上述规则返回 `code=403`。 |

### 5.4 权限码清单与路由映射

#### 5.4.1 权限码目录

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
>
> 名称差异说明：`init_data.py` 既有种子中 `role:assign` 名称为「分配角色」；SEED-01 规定已存在权限码不修改名称，故实施后其名称可能保持「分配角色」，语义以 `code` 为准。

#### 5.4.2 路由-权限映射表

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

### 5.5 内置角色与默认授权矩阵

内置角色（`init_data.py`）：

| 角色编码 | 角色名称 | 说明 |
|---|---|---|
| `admin` | 管理员 | 拥有全部权限；演示账号 `admin` 同时 `is_superuser=true` |
| `operator` | 运营人员 | 日常业务操作，可管理业务资源但不可删除，不可管理用户/角色/权限/供应商/模型写操作 |
| `viewer` | 只读用户 | **V2 新增**：仅可查看各模块（仅 `*:list` 类权限）；除 `/users/me` 等仅登录接口外，不可执行任何新增/修改/删除/发布/上传/测试/检索测试等需要权限控制的非 list 操作 |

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

### 5.6 种子数据同步要求

| 编号 | 需求 |
|---|---|
| SEED-01 | `init_data.py` 的 RBAC 初始化需升级为**幂等同步**：按 `code` 补齐缺失的权限码；已存在的权限码不修改、不删除、不重复创建。 |
| SEED-02 | 补齐内置角色 `admin`、`operator`、`viewer`（已存在则复用，不修改既有角色的名称/描述）。 |
| SEED-03 | 角色-权限关联同步规则（避免覆盖管理员手工调整）：① 本次**新建的内置角色**按 5.5 矩阵授予（`admin` 授予系统全部权限码，含既有通配权限码；`operator`/`viewer` 按矩阵授予）；② 本次**新插入的权限码**按 5.5 矩阵授予已存在的内置角色（`admin` 获得全部新增权限码）；③ 对执行前已存在的权限码，其既有角色-权限关联保持原样（不新增、不删除，管理员手工增删的授权不会被恢复或清除）。 |
| SEED-04 | 既有通配权限码（`agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*`）保留，继续参与权限匹配。 |
| SEED-05 | 重复执行 `python init_data.py` 不报错、不产生重复数据；在无人工删除种子权限/角色等外部改动的情况下，第二次及以后执行新增权限数/新增角色数/新增关联数均为 0；输出同步摘要。 |
| SEED-06 | 不新增数据库表、不修改现有表字段，无需 Alembic 迁移（如实现中确需迁移，须单独说明并提供升级脚本）。 |
| SEED-07 | 改造 `seed_auth` 开头的 `if await _count(db, User): return` 早退守卫：已有数据库（已有用户）执行 `init_data.py` 时也必须执行 RBAC 权限/角色/关联同步；演示账号 `admin` 仅在用户表中不存在时创建。 |

### 5.7 错误码约定

见 3.4 节错误码总表。补充说明：

- **401 实现注意**：`src/utils/jwt_utils.py` 的 `OAuth2PasswordBearer` 须设置 `auto_error=False`，否则缺少 `Authorization` 头时请求不会进入 `get_current_user`，而是直接返回 FastAPI 原生 HTTP 401（无统一 `code` 字段），违反 AUTH-05。
- 上述业务码均以 HTTP 200 返回统一响应体。

### 5.8 后端实现要求

1. **权限校验基础设施**（建议位于 `src/core/permissions.py` 或 `src/core/deps.py`）：
   - 提供权限码匹配函数（精确 / `资源:*` 前缀 / `*` / 超管）。
   - 提供依赖工厂 `require_permission(code: str)`，内部依赖 `get_current_user`，校验失败抛 `BizException(code=403, message="无权限执行此操作")`。
   - 提取用户有效权限码的工具函数（供 `/users/me` 与权限依赖共用）。
2. **路由保护**：5.4.2 所列全部路由挂载对应权限依赖；公开接口白名单仅限 5.2 所列 4 个接口及仅登录的 `/users/me`。重构/加依赖时**保持现有路由声明顺序**：`/users/me` 必须在 `/users/{user_id}` 之前，`/users/search`、`/roles/search`、`/permissions/search` 必须在各自 `/{id}` 之前，避免路径被动态段捕获。
3. **`/users/me` 升级**：新增响应 Schema（如 `CurrentUserRead`，含 `id/username/email/is_active/is_superuser/roles/permissions`），保持 `UserRead` 兼容其他接口。`roles` 使用精简角色结构（如 `id/code/name/description`，不嵌套完整权限数组），`permissions` 去重并排序稳定。
4. **401 实现整改**：`oauth2_scheme` 设置 `auto_error=False`；`get_current_user` 对 token 为空/解析失败/用户不存在/用户禁用统一抛 `BizException(code=401, message="未登录或登录已过期")`。
5. **异常定义**：在 `src/core/exceptions.py` 中增加 401/403/10005 常量与统一消息，避免散落魔法数字。
6. **验证码错误码**：`src/modules/captcha/service.py` 中验证码内容错误改为 `BizException(code=10005, message="验证码错误")`；不存在/过期保持 `10001`。
7. **提权保护**（Q7 已确认纳入）：在 `user.service.assign_roles`、`role.service.assign_permissions`、`user.service.delete_user`、`role.service.delete_role` 中按 AUTHZ-08 校验，必要时传入 `current_user`。
8. **性能**：`get_current_user` 已通过 `lazy="selectin"` 加载角色与权限；单次请求最多产生固定的用户 + 角色 + 权限查询，本期不引入 Redis 权限缓存（可后续优化）。
9. **测试**：新增 `test/test_rbac.py`（pytest + pytest-asyncio），至少覆盖 AUTH/AUTHZ/SEED 的关键路径（见 5.10）。

### 5.9 前端实现要求

| 编号 | 需求 |
|---|---|
| FE-01 | 登录成功后（真实 API 模式）调用 `GET /api/v1/users/me` 获取用户、角色与权限，并缓存到前端权限上下文/Store；Mock 模式下返回全量权限或 `is_superuser=true` 以保持现有页面可用（Mock 下不演示 403，见 Q9）。 |
| FE-01a | **刷新/水合**：页面刷新或直接打开受保护路由时，若本地有 token 但权限上下文为空，必须先重新拉取 `/users/me`；拉取完成前渲染加载态（不渲染菜单/页面内容、不因权限为空闪 403）；拉取遇 401 则清登录态跳登录页，其他失败展示可重试的错误提示。 |
| FE-02 | 提供统一的权限判断能力（如 `hasPermission(code)` / `usePermission()`），规则与后端一致：`is_superuser`、`*`、`资源:*` 前缀、精确匹配。 |
| FE-03 | 侧边栏菜单按权限过滤：业务菜单按对应 `xxx:list` 过滤；`/models/providers` 按 `provider:list` 过滤，父菜单「模型管理」在 `model:list` 或 `provider:list` 任一满足时显示；「系统设置」下用户/角色/权限菜单分别按 `user:list`/`role:list`/`permission:list` 过滤，其余本期仅需登录的项（api-keys/audit/alerts/settings）保持显示；仅当分组下所有子项均不可见时隐藏该分组。工作台、个人信息、个人设置、对话日志、数据统计仅需登录（对话日志、数据统计暂无后端接口，不做 `xxx:list` 过滤）。 |
| FE-04 | 路由级守卫：直接访问无权限路由时展示 403 无权限页面（不渲染页面内容）；各 create/edit 子路由按 5.9.1 校验对应操作权限。 |
| FE-05 | 按钮级控制：创建/编辑/删除/发布/上传/测试等操作按钮按对应权限显示或禁用（见 5.9.1 映射）；前端控制仅为体验优化，安全边界以后端校验为准。 |
| FE-06 | `apiClient` 统一处理响应体业务码：`401` → 清除 token 与用户缓存并跳转 `/login`；`403` → 抛出可识别的无权限错误，由页面提示「无权限执行此操作」或跳转 403 页。 |
| FE-07 | 退出登录或登录失效时清空权限缓存；切换账号后不残留上一账号权限。 |
| FE-08 | 管理员在角色页调整权限后，被调整用户刷新页面（重新拉取 `/users/me`）即可看到新菜单/按钮。 |

#### 5.9.1 前端页面路由 ↔ 权限映射

| 页面路由 | 进入所需权限 | 页面内受控操作（权限码） |
|---|---|---|
| `/login` | 公开（无需登录与权限） | — |
| `/` 工作台、`/profile`、`/settings` | 仅登录（工作台数据当前仅 Mock，真实模式下 `/dashboard/*` 接口尚未实现，仅 `VITE_USE_MOCK=true` 下可用） | — |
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
| `/knowledge/:id/test` | `knowledge:retrieve` 且 `knowledge:list`（页面需读取知识库详情） | 执行检索测试 `knowledge:retrieve`（后端 `POST /knowledge-bases/{kb_id}/retrieval-test` 仅校验 `knowledge:retrieve`） |
| `/tools`、`/tools/:id` | `tool:list` | 新建 `tool:create`；编辑/启停 `tool:update`；测试 `tool:test`；删除 `tool:delete` |
| `/tools/create` | `tool:create` | — |
| `/conversations`、`/conversations/:id`、`/analytics`、`/analytics/costs`、`/analytics/evaluation` | 仅登录（本期后端无接口，暂不控权，后续接口落地时补权限码；仅 `VITE_USE_MOCK=true` 下可用） | — |
| `/system/users` | `user:list` | 创建 `user:create`；分配角色 `user:assign`；删除 `user:delete` |
| `/system/roles` | `role:list` | 创建 `role:create`；编辑 `role:update`；分配权限 `role:assign`；删除 `role:delete` |
| `/system/permissions` | `permission:list` | 创建 `permission:create`；编辑 `permission:update`；删除 `permission:delete` |
| `/system/api-keys`、`/system/audit`、`/system/alerts`、`/system/settings` | 仅登录（本期前端 Mock 页面，无后端接口，暂不控权；仅 `VITE_USE_MOCK=true` 下可用） | — |

### 5.10 验收标准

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
9. 参数化测试遍历 5.4.2 全部路由：无权限用户访问每个受保护路由均返回 `code=403`，授予对应权限后访问成功；公开白名单 4 个接口匿名可访问；`/users/me` 匿名返回 401、已登录返回 200。
10. `GET /api/v1/users/me` 对超级管理员返回 `is_superuser=true`、全部权限码；对普通用户返回精简角色列表（不含嵌套权限数组）及其权限码并集（去重排序）。

**种子数据**

11. 以 V1 现有数据库快照（已有用户、12 个权限码、无 `viewer` 角色）执行 `python init_data.py`：不报错、不重复创建演示用户，补齐全部新权限码与 `viewer` 角色；按 SEED-03 规则为新权限码补齐内置角色关联；管理员此前手工移除的既有角色-权限关联不被恢复；再次执行无新增数据。
12. 使用 `viewer` 角色的测试账号（由测试创建并分配 `viewer` 角色）登录：`*:list` 类接口成功，除 `/users/me` 等仅登录接口外，所有需要权限控制的非 list 接口（create/update/delete/upload/publish、Agent 启停、供应商/工具测试、检索测试）返回 `code=403`；`operator` 账号按矩阵内操作成功，删除类与用户/角色/权限/供应商/模型写操作返回 `code=403`。

**前端**

13. 无权限用户登录后：侧边栏不显示无权访问的菜单；手动输入无权限路由显示 403 页面；页面内无权操作按钮不可见或禁用。
14. 页面调用接口收到业务 `code=401` 时自动清除登录态并跳转登录页；收到 `code=403` 时有明确的无权限提示。
15. 管理员调整某用户角色权限后，该用户刷新页面，菜单/按钮权限同步变化。
16. Mock 模式（`VITE_USE_MOCK=true`）下现有页面功能不受影响。
17. 已登录用户刷新浏览器或直接打开受保护路由：先显示加载态并重新拉取 `/users/me`，不闪 403；拉取成功后按权限渲染菜单/路由；若 token 已失效（401）则清除登录态并跳转 `/login`。
18. 提权保护（Q7 已确认）：非超管用户调用 `PUT /users/{id}/roles` 分配 `admin` 角色、调用 `PUT /roles/{id}/permissions` 修改 `admin` 角色权限、删除当前登录用户自己，均返回 `code=403`；删除内置角色 `admin` 被拒绝。

### 5.11 影响面与兼容性

- **既有数据**：不删表、不删权限码；`init_data.py` 幂等补齐（移除既有早退守卫）。
- **既有接口**：返回结构与路由不变，仅新增鉴权依赖与 `/users/me` 响应字段扩展（新增字段向后兼容）；验证码错误业务码由 `10002` 调整为 `10005`（Q10 已确认）；现有前端页面在 `admin` 登录下功能不变。
- **现有测试**：`test/` 下原有测试不依赖接口鉴权，原则上不受影响；如新增测试夹具需避免污染 `chenguang.db`。
- **文档更新**：实现完成后同步更新 `docs/PROJECT_SPEC.md` 或注明以本文档为准；`CLAUDE.md` / `AGENTS.md` 如涉及鉴权约定需同步。

---

## 六、接口规范

### 6.1 通用响应格式

```json
{
  "code": 200,
  "message": "success",
  "data": { ... }
}
```

**分页响应**：

```json
{
  "code": 200,
  "message": "success",
  "data": {
    "items": [ ... ],
    "total": 100,
    "page": 1,
    "page_size": 20
  }
}
```

**注意**：前端 `apiClient` 会自动提取 `response.data`，所以后端返回 `{"code": 200, "message": "success", "data": {...}}` 即可，前端拿到的就是 `data` 部分。

**旧版前端接口类型**（`app/src/services/types/common.ts`；`ApiResponse` 为历史定义、当前无引用；`PaginatedResponse` 由 `api/conversation.ts`、`mock/conversation.ts`、`mock/system.ts` 沿用；`api/analytics.ts`、`api/dashboard.ts` 沿用 `types/` 下旧领域类型）：

```typescript
interface ApiResponse<T> {
  code: 0
  message: 'success'
  data: T
}

interface PaginatedResponse<T> {
  code: 0
  message: 'success'
  data: {
    items: T[]
    total: number
    page: number
    pageSize: number
    totalPages: number
  }
}
```

### 6.2 业务异常与错误码

- 统一通过 `BizException(code, message)` 抛出，`register_exception_handlers` 转为 HTTP 200 + 错误码响应体。
- 错误码清单见 3.4；认证/授权相关要求见 5.7。
- 前端 `apiClient` 必须按响应体 `code` 处理 401/403（FE-06）。

### 6.3 认证头与 Token

- 受保护接口请求头：`Authorization: Bearer <token>`
- Token 获取：`POST /api/v1/auth/login`
- Token 有效期：30 分钟（HS256）
- 前端存储：`tokenStorage`（localStorage），退出/401 时清除
- 当前用户能力接口：`GET /api/v1/users/me`（V2 升级后返回 `is_superuser`、精简 `roles`、`permissions`）

### 6.4 接口清单

- 全量接口（方法、路径、所需权限）见 **5.4.2 路由-权限映射表**。
- 公开接口白名单见 5.2。
- 各模块请求/响应 Schema 由后端 `schema.py` 定义，前端镜像类型位于 `app/src/services/api/*.ts`（后端已落地模块字段统一 snake_case；`api/conversation.ts`、`api/analytics.ts`、`api/dashboard.ts` 等尚无后端接口的模块仍沿用 `types/` 旧类型，见 6.1/7.3）。

### 6.5 前端 API 客户端约定

- `apiClient` 自动注入 Bearer token、自动拼接 GET query params、自动解包 `data`。
- 业务码 `code !== 200` 抛错（现状 `code === 0` 亦按成功处理，兼容旧 Mock 约定）；V2 要求：`code=401` 清登录态跳 `/login`，`code=403` 抛出可识别无权限错误并提示「无权限执行此操作」或跳转 403 页。

---

## 七、数据模型

### 7.1 总体关系

```
users ──M:N──> roles ──M:N──> permissions
model_providers 1 ──> 0..* models
models 0..1 <── 0..* agents (model_id 可空，删除模型时置空；现状待实现，见 4.2)
prompts 1 ──* prompt_versions
knowledge_bases 1 ──* documents 1 ──* segments
agents 1 ──* agent_versions
（逻辑引用：Agent 配置引用 Prompt / 知识库 / 工具）
```

### 7.2 后端数据表清单

所有业务实体表继承 `BaseModel`（`id` 自增主键、`created_at`、`updated_at`）；`user_roles`、`role_permissions` 为复合主键关联表，不适用 `id`/时间戳约定。V2 RBAC 不新增表、不改字段。

**RBAC 表**

| 表名 | 模型类 | 关键字段 |
|---|---|---|
| `users` | `User` | username(唯一), email(唯一), hashed_password, is_active, is_superuser, last_login, roles(M:N, selectin) |
| `roles` | `Role` | code(唯一), name, description, permissions(M:N, selectin) |
| `permissions` | `Permission` | code(唯一), name, description |
| `user_roles` | 关联表 | user_id, role_id（复合主键） |
| `role_permissions` | 关联表 | role_id, permission_id（复合主键） |

**业务表**

| 表名 | 模型类 | 关键字段 |
|---|---|---|
| `model_providers` | `ModelProvider` | name, type, status, endpoint, api_key, description |
| `models` | `LLMModel` | name, model_id, provider_id(FK), capabilities, context_length, status, input_price, output_price, currency, is_default, description |
| `prompts` | `Prompt` | name, description, category, tags(JSON), content, variables(JSON), version, status, created_by |
| `prompt_versions` | `PromptVersion` | prompt_id(FK), version, content, changelog, is_current, published_by, published_at |
| `knowledge_bases` | `KnowledgeBase` | name, description, status, document_count, segment_count, embedding_model, chunk_method, chunk_size, chunk_overlap, retrieval_strategy, top_k, similarity_threshold, created_by |
| `documents` | `Document` | knowledge_base_id(FK), file_name, file_type, file_size, minio_path, status, segment_count, word_count, error_message, uploaded_by, processed_at |
| `segments` | `Segment` | knowledge_base_id(FK), document_id(FK), position, content, word_count, token_count, hit_count |
| `tools` | `Tool` | name(唯一), description, type, status, config(JSON), function_definition(JSON), call_count_7d, success_rate, avg_latency, created_by |
| `agents` | `Agent` | name, description, type, status, model_id(FK, 可空；删除模型时置空，现状待实现), config(JSON), success_rate, call_count_7d, version, created_by |
| `agent_versions` | `AgentVersion` | agent_id(FK), version, config(JSON), changelog, is_current, published_by, published_at |

### 7.3 前端类型定义

前端类型分为两类：

**（1）新 API 类型**（`app/src/services/api/*.ts`，snake_case，镜像后端 Schema，业务页面统一使用）：

- **Agent**：`AgentRead`（id, name, description, type, status, model_id, config, success_rate, call_count_7d, version, created_by, created_at, updated_at）；`AgentVersionRead`（id, agent_id, version, config, changelog, is_current, published_by, published_at）；`config` 为 JSON，后端 Schema 为五段结构（`model / prompt / rag / tools / advanced`，每段可选），前端表单/种子当前使用扁平键，属待对齐缺口（见 4.6）。
- **Model / Provider**：`ModelRead`（id, name, model_id, provider_id, provider_name, capabilities[], context_length, status, input_price, output_price, currency, is_default, description）；`ProviderRead`（id, name, type, status, endpoint, description, model_count；后端不返回 `api_key`，当前前端 `api/model.ts` 仍声明该字段，待按 `provider-plan.md` Task 4 移除）。
- **Prompt**：`PromptRead`（id, name, description, category, tags, content, variables, version, status, created_by）；`PromptVariableSchema`（name, type, description, default_value, required）；`PromptVersionRead`（id, prompt_id, version, content, changelog, is_current, published_by, published_at）。
- **KnowledgeBase / Document / Segment**：`KnowledgeBaseRead`（id, name, description, status, document_count, segment_count, embedding_model, chunk_method, chunk_size, chunk_overlap, retrieval_strategy, top_k, similarity_threshold, created_by 等）；`DocumentRead`（id, knowledge_base_id, file_name, file_type, file_size, minio_path, status, segment_count, word_count, error_message, uploaded_by, processed_at 等）；`SegmentRead`（id, knowledge_base_id, document_id, position, content, word_count, token_count, hit_count, created_at, updated_at）。
- **Tool**：`ToolRead`（id, name, description, type, status, config, function_definition, call_count_7d, success_rate, avg_latency, created_by）；`testTool` 返回内联结果类型 `{ success, output, error, latency_ms }`（对应后端 `ToolTestResponse`）。

**（2）旧 Mock / 历史类型**（`app/src/services/types/`，camelCase，仍被 `api/analytics.ts`、`api/conversation.ts`、`api/dashboard.ts`、`mock/analytics.ts`、`mock/conversation.ts`、`mock/dashboard.ts`、`mock/system.ts` 及 Dashboard、system/Users、system/Roles 等部分页面引用）：

- 包含 Agent、Model（modelCount）、ModelProvider、Prompt（usageCount、variables 中 defaultValue）、Segment（keywords）、ToolDetail（HttpApiConfig / CustomFunctionConfig）以及 Conversation/TurnTrace、AnalyticsOverview/DailyStats/CostAnalysis/Evaluation、DashboardStats/Alert、User/Role/Permission/ApiKey/AuditLog/AlertRule/SystemSettings 等结构（详见 `app/src/services/types/` 与各 Mock 服务）。
- 新接口字段以 snake_case 为准，历史 Mock 类型字段不得混入新 API 类型描述。

### 7.4 前后端字段对齐

- 业务页面（Agent/Prompt/Knowledge/Tool 创建、详情、版本管理等）不再引用旧 `@/services/types/` 类型，改用各模块 API 服务导出的类型。
- 字段名统一 snake_case（`model_id`、`call_count_7d`、`success_rate`、`avg_latency` 等）。
- 已发现的对齐缺口：Prompt/Agent 回滚请求体后端需 `version_id`（int），前端当前发送 `version`（string）；Agent `config` 后端为五段结构、前端表单使用扁平键（详见 4.3、4.6 现状说明）。

---

## 八、开发约定与规范

### 8.1 后端开发规范

**新增业务模块的标准步骤**：

1. 在 `src/modules/` 下创建模块目录
2. 创建 `model.py`（继承 `BaseModel`）
3. 创建 `schema.py`（Pydantic: XxxCreate, XxxUpdate, XxxRead）
4. 创建 `repository.py`（继承 `BaseRepository[Model]`，定义 `SEARCH_FIELDS`）
5. 创建 `service.py`（注入 Repository，实现业务逻辑）
6. 创建 `api.py`（定义路由，通过 `Depends` 注入 Service；按 V2 挂载 `require_permission`）
7. 在 `src/main.py` 中注册路由：`app.include_router(router, prefix="/api/v1")`
8. 在 `alembic/env.py` 中导入新模型
9. 执行 `alembic revision --autogenerate -m "xxx"` + `alembic upgrade head`

**代码风格**：PEP 8 / PEP 257，类型提示（Pydantic v2、SQLAlchemy 2.0 类型化），`Depends` 注入，自定义异常 `BizException`。

### 8.2 前端开发规范

**新增页面的标准步骤**：

1. 在 `app/src/pages/<module>/` 下创建页面组件
2. 在 `index.ts` 中导出
3. 在 `App.tsx` 中添加路由（按 5.9.1 接入权限守卫）
4. 在 `DashboardLayout.tsx` 中添加导航菜单项（按 FE-03 做权限过滤）

**新增服务接口的标准步骤**：

1. 在 `services/types/<module>.ts` 或 `services/api/<module>.ts` 中定义类型
2. 在 `services/mock/<module>.ts` 中实现 Mock 版本
3. 在 `services/api/<module>.ts` 中实现 API 版本
4. 在 `services/<module>.ts` 中做 Mock/API 切换导出

**文件命名**：

- 页面文件：按模块内角色命名（如 `pages/agent/List.tsx`、`Create.tsx`、`Detail.tsx`，通过 `index.ts` 导出），导出组件使用 PascalCase（如 `AgentList`），单文件一组件
- 服务文件：camelCase（`agent.ts`）
- 类型文件：camelCase（`agent.ts`）
- 服务文件导出单例；API 类型镜像后端 Pydantic Schema

**路径别名**：`@/` 映射到 `app/src/`

**TS 严格模式**：`strict`、`noUnusedLocals`、`noUnusedParameters` 为 true；ESLint 扁平配置（`js.configs.recommended`、`tseslint.configs.recommended`、`react-hooks`、`react-refresh`）。

### 8.3 产物审核、提交与推送流程（项目级通用）

**触发命令**：`/rongchuang-review-commit-push`（定义于 `.claude/commands/rongchuang-review-commit-push.md`；审查子智能体定义于 `.claude/agents/ai-review-agent.md` 与 `.claude/agents/my-review-agent.md`）。收到该命令后按顺序执行三步，缺一不可：

1. **双智能体并行审核**：所有生成的产物（代码、文档、配置等）必须先审核，两个子智能体并行执行：
   - `AI-Review-Agent`：以第三方视角独立审查产物的正确性、完整性与项目规范符合度；
   - `My-Review-Agent`：以作者视角自查产物的逻辑、边界情况与遗漏。
   - 两者均给出明确结论（通过 / 不通过 + 问题清单）；任一不通过则修复并重新审核，直至全部通过。
2. **本地 git 提交**：审核通过后提交本次全部产物；**commit 消息必须由用户指定**，不得自行拟定；提交前检查 `git status`，不提交敏感文件（`.env`、密钥等）；提交消息使用用户指定原文（可按用户要求追加规范署名）。
3. **推送到远程 GitHub 仓库**：本地提交后执行 `git push` 到远程 GitHub 仓库并确认推送成功（输出推送结果与远程分支信息）；失败时向用户报告原因。

提交规范：单行中文摘要（如「知识库文件上传完成」「rbac 模块基础功能完成」）；分支命名 `Feat_xxx`；PR 流程：Fork → 功能分支 → 提交 → 创建 PR。

---

## 九、环境搭建与部署

### 9.1 后端（本地免 Docker）

```bash
# 1. 创建 Python 环境
conda create -n chenguang python=3.13
conda activate chenguang

# 2. 安装依赖
pip install -r requirements.txt

# 3. 配置环境变量
cp .env.example .env
# 编辑 .env，填入应用/日志配置；本地默认 SQLite + fakeredis + 本地存储，无需额外服务

# 4. 初始化数据库与演示数据
python bootstrap_db.py        # 建库/迁移/损坏时备份重建
python init_data.py           # 幂等初始化演示数据与 RBAC 种子（admin / 123456）

# 5. 启动
uvicorn src.main:app --port 8080 --reload
```

**可选真实服务（Docker）**：

```bash
docker compose -f docker/docker-compose.yaml up -d   # MySQL / Redis / MinIO
```

### 9.2 前端

```bash
cd app
npm install
npm run dev    # 按 app/.env.local 配置运行（当前为 VITE_USE_MOCK=false，连接真实后端），访问 http://localhost:5173

# 显式使用 Mock 模式：
VITE_USE_MOCK=true npm run dev

# 显式连接真实后端（app/.env.local 当前已配置）：
VITE_USE_MOCK=false VITE_API_BASE=http://localhost:8080/api/v1 npm run dev
```

### 9.3 一键启动脚本

| 文件 | 说明 |
|---|---|
| `start.bat` | 一键启动前后端 + 数据库；必须保持 **GBK 编码 + CRLF 换行**，否则 CMD 解析错乱 |
| `bootstrap_db.py` | 建库/迁移/损坏时备份重建 |
| `init_data.py` | 演示数据与 RBAC 种子（幂等）；V2 改造后须支持已有数据库同步 |
| `wait_ready.py` | 启动就绪等待 |

### 9.4 健康检查

- 后端：`GET http://localhost:8080/health`（返回 `{"status":"ok"}`）
- 前端：浏览器访问 `http://localhost:5173`

### 9.5 测试

- 后端：pytest + pytest-asyncio，测试位于 `test/`；异步测试需 `@pytest.mark.asyncio` 装饰器（无全局 pytest 配置文件）。
- V2 新增 `test/test_rbac.py` 覆盖认证/授权/种子数据关键路径（见 5.8、5.10）。
- 前端：暂未配置测试运行器（Vitest/Jest 尚未引入）；提供 `npm run build`、`npm run lint` 作为校验手段。

---

## 十、关键依赖清单

### 后端（Python）

| 包 | 用途 |
|---|---|
| fastapi | Web 框架 |
| uvicorn | ASGI 服务器 |
| sqlalchemy | 异步 ORM |
| aiosqlite | SQLite 异步驱动（本地默认） |
| asyncmy | MySQL 异步驱动（可选） |
| alembic | 数据库迁移 |
| pydantic / pydantic-settings | 数据校验 / 配置管理 |
| minio | 对象存储后端（`STORAGE_BACKEND=minio` 时使用；本地默认用文件系统） |
| python-multipart | 表单/文件上传解析（知识库文档上传） |
| redis / fakeredis | Redis 客户端 / 本地内存实现 |
| PyJWT | JWT 编解码 |
| bcrypt | 密码加密 |
| captcha + pillow | 图片验证码生成 |
| loguru | 日志 |
| pytest / pytest-asyncio | 测试 |

### 前端（Node.js）

| 包 | 用途 |
|---|---|
| react / react-dom | UI 框架 |
| react-router-dom | 路由 |
| radix-ui | 无样式 UI 原语（Shadcn 底层） |
| tailwindcss | 原子 CSS |
| lucide-react | 图标库 |
| class-variance-authority + clsx + tailwind-merge | 样式工具 |
| vite | 构建工具 |
| typescript | 类型系统 |

---

## 十一、待实现与后续规划

### 11.1 本期（V2 RBAC）待实现事项

按 2026-12-18 代码现状盘点，V2 RBAC 需求尚未落地：

1. **后端权限基础设施**：新增权限匹配函数、`require_permission` 依赖、当前用户有效权限码提取（`src/core/permissions.py` 或 `src/core/deps.py`）。
2. **认证整改**：`OAuth2PasswordBearer` `auto_error=False`；`get_current_user` 统一抛 `BizException(401)`；验证码错误码改 `10005`。
3. **`/users/me` 升级**：`CurrentUserRead`（`is_superuser`、精简 `roles`、`permissions`）。
4. **全路由权限挂载**：用户/角色/权限/供应商/模型/Prompt/知识库/工具/Agent 全部路由按 5.4.2 挂载 `require_permission`，保持路由声明顺序。
5. **提权保护**：AUTHZ-08（4 条规则）。
6. **种子同步**：`init_data.py` 补齐权限码目录、`viewer` 角色、授权矩阵，幂等同步并移除/改造早退守卫。
7. **后端测试**：`test/test_rbac.py`。
8. **前端权限联动**：权限上下文/Store（登录后拉取 + 刷新水合）、`hasPermission`/`usePermission`、侧边栏过滤、路由守卫（403 页）、按钮级控制、`apiClient` 按 body.code 处理 401/403、退出/切换账号清缓存。

> 详细设计计划见 `docs/design/plans/rbac-plan.md` 及各业务模块计划书。

### 11.2 后续规划

- **智能助手**：规划中，待 4.10 列出的 6 项需求对齐。
- **工作台**：`/dashboard/*` 统计接口后端化与权限接入。
- **对话日志**：后端接口、数据表、权限码。
- **数据统计**：后端接口、数据表、权限码。
- **系统管理扩展**：API Key、审计日志、告警规则、系统配置的后端模块与权限接入。

### 11.3 前端待完善（V1 遗留 + V2 新增）

1. ~~API 客户端增强：添加 Authorization header（JWT token 注入）~~ ✅ 已完成
2. ~~登录页对接：调用真实 `/api/v1/auth/login`，存储 token~~ ✅ 已完成
3. ~~路由守卫：未登录重定向到 `/login`~~ ✅ 已完成
4. ~~错误处理：统一处理 401（token 过期）→ 跳转登录~~ ✅ 已完成（V2 要求扩展为按业务码处理，见 FE-06）
5. ~~用户管理页对接：`/system/users` 对接真实后端创建/查询/删除 + 分配角色 + 分页~~ ✅ 已完成（无更新用户接口）
6. ~~角色管理页对接：`/system/roles` 对接真实后端 CRUD + 分配权限 + 分页~~ ✅ 已完成
7. ~~权限管理页：`/system/permissions` 完整 CRUD + 分页 + 模块分类~~ ✅ 已完成
8. ~~业务模块页面对接：Agent/Prompt/Knowledge/Tool 的创建、详情、版本管理页面全部使用新 API 类型~~ ✅ 已完成（注：Agent/Prompt 回滚请求体字段 `version` 与后端 `version_id` 尚未对齐，真实模式回滚失败，待修复，见 4.3/4.6）
9. **表单校验**：集成 React Hook Form + Zod
10. **图表集成**：集成 Recharts 展示趋势图
11. **V2 权限联动**：权限上下文、菜单/路由/按钮级权限控制（见 5.9）

---

## 十二、风险与已知限制

| 风险/限制 | 说明 | 应对 |
|---|---|---|
| 业务鉴权返回 HTTP 200 | 沿用现有 `BizException` 约定，HTTP 状态码无法直接区分 401/403，第三方客户端/网关可能误判 | 前端按 body.code 处理；文档明确约定；后续如需可评估改为 HTTP 401/403 |
| Token 无法主动失效 | 本期不提供登出接口与黑名单，禁用用户会在每次请求查库时被拦截，但已签发 token 在 30 分钟内仍存在 | 依赖 `is_active` 实时校验；后续可加 Redis 黑名单/token 版本号 |
| 权限变更生效时机 | 后端实时生效，前端菜单需刷新/重新拉取 `/users/me` 才更新 | 验收标准已明确；后续可增加页面聚焦时刷新（当前仅支持手动刷新/重新拉取 `/users/me`） |
| 仅功能级权限 | 无数据级隔离（如同角色用户可互相删改业务资源） | 明确为非目标，后续按需扩展 |
| 既有通配权限与细粒度权限并存 | 权限列表可能出现 `agent:*` 与细粒度码共存 | 能力匹配语义明确，管理页面可展示说明 |
| 前端按钮控制非安全边界 | 隐藏按钮不能替代后端校验 | 后端所有受保护接口强制校验 |
| 本地 SQLite 外键默认未开启 | `ON DELETE CASCADE / SET NULL` 可能不生效；当前删除模型未显式置空关联 Agent 的 `model_id` | V2 实现时由 Service 显式将关联 `Agent.model_id` 置 NULL（或连接层开启 SQLite `PRAGMA foreign_keys=ON`）+ 测试覆盖关联清理行为（见 `model-plan.md` Task 2） |
| 设计色板双轨 | 设计系统色板与 `docs/ui/*.html` 原型色板不一致 | 实施前由设计确认统一规范或以现有原型为准 |

---

## 十三、待确认问题

> V2 审查记录（2026-12-17）：需求方确认文档通过，Q1–Q10 已形成决议（其中 Q6 决定暂不实现、需求细节待后续对齐）。

| 编号 | 问题 | 决定 | 状态 |
|---|---|---|---|
| Q1 | 是否新增 `viewer` 只读内置角色 | 新增（便于演示与验收 403 场景） | ✅ 已确认 |
| Q2 | `operator` 的默认权限范围（草案：业务模块可增改/发布，不可删除；系统模块只读） | 采用 5.5 矩阵（Prompt/知识库/工具/Agent 可增改/发布且可执行工具测试/检索测试，均不可删除；用户/角色/权限/供应商/模型只读） | ✅ 已确认 |
| Q3 | 超级管理员是否同时依赖 `is_superuser` 与 `admin` 角色 | `is_superuser=true` 直接放行；`admin` 角色含全部权限码 | ✅ 已确认 |
| Q4 | 401/403 是否保持 HTTP 200 + body.code | 保持现状 | ✅ 已确认 |
| Q5 | 权限映射细节：删除文档/分段归入 `knowledge:delete`；Agent 启停归入 `agent:update`；上传/重试为独立权限 `knowledge:upload`；检索测试为独立权限 `knowledge:retrieve`；工具测试为独立权限 `tool:test` | 采用 5.4 映射 | ✅ 已确认 |
| Q6 | 「智能助手」的定位、场景、与 Agent 模块关系 | 暂不实现，待后续对齐 | ⏸ 待需求方补充 |
| Q7 | 提权保护规则（AUTHZ-08）：非超管不可分配 `admin` 角色、不可修改 `admin` 角色权限、不可删除自己、不可删除内置 `admin` 角色 | 纳入本期 | ✅ 已确认 |
| Q8 | `viewer`/`operator` 默认拥有 `user:list`/`role:list`/`permission:list`，即能看到系统管理只读列表（现有 `operator` 种子如此延续） | 保留 | ✅ 已确认 |
| Q9 | Mock 模式下权限返回策略 | Mock 默认 `is_superuser=true`/全量权限，不演示 403 | ✅ 已确认 |
| Q10 | 验证码错误业务码由 `10002` 调整为 `10005`（消除与「用户不存在」撞码） | 调整 | ✅ 已确认 |

**智能助手后续需对齐事项**：见 4.10（定位与目标用户、场景与能力边界、与 Agent 模块关系、入口与交互形态、数据与权限、对模型/知识库/工具依赖与验收标准）。

---

## 十四、审查记录

### 14.1 V2 编写人自审（2026-12-17）

**审查方式**：初稿完成后，由独立审查子代理对照代码逐项复核（全部后端路由、权限种子、JWT/验证码实现、前端认证与 API 客户端），编写人再逐条核实并修订。

**发现与处理记录**：

> 说明：下表条目中的章节编号沿用 V2 原文；对应本版为：V2 §一 → 本版 §二；V2 §一 关键结论第 4 条 → 5.4.1 / 5.10 #11；V2 §3.4.2 → 5.4.2；V2 §3.5 → 5.5；V2 §3.6 → 5.6；V2 §3.7 → 5.7；V2 §3.8 → 5.8；V2 §3.9 → 5.9；V2 §3.9.1 → 5.9.1；V2 §3.10 → 5.10；V2 §3.11 → 5.11。

| 序号 | 级别 | 发现的问题 | 处理结果 |
|---|---|---|---|
| 1 | 高 | 缺 token 时 `OAuth2PasswordBearer` 默认 `auto_error=True` 返回 FastAPI 原生 HTTP 401，不走统一 `BizException(401)` | 修订 AUTH-05、3.7、3.8：要求 `auto_error=False` 并由 `get_current_user` 统一抛 401；验收 #3 同步 |
| 2 | 高 | 验证码错误当前返回 `10002`，与「用户不存在 10002」撞码 | 新增错误码 `10005` 表示验证码错误；修订 AUTH-02、3.7、3.8、验收 #2，并列入 Q10 |
| 3 | 高 | 3.9.1 前端路由表遗漏 `/agents/create` 等 create/edit 子路由 | 补全全部真实前端路由及进入权限（含编辑页需同时具备 `x:update` 与 `x:list`） |
| 4 | 高 | SEED-01/03 自相矛盾：既称不覆盖手工调整、又按矩阵补齐缺失项 | 重写 SEED-03 为「新建角色全量授权 + 新插入权限码按矩阵授权 + 既有角色关联原样保留」 |
| 5 | 中 | `viewer` 定义与矩阵矛盾（只读却授予 `knowledge:retrieve`） | 从 viewer 矩阵移除 `knowledge:retrieve`，保持仅 `*:list`；验收 #12 明确非 list 接口含检索测试均 403 |
| 6 | 中 | 菜单过滤逻辑矛盾（系统设置仍有仅登录项；`/models/providers` 仅 `provider:list` 无入口） | 修订 FE-03：模型菜单按 `model:list` 或 `provider:list` 显示；分组仅在全子项不可见时隐藏 |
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

### 14.2 需求方审查

- **审查时间**：2026-12-17
- **审查结论**：☑ 通过　☐ 修改后通过　☐ 不通过
- **审查意见**：需求方确认文档通过；Q1–Q10 按当前草案决定执行。

### 14.3 V3 整合记录

- **整合日期**：2026-12-18
- **整合方式**：以 V1 为骨架保留架构、模块、数据模型与开发约定；以 V2 第三章为 RBAC 需求主体原文继承；更新交付状态与本地化基础设施描述；合并变更记录与设计文档索引。
- **冲突裁决**：验证码错误码采用 `10005`；交付状态按代码现状更正；本地环境以 SQLite + fakeredis + 本地存储为准；V1 中已完成的待办标记保留并补充 V2 新待办。
- **相对 V2 原文的澄清性修订**：SEED-03 ③ 限定为「对执行前已存在的权限码」的既有角色-权限关联；SEED-05 补充「无人工删除种子权限/角色等外部改动」前提，避免与 SEED-01 补齐逻辑冲突；FE-03 明确对话日志/数据统计菜单仅需登录；验收 #12 限定非 list 接口范围并注明 `viewer` 测试账号来源；AUTHZ-08 注明禁止自删对超管同样生效。
- **按代码事实的修正**：`API_BASE` 代码默认值为 `http://localhost:8080/api`；页面调用示例为 `getAgents({ page, page_size })`；Prompt 变量字段为 `default_value`；旧 Mock 类型与新 API 类型分列（7.3）；仅 `VITE_USE_MOCK=true` 时可用 Mock 页面；「删除模型置空 Agent.model_id」与 SQLite 外键标注为现状待实现；补充 `lazy="selectin"` 适用范围、`code=0` 兼容约定、`minio`/`python-multipart` 依赖；补充各业务模块占位实现现状（供应商连接测试、知识库检索测试/异步处理、工具测试、Agent 启停）及 `api_key` 只写不读、Agent `config` 五段结构说明。
- **第四轮复审修正**：补充 Agent/Prompt 回滚请求体 `version` 与后端 `version_id` 不一致的现状说明（4.3/4.6/7.4/11.3/16）；验证码一次性消费现状（AUTH-02/3.2.5）；`/models/:id/test` 失败原因与 token 键不一致（4.2）；旧版类型沿用范围精确化（`ApiResponse` 无引用，`PaginatedResponse` 由 conversation/system 相关文件沿用；7.3 补全旧 Mock 服务引用）；4.5 工具 `status` 另含 `error`；3.3.4 `knowledge*` 历史数据说明；4.0 注修正为主语准确的「4.1–4.6 各模块表」并去掉 3.2.2 通配码简写；14.3 登记本清单；历史变更记录中不存在的 `知识库后端开发流程.md` 加注说明。
- **第五轮复审修正**：4.4 补充分段列表 `document_id` 参数未接收的现状说明，并在 16 变更记录相应行加注；16「所有页面不再引用旧类型」限定为业务页面并注明现状；11.3 #5 用户管理页改为「创建/查询/删除」；`知识库后端开发流程.md` 替代指引改为 `docs/design/plans/knowledge-plan.md`；14.3 澄清清单补记 SEED-03 ③ 限定语；3.2.2 供应商权限映射统一为「细粒度，见 5.4.2」；6.4 注明旧类型模块例外。

---

## 十五、设计文档索引

### 15.1 前端详细设计文档（`app/docs/`）

| 文件 | 内容 |
|---|---|
| `00-架构总览.md` | 系统架构、路由、技术栈、数据服务层设计、开发约定 |
| `01-工作台.md` | Dashboard 数据大盘设计 |
| `02-Agent管理.md` | Agent 全生命周期管理设计 |
| `03-模型管理.md` | 模型和供应商管理设计 |
| `04-Prompt管理.md` | Prompt 工程化管理设计 |
| `05-知识库管理.md` | RAG 知识库全流程设计 |
| `06-工具管理.md` | 工具注册和编排设计 |
| `07-对话日志.md` | 对话记录和链路追踪设计 |
| `08-数据统计.md` | 用量、费用、效果评估设计 |
| `09-系统管理.md` | 用户、角色、安全、审计设计 |
| `10-API接口规范.md` | 完整接口定义、Mock 层设计、切换方案 |

### 15.2 模块设计计划书（`docs/design/plans/`）

| 计划书 | 模块 | 状态 |
|---|---|---|
| `rbac-plan.md` | RBAC（认证 + 授权） | V2 本期实施 |
| `provider-plan.md` | 模型供应商 | V2 本期权限接入 |
| `model-plan.md` | 模型管理 | V2 本期权限接入 |
| `prompt-plan.md` | Prompt 管理 | V2 本期权限接入 |
| `knowledge-plan.md` | 知识库 | V2 本期权限接入 |
| `tool-plan.md` | 工具管理 | V2 本期权限接入 |
| `agent-plan.md` | Agent 管理 | V2 本期权限接入 |
| `assistant-plan.md` | 智能助手 | 规划中 |
| `conversation-plan.md` | 对话日志 | 现状 / 后续规划 |
| `analytics-plan.md` | 数据统计 | 现状 / 后续规划 |

### 15.3 UI 与设计系统

- 静态原型：`docs/ui/v1_dashboard.html` ~ `v9_system.html`
- 设计系统：`docs/design/ui/ChenguangAgentDesign.md`

---

## 十六、变更记录

### 2026-12-18 — V3 全量整合版

- 新增 `docs/prd/PROJECT_SPEC_V3.md`：整合 V1 项目说明书与 V2 增量需求，统一全量需求基线；继承 V2 RBAC 全部需求条目与验收标准；按代码现状更新交付状态；补充业务模块总览与数据表清单；合并 V1/V2 变更记录与设计文档索引。

### 2026-12-17 — V2 RBAC 需求说明书

- 新增 `docs/prd/PROJECT_SPEC_V2.md`：RBAC 模块（认证 + 授权）完整需求、权限码目录与路由映射、内置角色授权矩阵、种子数据幂等同步、前后端实现要求、18 条验收标准、Q1–Q10 待确认问题与自审/需求方审查记录；登记智能助手规划占位。

### 2026-03-20 — 业务模块页面全面对接新 API 类型

**涉及文件**：

| 文件 | 变更内容 |
|---|---|
| `app/src/pages/agent/Create.tsx` | 重写：支持创建/编辑模式，使用 snake_case 字段（`model_id`, `config.system_prompt` 等），加载已有 Agent 数据回填 |
| `app/src/pages/agent/Detail.tsx` | 重写：使用 `AgentRead` 类型，展示 `call_count_7d`/`success_rate`，内嵌版本历史列表 |
| `app/src/pages/agent/Versions.tsx` | 重写：调用真实 `getAgentVersions` + `rollbackAgent` API，支持回滚操作 |
| `app/src/pages/prompt/Create.tsx` | 重写：支持创建/编辑/发布，使用 `PromptVariableSchema` 类型，变量管理 + 预览 |
| `app/src/pages/prompt/Versions.tsx` | 重写：调用真实 `getPromptVersions` + `rollbackPrompt` API，点击版本查看内容 |
| `app/src/pages/knowledge/Create.tsx` | 重写：调用真实 `createKnowledgeBase` API，创建后跳转详情页 |
| `app/src/pages/tool/Create.tsx` | 重写：调用真实 `createTool` API，自动生成 `function_definition` |
| `app/src/pages/tool/Detail.tsx` | 重写：使用 `ToolRead` 类型，展示统计数据，支持 JSON 参数测试工具 |

**关键变化**：

- Agent/Prompt/Knowledge/Tool 业务页面不再引用旧 `@/services/types/` 目录下的类型，改用各模块 API 服务导出的类型（历史记录；当前 Dashboard、system/Users、system/Roles 等页面仍引用旧类型，见 7.3）
- 字段名全部改为 snake_case（`model_id`, `call_count_7d`, `success_rate`, `avg_latency` 等）
- 版本管理页面（Agent/Prompt）均支持真实回滚操作（历史记录；当前前端回滚请求体与后端不一致，见 4.3/4.6 现状说明）
- Tool Detail 支持 JSON 格式参数输入并调用 `testTool` API

### 2026-03-20（二）— 知识库管理完整功能（MinIO + 配置 + 分段预览）

**涉及文件**：

| 文件 | 变更内容 |
|---|---|
| `app/src/services/api/knowledge.ts` | 扩展类型：`KnowledgeBaseRead` 新增分段策略/检索策略字段；`DocumentRead` 新增 `minio_path`；新增 `KnowledgeBaseConfig`、`RetrievalTestResult` 类型；新增 `updateKnowledgeBaseConfig`、`retryDocument`、`getDocumentSegments`、`testRetrieval` 接口 |
| `app/src/services/mock/knowledge.ts` | 对应补充所有新接口的 Mock 实现 |
| `app/src/services/knowledge.ts` | 重新导出新类型和方法 |
| `app/src/pages/knowledge/Create.tsx` | 重写：左右两栏，左=基本信息+Embedding，右=分段策略+检索策略 |
| `app/src/pages/knowledge/Detail.tsx` | 重写：文档管理 Tab（表格+分页+Sheet 分段预览）、概览 Tab、配置 Tab（可编辑） |
| `app/src/pages/knowledge/Documents.tsx` | 重写：文档列表分页，"查看分段"打开 Sheet 抽屉，支持重试失败文档 |
| `app/src/pages/knowledge/Segments.tsx` | 重写：新增文档下拉过滤，支持 `document_id` 参数（历史记录；后端路由当前未接收 `document_id`，真实模式下过滤不生效，见 4.4 现状说明） |
| `app/src/pages/knowledge/Test.tsx` | 重写：左右两栏，调用真实 `testRetrieval` API |
| `app/docs/知识库后端开发流程.md` | 新增：后端完整开发流程文档（MinIO、异步分段处理、pgvector）（历史记录；该文件当前未随仓库提供，后端流程当前无独立文档，设计见 `docs/design/plans/knowledge-plan.md`） |

**新增 API 接口**：

| 接口 | 说明 |
|---|---|
| `PUT /knowledge-bases/{id}/config` | 更新分段策略/检索策略配置 |
| `POST /knowledge-bases/{kb_id}/documents/{doc_id}/retry` | 重试失败文档 |
| `GET /knowledge-bases/{kb_id}/documents/{doc_id}/segments` | 按文档查询分段 |
| `GET /knowledge-bases/{kb_id}/segments?document_id=` | 按文档过滤分段（历史记录；后端路由当前未接收 `document_id` 参数，见 4.4 现状说明） |
| `POST /knowledge-bases/{kb_id}/retrieval-test` | 检索测试 |

### 2026-03-19 — 前端对接真实后端（认证 + 系统管理）

**涉及文件**：

| 文件 | 变更内容 |
|---|---|
| `app/src/services/api/client.ts` | 重写：自动注入 JWT token、401 自动跳转登录、业务错误码处理 |
| `app/src/services/api/auth.ts` | 新增：对接 `/api/v1/captcha`、`/api/v1/auth/login` |
| `app/src/services/mock/auth.ts` | 新增：Mock 认证服务（前端自生成验证码） |
| `app/src/services/auth.ts` | 新增：Mock/API 切换入口 |
| `app/src/services/api/system.ts` | 重写：对接真实后端用户/角色/权限 CRUD 接口 |
| `app/src/services/system.ts` | 更新：导出真实后端类型 |
| `app/src/components/AuthGuard.tsx` | 新增：路由守卫，未登录跳转 `/login` |
| `app/src/App.tsx` | 更新：所有受保护路由包裹 `AuthGuard` |
| `app/src/pages/Login.tsx` | 重写：对接真实验证码图片 + 登录接口，Mock 模式兼容 |
| `app/src/pages/system/Users.tsx` | 重写：支持真实后端分页搜索、创建用户、分配角色 |
| `app/src/pages/system/Roles.tsx` | 重写：支持真实后端 CRUD、分配权限 |
| `app/src/layouts/DashboardLayout.tsx` | 更新：退出登录调用 `authService.logout()` |

**接口对应关系**：

| 功能 | 前端调用 | 后端接口 |
|------|---------|---------|
| 获取验证码 | `authService.getCaptcha()` | `GET /api/v1/captcha` |
| 用户登录 | `authService.login(...)` | `POST /api/v1/auth/login` |
| 用户列表（分页） | `apiSystemService.getUsers(...)` | `GET /api/v1/users/search` |
| 创建用户 | `apiSystemService.createUser(...)` | `POST /api/v1/users` |
| 删除用户 | `apiSystemService.deleteUser(id)` | `DELETE /api/v1/users/{id}` |
| 分配用户角色 | `apiSystemService.assignUserRoles(...)` | `PUT /api/v1/users/{id}/roles` |
| 角色列表 | `apiSystemService.getRoles()` | `GET /api/v1/roles/` |
| 创建角色 | `apiSystemService.createRole(...)` | `POST /api/v1/roles` |
| 更新角色 | `apiSystemService.updateRole(...)` | `PUT /api/v1/roles/{id}` |
| 删除角色 | `apiSystemService.deleteRole(id)` | `DELETE /api/v1/roles/{id}` |
| 分配角色权限 | `apiSystemService.assignRolePermissions(...)` | `PUT /api/v1/roles/{id}/permissions` |
| 权限列表 | `apiSystemService.getPermissions()` | `GET /api/v1/permissions/` |
| 创建权限 | `apiSystemService.createPermission(...)` | `POST /api/v1/permissions` |
| 更新权限 | `apiSystemService.updatePermission(...)` | `PUT /api/v1/permissions/{id}` |
| 删除权限 | `apiSystemService.deletePermission(id)` | `DELETE /api/v1/permissions/{id}` |

**切换到真实后端**：

```bash
cd app
VITE_USE_MOCK=false VITE_API_BASE=http://localhost:8080/api/v1 npm run dev
```

### 2026-03-19（二）— 用户/角色/权限分页 + 权限管理完整页面

**变更内容**：

| 文件 | 变更内容 |
|------|---------|
| `app/src/components/Pagination.tsx` | 新增：通用分页组件，支持省略号、页码跳转 |
| `app/src/pages/system/Users.tsx` | 重写：加入分页（PAGE_SIZE=10），搜索时自动重置页码 |
| `app/src/pages/system/Roles.tsx` | 重写：加入分页，支持关键词搜索，编辑/删除/分配权限 |
| `app/src/pages/system/Permissions.tsx` | 新增：权限完整 CRUD 页面，含分页、模块分类标签、创建/编辑/删除弹窗 |
| `app/src/pages/system/index.ts` | 更新：导出 `SystemPermissions` |
| `app/src/App.tsx` | 更新：注册 `/system/permissions` 路由 |
| `app/src/layouts/DashboardLayout.tsx` | 更新：侧边栏加入「权限管理」菜单项 |
| `app/src/services/mock/system.ts` | 更新：新增 `getRolesPaged`、`getPermissionsPaged`、`createPermission`、`updatePermission`、`deletePermission` |
| `app/src/services/mock/data/system.ts` | 更新：新增 25 条 `mockPermissions` 数据 |

**分页组件使用方式**：

```tsx
import Pagination from '@/components/Pagination'

<Pagination page={page} total={total} pageSize={10} onChange={setPage} />
```

**权限页面功能**：

- 列表展示：ID、模块标签（颜色区分）、权限编码（code 格式）、名称、描述
- 搜索：按编码/名称关键词过滤，搜索时自动回到第 1 页
- 创建：填写编码（格式建议 `模块:操作`）、名称、描述
- 编辑：可修改名称和描述（编码不可改）
- 删除：二次确认，提示影响范围
- 统计卡片：总权限数 + 当前页前 3 个模块的权限数

---

## 附录 A：V2 预计涉及文件清单（供实现阶段参考）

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
| `src/modules/user/service.py`、`src/modules/role/service.py` | 提权保护校验（Q7 已确认纳入） |
| `init_data.py` | 权限码目录补全、`viewer` 角色、默认授权矩阵、幂等同步逻辑；移除/改造早退守卫 |
| `test/test_rbac.py`（新增） | 认证/授权/种子数据测试 |

**前端**

| 文件/模块 | 预计变更 |
|---|---|
| `app/src/services/api/system.ts` | 扩展已有 `getCurrentUser()` 与 `BackendUser` 类型（增加 `is_superuser`、`roles`、`permissions`） |
| `app/src/services/api/auth.ts` / `app/src/services/auth.ts` | 登录后水合当前用户权限；导出权限获取 API |
| `app/src/services/mock/auth.ts` | Mock 模式返回全量权限/超管标识 |
| `app/src/contexts/AuthContext.tsx` 或等价模块（新增） | 启动/刷新水合、登录后加载并缓存用户与权限，提供 `hasPermission` |
| `app/src/components/AuthGuard.tsx`（扩展现有） / `PermissionGuard`（新增） | 路由/页面级权限校验、加载态与 403 页面 |
| `app/src/layouts/DashboardLayout.tsx` | 侧边栏菜单按权限过滤 |
| 各业务页面 | create/edit 路由守卫、操作按钮按权限显示/禁用 |
| `app/src/services/api/client.ts` | 处理响应体业务码 401/403，统一跳转/提示 |
| `app/src/App.tsx` | 路由接入权限守卫（含 create/edit 子路由） |
