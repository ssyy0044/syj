# 辰光 Agent 平台 — 数据库设计报告

| 项目 | 内容 |
|---|---|
| 文档版本 | V1.0 |
| 编写日期 | 2026-12-18 |
| 需求依据 | `docs/prd/PROJECT_SPEC_V3.md`、`docs/design/plans/*.md` |
| 设计工具 | `.agents/skills/diagram-design/`（ER 图）、`database-schema-designer`（全局技能，表结构设计规范） |
| 关系型数据库 | MySQL 8.0+（生产/上线） / SQLite（开发期，免 Docker） |
| NoSQL 数据库 | Redis（验证码、会话/缓存等） |
| 交付目录 | `docs/design/db/` |

## 交付物清单

| 文件 | 说明 |
|---|---|
| `script.sql` | MySQL 8.0+ 建库/建表脚本（15 张表、约束、索引、外键、表注释） |
| `init_data.sql` | MySQL 初始化数据脚本（RBAC 种子 + 业务演示数据，幂等） |
| `script_sqlite.sql` | SQLite 开发期建表脚本（与 MySQL 表结构等价） |
| `init_data_sqlite.sql` | SQLite 开发期初始化数据脚本（幂等） |
| `DATABASE_DESIGN_REPORT.md` | 本报告（设计说明、表结构、索引、Redis 设计、脚本使用等） |
| `er_conceptual.html` / `er_conceptual.png` | 概念数据模型 ER 图（HTML 源 + 高清 PNG，4800×3000） |
| `er_physical.html` / `er_physical.png` | 物理数据模型 ER 图（HTML 源 + 高清 PNG，6840×3800） |

> 说明：`.png` 由 `.agents/skills/diagram-design/` 规范先产出居中自包含 HTML/SVG，再通过浏览器无头模式以 2 倍设备像素比渲染；图内内容水平居中（概念图左右边距完全对称，物理图偏差 < 0.2%：表格网格居中、仅标注底框略有不对称），并已通过 `self_check.py` 与 `verify_geometry.py` 检查。

---

## 一、设计概述

### 1.1 设计目标

1. **双存储引擎策略**：关系型数据库负责强一致、事务性核心业务数据；Redis 负责验证码等短生命周期、高并发非持久化数据。
2. **开发/生产一致**：开发期 SQLite（`sqlite+aiosqlite:///./chenguang.db`）与上线 MySQL 保持同一套逻辑模型、字段命名与约束语义；SQLAlchemy 2.0 类型化模型与 Alembic 迁移为代码侧基准。
3. **数据完整性优先**：主键、外键、唯一约束、CHECK 约束、非空约束在数据库层尽量显式声明；同时考虑 SQLite 外键默认关闭的现状，明确 Service 层补偿要求。
4. **面向访问模式设计索引**：围绕权限校验、列表分页搜索、版本列表、知识库分段查询、模型/Agent 统计等高频路径建立索引；避免过度索引。
5. **可演进的 JSON 字段**：Prompt 变量、工具配置、Agent 配置等结构灵活且无跨表强引用，采用 JSON 列存储，避免过早拆表；后续需要检索时再演进为子表/索引。

### 1.2 设计范围

- **本期核心范围（15 张表）**：
  - RBAC 5 张：`users`、`roles`、`permissions`、`user_roles`、`role_permissions`
  - 业务 10 张：`model_providers`、`models`、`prompts`、`prompt_versions`、`knowledge_bases`、`documents`、`segments`、`tools`、`agents`、`agent_versions`
- **本期不落库（仅规划候选）**：对话日志（`conversations`、`conversation_turns`）、数据统计（`daily_metrics`、`evaluation_tasks`）、智能助手。规划草案见附录 B，不包含在 `script.sql` 中。
- **非关系型存储（Redis）**：验证码 `captcha:{uuid}`（当前已使用），以及后续可扩展的令牌黑名单、会话缓存、分布式锁、限流计数等键设计，见 2.3 节。
- **对象存储**：知识库文档文件本体存储于本地文件系统（开发默认）或 MinIO（可选），数据库仅通过 `documents.minio_path` 保存对象路径/键，不保存文件二进制。

### 1.3 设计原则

| 原则 | 落地方式 |
|---|---|
| 范式化（3NF） | 主数据（用户/角色/权限/供应商/模型/Prompt/知识库/文档/分段/工具/Agent）独立建表；关联关系用关联表（`user_roles`、`role_permissions`）表达；除 `knowledge_bases.document_count/segment_count`、`segments.knowledge_base_id` 等明确标注的冗余计数/冗余外键外，无传递依赖 |
| 主键策略 | 自增 `BIGINT AUTO_INCREMENT`（SQLite 为 `INTEGER PRIMARY KEY AUTOINCREMENT`）；表体积与分布式需求未到 UUID 阶段 |
| 审计字段 | 所有实体表继承 `BaseModel` 的 `id`、`created_at`、`updated_at`；关联表 `user_roles`、`role_permissions` 按现有 ORM 设计仅保留复合主键 |
| 金额/比率类型 | 模型价格使用 `DECIMAL(10,6)`，成功率使用 `DECIMAL(5,2)`，避免浮点误差；相似度阈值按需求保留 `FLOAT` |
| 关系删除策略 | 子表依赖父表：`CASCADE`；可空引用：`SET NULL`（`agents.model_id → models.id`）；详见 5.3 节 |
| 逻辑引用不建外键 | Agent 配置中的 `prompt/rag/tools` 引用保存在 `agents.config` JSON 中，属于逻辑引用，不建立数据库外键（与设计计划书一致） |
| 命名规范 | 表名、字段名统一 snake_case；索引 `idx_表_字段`、唯一索引 `uk_表_字段`、外键 `fk_表_字段`、检查约束 `chk_表_字段` |
| 幂等脚本 | 建表 `IF NOT EXISTS`；数据初始化 `INSERT IGNORE`（MySQL）/`INSERT OR IGNORE`（SQLite），可重复执行 |

---

## 二、数据库选型与部署架构

### 2.1 关系型数据库：MySQL（生产） / SQLite（开发）

| 项目 | MySQL 8.0+（生产） | SQLite（开发期） |
|---|---|---|
| 连接串 | `mysql+asyncmy://user:pwd@host:3306/chenguang`（上线前需改造 `config.py` 支持切换） | `sqlite+aiosqlite:///./chenguang.db`（当前默认） |
| 存储引擎/字符集 | InnoDB，`utf8mb4` / `utf8mb4_unicode_ci` | — |
| 大整数主键 | `BIGINT AUTO_INCREMENT` | `INTEGER PRIMARY KEY AUTOINCREMENT` |
| 布尔 | `TINYINT(1)` | `BOOLEAN`（0/1） |
| JSON | `JSON`（原生校验与规范化） | `JSON`（列类型名 `JSON` 在 SQLite 中亲和性为 NUMERIC；对象/数组文本按 TEXT 值存储，脚本以 `json_valid()` CHECK 校验合法性） |
| 时间 | `DATETIME`，`DEFAULT CURRENT_TIMESTAMP`，`updated_at ON UPDATE CURRENT_TIMESTAMP` | `DATETIME`，默认 `CURRENT_TIMESTAMP`；`updated_at` 由 SQLAlchemy `onupdate=func.now()` 维护 |
| 外键约束 | InnoDB 强制生效 | 需 `PRAGMA foreign_keys = ON`（当前 `sqlite+aiosqlite` 默认未开启，见 9.2 节） |
| 自增/并发 | 原生并发事务 | 单写锁；开发期可接受 |
| 迁移 | Alembic（`alembic/env.py` 复用 `settings.DATABASE_URL`） | 同一套 Alembic 迁移；本地首次由 `init_data.py` 的 `create_all` 建立 |
| 备份/运维 | 定时逻辑备份 `mysqldump`/物理备份，binlog | 直接备份 `chenguang.db`（`bootstrap_db.py` 已具备损坏时备份重建能力） |

**选型说明**：

- V3 明确"默认本地 SQLite、上线切换 MySQL"；因此本设计以 MySQL 为第一目标产出 `script.sql`，同时提供等价的 `script_sqlite.sql`，避免开发期与上线后的结构漂移。
- 需要特别注意的 MySQL/SQLite 差异：
  - 排序规则：MySQL 默认 `utf8mb4_unicode_ci` 对大小写不敏感；SQLite `=` 默认区分大小写，用户名/邮箱查重如依赖大小写不敏感，需在应用层统一 `lower()` 或在 SQLite 使用 `COLLATE NOCASE`（本设计暂按现有代码行为，保持原样）。
  - `CHECK` 约束：MySQL 8.0.16+ 与 SQLite 均强制执行；更早版本的 MySQL 会忽略，部署时需确认版本 ≥ 8.0.16。
  - JSON 查询：MySQL 支持 `->>`/JSON 函数与生成列索引；SQLite 支持 `json_extract()`；本期业务不对 JSON 内部字段做数据库级筛选。
  - 长度约束：MySQL 严格模式会校验 `VARCHAR(n)` 长度，SQLite 不强制长度；建议在 Pydantic Schema 中按列长度补齐 `max_length`，避免同一超长值在 SQLite 通过、MySQL 报错。
  - JSON 合法性：MySQL `JSON` 列原生拒绝非法 JSON；SQLite 需依赖本设计在 `script_sqlite.sql` 中为 JSON 列补充的 `json_valid()` CHECK 约束（`chk_prompts_tags_json` 等）。

### 2.2 当前 MySQL 表清单（15 张）

| # | 表名 | 模型类 | 所属模块 | 说明 |
|---|---|---|---|---|
| 1 | `users` | `User` | RBAC | 用户 |
| 2 | `roles` | `Role` | RBAC | 角色 |
| 3 | `permissions` | `Permission` | RBAC | 权限码 |
| 4 | `user_roles` | 关联表 | RBAC | 用户-角色 M:N |
| 5 | `role_permissions` | 关联表 | RBAC | 角色-权限 M:N |
| 6 | `model_providers` | `ModelProvider` | 模型 | 模型供应商 |
| 7 | `models` | `LLMModel` | 模型 | 大语言模型 |
| 8 | `prompts` | `Prompt` | Prompt | Prompt 模板 |
| 9 | `prompt_versions` | `PromptVersion` | Prompt | Prompt 版本快照 |
| 10 | `knowledge_bases` | `KnowledgeBase` | 知识库 | 知识库 |
| 11 | `documents` | `Document` | 知识库 | 知识库文档 |
| 12 | `segments` | `Segment` | 知识库 | 文档分段 |
| 13 | `tools` | `Tool` | 工具 | 工具注册 |
| 14 | `agents` | `Agent` | Agent | Agent 定义 |
| 15 | `agent_versions` | `AgentVersion` | Agent | Agent 版本快照 |

### 2.3 NoSQL 数据库：Redis 设计

**定位**：Redis 保存短生命周期、非强一致、可丢失后重建的数据；**核心业务数据一律不落 Redis**。当前本地开发用 `fakeredis`（内存实现，接口一致；进程重启即清空），上线切换真实 Redis。

**键命名规范**：

```
chenguang:{module}:{biz}:{id}     # 统一业务前缀（规划键均采用）
captcha:{uuid}                    # 现有代码已使用的验证码键，保持兼容（一期不改键名）
```

**键设计总表**：

| 键模式 | 数据类型 | TTL | 写入方 / 读取方 | 用途与说明 | 状态 |
|---|---|---|---|---|---|
| `captcha:{uuid}` | String | 300s（5 分钟） | `CaptchaService.create_captcha` 写入 / `verify_captcha` 读取 | 值为 4 位验证码文本；**一次性消费**：首次校验后无论成功/失败均删除（V3 AUTH-02 要求；当前代码仅成功后删除，待整改） | 现有（需按 V3 整改） |
| `chenguang:token:blacklist:{jti}` | String | 至 JWT 过期（≤ 30 分钟） | 登出/禁用接口写入 / 鉴权中间件读取 | 未来服务端登出/强制下线黑名单；V3 本期非目标，保留扩展位 | 规划 |
| `chenguang:rate:login:{ip}` | String（计数） / 或 ZSet | 60s | 登录接口 `INCR` + `EXPIRE` | 登录接口限流，防止暴力尝试验证码/密码 | 规划 |
| `chenguang:lock:agent:{agent_id}` | String（`SET NX PX`） | 10–30s | Agent 发布/回滚、启停操作 | 发布/回滚事务互斥锁，避免并发写入多个 `is_current=true` | 规划 |
| `chenguang:session:{session_key}` | Hash | 与对话会话一致（如 1h，滑动续期） | 对话模块 | 对话日志/智能助手会话上下文缓存；会话元数据最终落 `conversations` 表 | 规划（未来模块） |
| `chenguang:stat:agent:{date}:{agent_id}` | Hash / String | 2 天 | 统计任务 | 实时调用计数缓冲，定时落 `daily_metrics` | 规划（未来模块） |

**Redis 使用约束**：

1. 权限校验不使用 Redis 缓存：`get_current_user` 每次查库加载角色/权限（`lazy="selectin"`），确保管理员修改角色权限后即时生效（AUTHZ-06）；未来若引入缓存需提供主动失效机制。
2. 验证码键必须设置 TTL，且消费即删；当前代码使用 `random.choices`（非密码学安全随机数），仅用于一次性人机校验辅助，建议后续改用 `secrets.choice`，并继续替换/规避易混淆字符 `0/1/5`（当前替换为 `O/I/S`）。
3. Redis 客户端通过 `src/infra/redis_cache.py:get_redis_client` 依赖注入；生产环境切换真实 Redis 只需替换该客户端实现，键结构不变。
4. 不建议将大对象（如知识库分段正文、Prompt 正文）放入 Redis；必要时仅缓存 ID/计数等轻量数据。

---

## 三、概念数据模型

### 3.1 实体与聚合划分

| 聚合/领域 | 核心实体 | 说明 |
|---|---|---|
| RBAC 权限域 | `User`、`Role`、`Permission` | 用户与角色 M:N、角色与权限 M:N；权限码以 `资源:操作` 表示，支持 `资源:*` 通配 |
| 模型域 | `ModelProvider`、`LLMModel` | 供应商 1:N 模型；模型可被多个 Agent 引用（逻辑上 0..1 : N） |
| Prompt 域 | `Prompt`、`PromptVersion` | Prompt 1:N 版本快照；发布/回滚切换当前版本 |
| 知识库域 | `KnowledgeBase`、`Document`、`Segment` | 知识库 1:N 文档 1:N 分段；文档文件存对象存储 |
| 工具域 | `Tool` | 独立实体；被 Agent 通过 `config.tools` 逻辑引用 |
| Agent 域 | `Agent`、`AgentVersion` | Agent 1:N 版本快照；绑定模型（`model_id` 可空外键），逻辑引用 Prompt/知识库/工具 |

### 3.2 实体关系总览

```
User M:N Role M:N Permission                （经 user_roles / role_permissions）
ModelProvider 1:N LLMModel
LLMModel 0..1:N Agent                        （agents.model_id 可空，删除模型置 NULL）
Prompt 1:N PromptVersion
KnowledgeBase 1:N Document 1:N Segment
Agent 1:N AgentVersion
Agent ..> Prompt / KnowledgeBase / Tool       （逻辑引用，存于 agents.config JSON）
```

### 3.3 概念模型 ER 图

![辰光 Agent 平台概念数据模型 ER 图](er_conceptual.png)

*图 3-1 概念数据模型（实体-关系图，源文件：`er_conceptual.html`，高清 PNG：`er_conceptual.png`）*

> 图例：`#` 主键、`→` 外键、`M:N`/`1:N` 基数；虚线表示通过 `agents.config` JSON 逻辑引用的关系，**不是数据库外键**，删除 Prompt/知识库/工具时不级联删除 Agent，运行时需忽略缺失引用。

### 3.4 关系与基数说明

| 关系 | 左端 | 右端 | 实现方式 | 删除策略 |
|---|---|---|---|---|
| 用户-角色 | User (M) | Role (N) | `user_roles(user_id, role_id)` 复合主键 | 用户/角色删除均级联清理关联 |
| 角色-权限 | Role (M) | Permission (N) | `role_permissions(role_id, permission_id)` 复合主键 | 角色/权限删除均级联清理关联 |
| 供应商-模型 | ModelProvider (1) | LLMModel (N) | `models.provider_id` NOT NULL | 删除供应商级联删除其模型 |
| 模型-Agent | LLMModel (0..1) | Agent (N) | `agents.model_id` 可空 | 删除模型时置 NULL（不删除 Agent） |
| Prompt-版本 | Prompt (1) | PromptVersion (N) | `prompt_versions.prompt_id` | 删除 Prompt 级联删除版本 |
| 知识库-文档 | KnowledgeBase (1) | Document (N) | `documents.knowledge_base_id` | 删除知识库级联删除文档 |
| 文档-分段 | Document (1) | Segment (N) | `segments.document_id` | 删除文档级联删除分段 |
| 知识库-分段 | KnowledgeBase (1) | Segment (N) | `segments.knowledge_base_id`（冗余外键） | 删除知识库级联删除分段 |
| Agent-版本 | Agent (1) | AgentVersion (N) | `agent_versions.agent_id` | 删除 Agent 级联删除版本 |

---

## 四、逻辑模型与表结构设计

### 4.1 公共字段与约定

- **主键**：所有实体表 `id BIGINT NOT NULL AUTO_INCREMENT`（SQLite `INTEGER PRIMARY KEY AUTOINCREMENT`）。
- **时间戳**：所有实体表 `created_at`、`updated_at`；`created_at` 默认当前时间，MySQL `updated_at` 自动更新。
- **布尔**：MySQL `TINYINT(1)`，0/1；SQLite `BOOLEAN`；`CHECK (... IN (0,1))` 约束。
- **金额/比率**：`input_price/output_price DECIMAL(10,6)`（每 1K tokens 单价，带货币单位 `currency`）；`success_rate DECIMAL(5,2)`（0~100）。
- **创建者**：`created_by`、`uploaded_by`、`published_by` 为 `VARCHAR(100)`，保存**用户名**（与现有代码和响应 Schema 保持一致），不是数据库外键；用户改名/删除不会级联影响历史记录。
- **JSON 字段**：`prompts.tags`、`prompts.variables`、`tools.config`、`tools.function_definition`、`agents.config`、`agent_versions.config`。
- **状态字段**：使用 `VARCHAR` 存储约定取值（未使用 MySQL `ENUM`，便于后续扩展且 SQLite 兼容）；当前 Pydantic Schema 未对 `type/status/category` 等做枚举强校验，依赖 Service 写入约定值，后续可通过 Schema `Literal`/枚举或 CHECK 约束加强。

### 4.2 RBAC 表

#### 4.2.1 `users` 用户表

| 字段 | MySQL 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `username` | VARCHAR(50) | NOT NULL, UNIQUE(`uk_users_username`) | 用户名 |
| `email` | VARCHAR(100) | NOT NULL, UNIQUE(`uk_users_email`) | 邮箱 |
| `hashed_password` | VARCHAR(255) | NOT NULL | bcrypt 密码哈希 |
| `is_active` | TINYINT(1) | NOT NULL, DEFAULT 1, CHECK IN (0,1) | 禁用后所有请求统一 401 |
| `is_superuser` | TINYINT(1) | NOT NULL, DEFAULT 0, CHECK IN (0,1) | 超管全权限放行 |
| `last_login` | DATETIME | NULL | 登录成功时更新 |
| `created_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP | 创建时间 |
| `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP, ON UPDATE CURRENT_TIMESTAMP | 更新时间 |

**索引**：`uk_users_username(username)`、`uk_users_email(email)`（唯一约束自带索引）。  
**说明**：`get_current_user` 每次请求查库校验用户存在且 `is_active=1`；角色通过 `lazy="selectin"` 立即加载。

#### 4.2.2 `roles` 角色表

| 字段 | MySQL 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `code` | VARCHAR(100) | NOT NULL, UNIQUE(`uk_roles_code`) | 角色编码：`admin`/`operator`/`viewer` 或自定义 |
| `name` | VARCHAR(100) | NOT NULL | 角色名称 |
| `description` | VARCHAR(200) | NULL | 描述 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

#### 4.2.3 `permissions` 权限表

| 字段 | MySQL 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `code` | VARCHAR(100) | NOT NULL, UNIQUE(`uk_permissions_code`) | 权限编码：`资源:操作` 或 `资源:*`，如 `agent:create`、`agent:*` |
| `name` | VARCHAR(100) | NOT NULL | 权限名称 |
| `description` | VARCHAR(200) | NULL | 权限描述 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**权限匹配语义**（应用层实现，数据库只存编码）：精确匹配 / `资源:*` 前缀匹配 / `*` 全匹配 / `is_superuser=1` 放行。

#### 4.2.4 `user_roles` 用户-角色关联表

| 字段 | MySQL 类型 | 约束 | 说明 |
|---|---|---|---|
| `user_id` | BIGINT | PK, FK → `users.id` ON DELETE CASCADE ON UPDATE CASCADE | 用户 ID |
| `role_id` | BIGINT | PK, FK → `roles.id` ON DELETE CASCADE ON UPDATE CASCADE | 角色 ID |

**索引**：PK(`user_id`,`role_id`)、`idx_user_roles_role_id(role_id)`（反向查询角色下的用户）。  
**说明**：复合主键天然防重复；无独立 `id`/时间戳，符合现有 ORM 关联表定义。

#### 4.2.5 `role_permissions` 角色-权限关联表

| 字段 | MySQL 类型 | 约束 | 说明 |
|---|---|---|---|
| `role_id` | BIGINT | PK, FK → `roles.id` ON DELETE CASCADE ON UPDATE CASCADE | 角色 ID |
| `permission_id` | BIGINT | PK, FK → `permissions.id` ON DELETE CASCADE ON UPDATE CASCADE | 权限 ID |

**索引**：PK(`role_id`,`permission_id`)、`idx_role_permissions_permission_id(permission_id)`。  
**说明**：V3 明确本期不新增/修改 RBAC 表结构；本设计仅补充索引与外键命名，不改变字段语义。

### 4.3 模型域

#### 4.3.1 `model_providers` 模型供应商表

| 字段 | MySQL 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `name` | VARCHAR(100) | NOT NULL | 供应商名称（业务查重由 Service 负责） |
| `type` | VARCHAR(50) | NOT NULL | `openai`/`anthropic`/`aliyun`/`azure`/`local`/`custom` |
| `status` | VARCHAR(50) | NOT NULL, DEFAULT `'disconnected'` | `connected`/`disconnected`/`error` |
| `endpoint` | VARCHAR(500) | NOT NULL | API 端点地址 |
| `api_key` | TEXT | NULL | API 密钥；只写不读，不返回前端；当前为演示/明文存储，加密托管列为后续范围 |
| `description` | VARCHAR(500) | NULL | 描述 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引**：`idx_model_providers_type(type)`、`idx_model_providers_status(status)`（按类型/连接状态筛选）。  
**设计取舍**：`name` 未建唯一索引（计划书明确 V2 不做迁移，由 Service 查重）；上线前可评审是否加 `UNIQUE(name)`，防止并发重名。

#### 4.3.2 `models` 大语言模型表

| 字段 | MySQL 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `name` | VARCHAR(100) | NOT NULL | 显示名称 |
| `model_id` | VARCHAR(100) | NOT NULL, UNIQUE(`uk_models_model_id`) | 模型标识符（如 `gpt-4o`） |
| `provider_id` | BIGINT | NOT NULL, FK → `model_providers.id` ON DELETE CASCADE | 所属供应商 |
| `capabilities` | VARCHAR(500) | NULL | 能力标签，逗号分隔：`function_call,vision,streaming` |
| `context_length` | INT | NOT NULL, DEFAULT 4096, CHECK > 0 | 上下文窗口（tokens） |
| `status` | VARCHAR(50) | NOT NULL, DEFAULT `'available'` | `available`/`unavailable`/`rate_limited` |
| `input_price` | DECIMAL(10,6) | NOT NULL, DEFAULT 0, CHECK >= 0 | 输入价格（每 1K tokens） |
| `output_price` | DECIMAL(10,6) | NOT NULL, DEFAULT 0, CHECK >= 0 | 输出价格（每 1K tokens） |
| `currency` | VARCHAR(10) | NOT NULL, DEFAULT `'USD'` | 货币单位 |
| `is_default` | TINYINT(1) | NOT NULL, DEFAULT 0, CHECK IN (0,1) | 默认模型（全局至多一个，由 Service 保证） |
| `description` | TEXT | NULL | 模型描述 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引**：`uk_models_model_id(model_id)`、`idx_models_provider_id(provider_id)`、`idx_models_status(status)`、`idx_models_is_default(is_default)`。  
**关系**：删除供应商级联删除其模型；`agents.model_id` 引用本表主键，删除模型时置 NULL。  
**并发说明**：`is_default` 唯一性当前由 Service 层先取消旧默认再设置新默认保证；高并发下存在竞态。后续可选方案：事务 + 行锁、Redis 分布式锁（`lock:model:default`），或 MySQL 8.0 生成列唯一索引（仅对 `is_default=1` 生效的表达式索引需评估）。

### 4.4 Prompt 域

#### 4.4.1 `prompts` Prompt 模板表

| 字段 | MySQL 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `name` | VARCHAR(200) | NOT NULL | 名称 |
| `description` | VARCHAR(500) | NULL | 描述 |
| `category` | VARCHAR(50) | NOT NULL, DEFAULT `'general'` | 分类 |
| `tags` | JSON | NULL | 标签数组（JSON） |
| `content` | TEXT | NOT NULL | 正文内容 |
| `variables` | JSON | NULL | 变量定义数组（`name/type/description/default_value/required`） |
| `version` | VARCHAR(50) | NOT NULL, DEFAULT `'v0.1'` | 当前版本号 |
| `status` | VARCHAR(50) | NOT NULL, DEFAULT `'draft'` | `draft`/`published` |
| `created_by` | VARCHAR(100) | NULL | 创建者用户名 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引**：`idx_prompts_category(category)`、`idx_prompts_status(status)`、`idx_prompts_created_by(created_by)`（分类/状态筛选，创建者查询）。  
**说明**：`tags`、`variables` 为 JSON 列，不设子表；变量结构属于接口契约（`PromptVariableSchema`）。

#### 4.4.2 `prompt_versions` Prompt 版本表

| 字段 | MySQL 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `prompt_id` | BIGINT | NOT NULL, FK → `prompts.id` ON DELETE CASCADE | 所属 Prompt |
| `version` | VARCHAR(50) | NOT NULL | 版本号（如 `v1.0`） |
| `content` | TEXT | NOT NULL | 该版本内容快照 |
| `changelog` | VARCHAR(500) | NULL | 变更说明 |
| `is_current` | TINYINT(1) | NOT NULL, DEFAULT 0, CHECK IN (0,1) | 是否当前版本（同一 Prompt 至多一个 1） |
| `published_by` | VARCHAR(100) | NULL | 发布者用户名 |
| `published_at` | DATETIME | NULL | 发布时间 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引**：`idx_prompt_versions_prompt_current(prompt_id, is_current)`（最左前缀同时覆盖按 `prompt_id` 查询与外键索引要求；快速定位当前版本/版本列表）。  
**关系**：删除 Prompt 级联删除全部版本；版本列表默认按 `id` 倒序。  
**一致性**：`is_current` 唯一性由 Service 发布/回滚事务维护（建议同一事务内先 `clear_current` 再置新当前版本）。  
**关于版本号唯一约束**：未对 `(prompt_id, version)` 建唯一约束——现有 Service 按主表当前版本号 +1 生成新版本，回滚后再次发布会复用旧版本号（见 9.2），强加唯一约束会导致 500；后续若 Service 改为按历史最大版本号生成，再评估补充唯一约束。

### 4.5 知识库域

#### 4.5.1 `knowledge_bases` 知识库表

| 字段 | MySQL 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `name` | VARCHAR(200) | NOT NULL | 名称 |
| `description` | VARCHAR(500) | NULL | 描述 |
| `status` | VARCHAR(50) | NOT NULL, DEFAULT `'empty'` | `ready`/`indexing`/`error`/`empty` |
| `document_count` | INT | NOT NULL, DEFAULT 0, CHECK >= 0 | 文档数量（冗余计数） |
| `segment_count` | INT | NOT NULL, DEFAULT 0, CHECK >= 0 | 分段数量（冗余计数） |
| `embedding_model` | VARCHAR(100) | NOT NULL, DEFAULT `'text-embedding-ada-002'` | 向量化模型 |
| `chunk_method` | VARCHAR(20) | NOT NULL, DEFAULT `'fixed'` | `fixed`/`sentence`/`paragraph` |
| `chunk_size` | INT | NOT NULL, DEFAULT 500, CHECK 100~2000 | 分段大小（tokens） |
| `chunk_overlap` | INT | NOT NULL, DEFAULT 50, CHECK 0~500（与 `chunk_size` 独立校验） | 重叠大小（tokens） |
| `retrieval_strategy` | VARCHAR(20) | NOT NULL, DEFAULT `'hybrid'` | `vector`/`fulltext`/`hybrid` |
| `top_k` | INT | NOT NULL, DEFAULT 5, CHECK 1~20 | 返回结果数 |
| `similarity_threshold` | FLOAT | NOT NULL, DEFAULT 0.7, CHECK 0~1 | 相似度阈值 |
| `created_by` | VARCHAR(100) | NULL | 创建者用户名 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引**：`idx_knowledge_bases_status(status)`、`idx_knowledge_bases_created_by(created_by)`。  
**说明**：`document_count`/`segment_count` 为冗余统计字段，写入/删除路径同步维护；若出现计数漂移，可通过 `COUNT(*)` 重算修复。

#### 4.5.2 `documents` 文档表

| 字段 | MySQL 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `knowledge_base_id` | BIGINT | NOT NULL, FK → `knowledge_bases.id` ON DELETE CASCADE | 所属知识库 |
| `file_name` | VARCHAR(500) | NOT NULL | 文件名 |
| `file_type` | VARCHAR(50) | NOT NULL | 文件类型（`pdf`/`docx`/`md`/`txt`/`html`/`csv` 等） |
| `file_size` | VARCHAR(50) | NULL | 文件大小展示串（如 `4.2 KB`） |
| `minio_path` | VARCHAR(1000) | NULL | 对象存储路径/键（本地存储同样使用该字段） |
| `status` | VARCHAR(50) | NOT NULL, DEFAULT `'pending'` | `pending`/`processing`/`completed`/`failed` |
| `segment_count` | INT | NOT NULL, DEFAULT 0, CHECK >= 0 | 分段数量 |
| `word_count` | INT | NOT NULL, DEFAULT 0, CHECK >= 0 | 字数 |
| `error_message` | TEXT | NULL | 处理错误信息 |
| `uploaded_by` | VARCHAR(100) | NULL | 上传者用户名 |
| `processed_at` | DATETIME | NULL | 处理完成时间 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引**：`idx_documents_kb_status(knowledge_base_id, status)`（最左前缀覆盖按知识库分页/查询，并满足外键索引要求；不再单建 `idx_documents_knowledge_base_id` 以避免冗余）。  
**关系**：删除知识库级联删除文档；删除文档级联删除其分段。

#### 4.5.3 `segments` 文档分段表

| 字段 | MySQL 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `knowledge_base_id` | BIGINT | NOT NULL, FK → `knowledge_bases.id` ON DELETE CASCADE | 所属知识库（冗余，便于按库查询） |
| `document_id` | BIGINT | NOT NULL, FK → `documents.id` ON DELETE CASCADE | 所属文档 |
| `position` | INT | NOT NULL, CHECK > 0 | 文档内位置序号（从 1 开始） |
| `content` | TEXT | NOT NULL | 分段正文 |
| `word_count` | INT | NOT NULL, DEFAULT 0, CHECK >= 0 | 字数 |
| `token_count` | INT | NOT NULL, DEFAULT 0, CHECK >= 0 | Token 数 |
| `hit_count` | INT | NOT NULL, DEFAULT 0, CHECK >= 0 | 检索命中次数 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引**：`uk_segments_document_position(document_id, position)`（同一文档内位置唯一，最左前缀同时满足 `document_id` 外键索引要求）、`idx_segments_knowledge_base_id(knowledge_base_id)`。  
**说明**：当前向量检索为占位实现，未存储 embedding 向量；后续接入真实向量检索时可新增 `segment_embeddings` 表（`segment_id`, `embedding_model`, `vector`），并评估外部向量库（如 Milvus/pgvector）或 MySQL 9.0+ 原生 VECTOR 类型；MySQL 8.0 无原生向量类型（可用 VARBINARY/文本编码存储，需评估性能），避免改动 `segments` 主表。

### 4.6 工具域

#### 4.6.1 `tools` 工具表

| 字段 | MySQL 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `name` | VARCHAR(200) | NOT NULL, UNIQUE(`uk_tools_name`) | 工具名称（唯一） |
| `description` | TEXT | NULL | 工具描述 |
| `type` | VARCHAR(50) | NOT NULL | `builtin`/`http_api`/`custom_function` |
| `status` | VARCHAR(50) | NOT NULL, DEFAULT `'disabled'` | `enabled`/`disabled`/`error` |
| `config` | JSON | NULL | 工具配置（结构随类型而异） |
| `function_definition` | JSON | NULL | OpenAI Function Calling 定义（`name/description/parameters`） |
| `call_count_7d` | INT | NOT NULL, DEFAULT 0, CHECK >= 0 | 近 7 天调用次数 |
| `success_rate` | DECIMAL(5,2) | NOT NULL, DEFAULT 0, CHECK 0~100 | 成功率（%） |
| `avg_latency` | INT | NOT NULL, DEFAULT 0, CHECK >= 0 | 平均延迟（ms） |
| `created_by` | VARCHAR(100) | NULL | 创建者用户名 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引**：`uk_tools_name(name)`、`idx_tools_type(type)`、`idx_tools_status(status)`。  
**关系**：无跨表外键；Agent 通过 `agents.config.tools` 逻辑引用工具 ID/名称，删除工具不影响 Agent 配置，运行时忽略缺失工具。

### 4.7 Agent 域

#### 4.7.1 `agents` Agent 表

| 字段 | MySQL 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `name` | VARCHAR(200) | NOT NULL | 名称 |
| `description` | TEXT | NULL | 描述 |
| `type` | VARCHAR(50) | NOT NULL | `conversation`/`tool`/`analysis`/`creative`/`workflow` |
| `status` | VARCHAR(50) | NOT NULL, DEFAULT `'draft'` | `active`/`inactive`/`error`/`draft` |
| `model_id` | BIGINT | NULL, FK → `models.id` ON DELETE SET NULL | 关联模型（可空；删除模型时置 NULL） |
| `config` | JSON | NULL | Agent 完整配置（五段：`model`/`prompt`/`rag`/`tools`/`advanced`） |
| `success_rate` | DECIMAL(5,2) | NOT NULL, DEFAULT 0, CHECK 0~100 | 成功率（%） |
| `call_count_7d` | INT | NOT NULL, DEFAULT 0, CHECK >= 0 | 近 7 天调用次数 |
| `version` | VARCHAR(50) | NOT NULL, DEFAULT `'v0.1'` | 当前版本号 |
| `created_by` | VARCHAR(100) | NULL | 创建者用户名 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引**：`idx_agents_model_id(model_id)`、`idx_agents_type(type)`、`idx_agents_status(status)`。  
**关系**：模型删除时置 NULL（不删除 Agent）；Agent 与 Prompt/知识库/工具为 `config` JSON 内逻辑引用。

#### 4.7.2 `agent_versions` Agent 版本表

| 字段 | MySQL 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `agent_id` | BIGINT | NOT NULL, FK → `agents.id` ON DELETE CASCADE | 所属 Agent |
| `version` | VARCHAR(50) | NOT NULL | 版本号 |
| `config` | JSON | NULL | 该版本配置快照 |
| `changelog` | VARCHAR(500) | NULL | 变更说明 |
| `is_current` | TINYINT(1) | NOT NULL, DEFAULT 0, CHECK IN (0,1) | 是否当前版本（同一 Agent 至多一个 1） |
| `published_by` | VARCHAR(100) | NULL | 发布者用户名 |
| `published_at` | DATETIME | NULL | 发布时间 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引**：`idx_agent_versions_agent_current(agent_id, is_current)`（最左前缀同时覆盖按 `agent_id` 查询与外键索引要求；快速定位当前版本/版本列表）。  
**关系**：删除 Agent 级联删除版本；版本列表默认按 `id` 倒序；`is_current` 由 Service 发布/回滚流程维护。  
**关于版本号唯一约束**：与 `prompt_versions` 同理，现有 Service 回滚后再次发布会复用旧版本号，故本期不建 `(agent_id, version)` 唯一约束；若后续按历史最大版本号生成版本，再评估补充。

---

## 五、物理数据模型

### 5.1 物理模型 ER 图

![辰光 Agent 平台物理数据模型 ER 图](er_physical.png)

*图 5-1 物理数据模型（Database Schema，源文件：`er_physical.html`，高清 PNG：`er_physical.png`）*

> 图面说明：共 15 张表、146 个字段；表头标注 `TABLE` 与 `chenguang.<表名>`；行内 `PK`/`FK`/`UQ` 为约束标记，SQL 类型右对齐；表底 `INDEXES` 为节选索引；外键连线精确锚定到源/目标列行，并标注 `ON DELETE` 动作（`CASCADE`/`SET NULL`）；橙色高亮为聚合根 `agents` 及其关键外键 `agents.model_id → models.id`。

### 5.2 索引策略汇总

| 表 | 索引名 | 列 | 类型 | 用途 |
|---|---|---|---|---|
| `users` | `uk_users_username` | `username` | UNIQUE | 登录用户名查询、唯一性 |
| `users` | `uk_users_email` | `email` | UNIQUE | 邮箱唯一性 |
| `roles` | `uk_roles_code` | `code` | UNIQUE | 角色编码查询/唯一 |
| `permissions` | `uk_permissions_code` | `code` | UNIQUE | 权限码查询/唯一 |
| `user_roles` | `idx_user_roles_role_id` | `role_id` | INDEX | 按角色查用户；FK 索引 |
| `role_permissions` | `idx_role_permissions_permission_id` | `permission_id` | INDEX | 按权限查角色；FK 索引 |
| `model_providers` | `idx_model_providers_type` / `_status` | `type` / `status` | INDEX | 供应商类型/状态筛选 |
| `models` | `uk_models_model_id` | `model_id` | UNIQUE | 模型标识唯一 |
| `models` | `idx_models_provider_id` | `provider_id` | INDEX | 按供应商查模型；FK 索引 |
| `models` | `idx_models_status` / `idx_models_is_default` | `status` / `is_default` | INDEX | 状态筛选、默认模型查询 |
| `prompts` | `idx_prompts_category` / `_status` / `_created_by` | `category` / `status` / `created_by` | INDEX | 列表筛选、创建者查询 |
| `prompt_versions` | `idx_prompt_versions_prompt_current` | `prompt_id, is_current` | INDEX | 当前版本定位；最左前缀覆盖按 prompt_id 查询并满足 FK 索引 |
| `knowledge_bases` | `idx_knowledge_bases_status` / `_created_by` | `status` / `created_by` | INDEX | 状态筛选、创建者查询 |
| `documents` | `idx_documents_kb_status` | `knowledge_base_id, status` | INDEX | 按知识库分页/筛选状态；最左前缀覆盖按知识库查询并满足 FK 索引 |
| `segments` | `uk_segments_document_position` | `document_id, position` | UNIQUE | 文档内分段位置唯一；最左前缀覆盖按文档查询并满足 FK 索引 |
| `segments` | `idx_segments_knowledge_base_id` | `knowledge_base_id` | INDEX | 按知识库查分段；FK 索引 |
| `tools` | `uk_tools_name` | `name` | UNIQUE | 工具名唯一 |
| `tools` | `idx_tools_type` / `_status` | `type` / `status` | INDEX | 类型/状态筛选 |
| `agents` | `idx_agents_model_id` | `model_id` | INDEX | 按模型查 Agent；FK 索引 |
| `agents` | `idx_agents_type` / `_status` | `type` / `status` | INDEX | 类型/状态筛选 |
| `agent_versions` | `idx_agent_versions_agent_current` | `agent_id, is_current` | INDEX | 当前版本定位；最左前缀覆盖按 agent_id 查询并满足 FK 索引 |

> 设计说明：所有外键列均建立索引（MySQL InnoDB 也会为 FK 自动创建索引，但显式命名便于维护与核对）；`LIKE '%keyword%'` 模糊搜索无法使用普通 B-Tree 索引，列表规模增大后可评估全文索引/搜索服务，本期保持分页 + 关键词过滤。

### 5.3 外键与删除策略汇总

| 子表.列 | 父表.列 | ON DELETE | ON UPDATE | 说明 |
|---|---|---|---|---|
| `user_roles.user_id` | `users.id` | CASCADE | CASCADE | 删除用户清理关联 |
| `user_roles.role_id` | `roles.id` | CASCADE | CASCADE | 删除角色清理关联 |
| `role_permissions.role_id` | `roles.id` | CASCADE | CASCADE | 删除角色清理授权 |
| `role_permissions.permission_id` | `permissions.id` | CASCADE | CASCADE | 删除权限清理授权 |
| `models.provider_id` | `model_providers.id` | CASCADE | CASCADE | 删除供应商级联删除模型 |
| `prompt_versions.prompt_id` | `prompts.id` | CASCADE | CASCADE | 删除 Prompt 级联删除版本 |
| `documents.knowledge_base_id` | `knowledge_bases.id` | CASCADE | CASCADE | 删除知识库级联删除文档 |
| `segments.knowledge_base_id` | `knowledge_bases.id` | CASCADE | CASCADE | 删除知识库级联删除分段 |
| `segments.document_id` | `documents.id` | CASCADE | CASCADE | 删除文档级联删除分段 |
| `agents.model_id` | `models.id` | **SET NULL** | CASCADE | 删除模型不删除 Agent，仅置空引用 |
| `agent_versions.agent_id` | `agents.id` | CASCADE | CASCADE | 删除 Agent 级联删除版本 |

### 5.4 CHECK 约束汇总

| 表 | 约束名 | 规则 |
|---|---|---|
| `users` | `chk_users_is_active` / `chk_users_is_superuser` | 布尔值 IN (0,1) |
| `models` | `chk_models_context_length` / `chk_models_prices` / `chk_models_is_default` | `context_length > 0`；价格 ≥ 0；`is_default IN (0,1)` |
| `prompt_versions` | `chk_prompt_versions_is_current` | `is_current IN (0,1)` |
| `knowledge_bases` | `chk_knowledge_bases_counts` / `chk_knowledge_bases_chunk` / `chk_knowledge_bases_top_k` / `chk_knowledge_bases_threshold` | 计数 ≥ 0；`chunk_size` 100~2000、`chunk_overlap` 0~500（与现有 Pydantic Schema 范围一致）；`top_k` 1~20；阈值 0~1 |
| `documents` | `chk_documents_counts` | `segment_count >= 0`、`word_count >= 0` |
| `segments` | `chk_segments_position` / `chk_segments_counts` | `position > 0`；字数/Token/命中次数 ≥ 0 |
| `tools` | `chk_tools_success_rate` / `chk_tools_counters` | 成功率 0~100；调用次数/延迟 ≥ 0 |
| `agents` | `chk_agents_success_rate` / `chk_agents_call_count` | 成功率 0~100；调用次数 ≥ 0 |
| `agent_versions` | `chk_agent_versions_is_current` | `is_current IN (0,1)` |

> SQLite 脚本额外为 JSON 列提供 `json_valid()` 检查约束：`chk_prompts_tags_json`、`chk_prompts_variables_json`、`chk_tools_config_json`、`chk_tools_function_definition_json`、`chk_agents_config_json`、`chk_agent_versions_config_json`；MySQL 的 `JSON` 类型原生校验，无需重复添加。

### 5.5 容量与性能设计说明

1. **表规模预估（量级）**：`users`/`roles`/`permissions` 百级；`model_providers`/`models` 十到百级；`prompts`/`prompt_versions`、`tools`、`agents`/`agent_versions` 千级；`knowledge_bases` 百级、`documents` 万级、`segments` 十万~百万级（取决于文档量与分段策略）。
2. **分页**：所有列表接口走 `BaseRepository.get_page(offset, limit, keyword, search_fields)`；大表分页建议后续优化为基于 `id` 的游标分页（`WHERE id < last_id`），避免深分页 `OFFSET` 性能退化。
3. **冗余字段权衡**：
   - `knowledge_bases.document_count/segment_count` 避免列表页频繁 `COUNT(*)`；需在文档上传/删除/重试完成、分段增删时同步维护，事务内更新。
   - `segments.knowledge_base_id` 冗余外键便于按知识库直接查询/删除分段，代价是需保证与 `documents.knowledge_base_id` 一致（Service 写入时同时赋值，或后续以触发器/应用校验保证）。
4. **热字段统计**：`tools`、`agents` 的 `call_count_7d`/`success_rate`/`avg_latency` 目前为静态演示字段；后续接入调用日志/统计任务后，建议由离线聚合写入 `daily_metrics`（附录 B），主表仅保留快照/冗余值。
5. **JSON 与索引**：本期不对 JSON 字段建索引；后续如需按 Agent 绑定的 Prompt/知识库检索，可增加关联表或在 MySQL 8.0 上使用生成列 + 索引。
6. **向量检索**：当前 `segments` 未存向量；未来可单独建向量表并选型（外部向量库 / MySQL 9.0+ 原生 VECTOR 类型 / 专用向量索引；MySQL 8.0 无原生向量类型，可用 VARBINARY 或文本编码存储需评估性能），不影响现有分段结构。

---

## 六、初始化数据设计

### 6.1 演示账号

| 用户名 | 密码（明文） | bcrypt 哈希（写入脚本） | 角色 | `is_superuser` |
|---|---|---|---|---|
| `admin` | `123456` | `$2b$12$uiQ0g.wnvNxjs93BkSm9fOxDkMbP/qfF/GgGjsHFEDqavGzISs45G` | `admin` | 1 |

> 哈希由项目当前 `bcrypt`（12 rounds）生成，已验证 `bcrypt.checkpw("123456", hash) == True`；生产环境首次登录后应修改默认密码。

### 6.2 RBAC 种子数据

- **内置角色（3 个）**：`admin` 管理员、`operator` 运营人员、`viewer` 只读用户。
- **权限码（49 个）**：按 V3 §5.4.1 全量目录初始化，包含：
  - 用户 5、角色 5、权限 4、供应商 5、模型 4、Prompt 5、知识库 6、工具 5、Agent 5；
  - 既有通配权限 5 个：`agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*`。
- **默认授权矩阵**（与 V3 §5.5 一致）：
  - `admin`：全部 49 个权限码（含通配码）；
  - `operator`：22 个权限码——用户/角色/权限/供应商/模型仅 `*:list`；Prompt/知识库/工具/Agent 可 `list/create/update` 及各自发布/上传/测试类权限，**不可删除**，不可管理用户/角色/权限/供应商/模型写操作；
  - `viewer`：9 个 `*:list` 只读权限码。
- 关联数量：`role_permissions` 共 80 行（49 + 22 + 9）。完整权限码与角色矩阵见 **附录 A**。

> 与现状代码差异：当前 `init_data.py` 仅初始化 12 个权限码与 `admin/operator` 两个角色；V3 §5.6（SEED-01~07）要求升级为幂等同步并补齐 `viewer`、全量权限码与矩阵。本 SQL 初始化脚本按 V3 目标态设计；代码侧仍应按 SEED 要求改造 `init_data.py`，或在上线时使用本 SQL 作为种子基线。另：V3 备注既有 `role:assign` 名称可能保持「分配角色」，本设计按 V3 权限目录使用「分配角色权限」，以 `code` 为准，不影响权限匹配；V3 §5.4.1 中通配权限的名称记为「模块管理员」，而 `init_data.py` 既有种子名称为「Agent管理」「模型管理」等，按 SEED-01「既有权限码不修改名称」原则，本基线沿用现有名称。

### 6.3 业务演示数据

与 `init_data.py` 保持一致的演示数据（便于前后端联调；以下既有演示数据的语义细节原样沿用，未在 SQL 中擅自修改——文档 `word_count` 与分段字数和存在差异、Agent 2 的 `model_idx=8` 指向 DeepSeek Chat 而非注释中的 DeepSeek Coder、draft Prompt 也存在 `is_current=1` 的版本快照）：

| 表 | 行数 | 内容 |
|---|---|---|
| `model_providers` | 5 | OpenAI、Anthropic、阿里云通义千问、智谱AI、DeepSeek |
| `models` | 10 | GPT-4o（默认）、GPT-4o Mini、Claude 3.5 Sonnet/Haiku、Qwen-Max/Plus、GLM-4/Flash、DeepSeek Chat/Coder |
| `prompts` | 4 | 智能客服助手、代码审查专家、文案润色助手（published）；多语言翻译（draft） |
| `prompt_versions` | 4 | 每个 Prompt 一个 `v1.0` 当前版本 |
| `knowledge_bases` | 3 | 产品帮助中心、公司规章制度、技术知识库 |
| `documents` | 4 | 快速入门指南.md、常见问题FAQ.md、员工考勤制度.pdf、后端架构设计.md |
| `segments` | 8 | 每个文档 2 个分段（共 8 段） |
| `tools` | 4 | 天气查询、网络搜索、计算器、代码执行器 |
| `agents` | 4 | 智能客服助手、代码审查助手、营销文案生成器、数据分析助手 |
| `agent_versions` | 4 | 每个 Agent 一个当前版本快照 |

### 6.4 幂等与重复执行

- `init_data.sql` 使用 `INSERT IGNORE INTO`，`init_data_sqlite.sql` 使用 `INSERT OR IGNORE INTO`；配合显式主键，重复执行不会产生重复数据或报错。脚本头部已注明：**仅建议空库初始化使用**；已有库增量同步请按 V3 SEED-01~07 按 `code` 幂等逻辑执行，固定 ID 在已有库上可能错配。
- 已实测 SQLite：连续执行两次初始化脚本，各表行数保持 `users=1, roles=3, permissions=49, user_roles=1, role_permissions=80, model_providers=5, models=10, prompts=4, prompt_versions=4, knowledge_bases=3, documents=4, segments=8, tools=4, agents=4, agent_versions=4`。
- 生产 MySQL：因 `INSERT IGNORE` 会忽略唯一键冲突，建议仅在空库初始化执行；如需在已有库增量同步权限码，应改为按 `code` 的 `INSERT ... ON DUPLICATE KEY UPDATE` 逻辑（或使用升级后的 `init_data.py`），避免覆盖管理员手工调整的授权关系（SEED-03）。

---

## 七、数据安全与运维设计

### 7.1 敏感数据

| 数据 | 存储位置 | 当前处理 | 建议 |
|---|---|---|---|
| 用户密码 | `users.hashed_password` | bcrypt 哈希（不可逆） | 保持；禁止日志打印明文/哈希 |
| 验证码 | Redis `captcha:{uuid}` | 明文短期存储、TTL 5 分钟 | 确保一次性消费并设置 TTL；不得写入数据库 |
| 模型供应商 API Key | `model_providers.api_key` | 明文/演示存储，只写不读、读取接口不返回 | 上线前接入 KMS/字段加密（AES-GCM 等），密钥不入库；日志脱敏 |
| JWT | 客户端 localStorage | 无状态，不落库 | 30 分钟有效期；后续可加 Redis 黑名单实现登出/强制下线 |
| 知识库文档 | 本地 `storage/` 或 MinIO | 路径记录在 `documents.minio_path` | 访问控制、对象存储私有桶、上传 MIME/大小白名单校验 |

### 7.2 字符集、时区与连接

- 数据库/表统一 `utf8mb4` / `utf8mb4_unicode_ci`（支持中文、Emoji）；客户端连接需 `SET NAMES utf8mb4`。
- 时间字段使用 `DATETIME`（无时区）；应用层当前使用 `datetime.now()`（本地时间）。建议统一约定：开发/生产服务器时区为 Asia/Shanghai，或后续迁移为 UTC 存储 + 展示层转换；**至少保证应用与数据库时区一致**。
- 连接池：SQLAlchemy 异步引擎；MySQL 连接驱动 `asyncmy`（requirements 已包含）。生产需配置连接池大小、超时、`pool_pre_ping=True`。
- 慢查询：开启 MySQL 慢查询日志，关注 `segments`、`documents` 大表查询与深分页；必要时增加复合索引或归档。

### 7.3 事务与一致性

- 写入操作（创建知识库/文档/分段、Prompt/Agent 发布与回滚、角色授权变更）应在单个数据库事务中完成；`Service` 层通过 `AsyncSession` 提交/回滚。
- 发布/回滚：同一事务内完成 `clear_current` + 新版本 `is_current=1` + 主表 `version` 更新，避免出现多个当前版本或没有当前版本。
- 删除操作：MySQL 依赖外键级联；SQLite 需注意外键 PRAGMA（见 9.2）或由 Service 显式清理子表/关联表。
- 幂等同步种子：升级 `init_data.py` 时遵循 SEED-03，不覆盖管理员手工调整的既有权限关联。

### 7.4 迁移与版本管理

- 表结构变更统一通过 Alembic 生成迁移脚本（`alembic revision --autogenerate -m "..."`），迁移需可回滚（downgrade）。
- 本设计相对现状代码新增的约束（`UNIQUE(document_id, position)`、CHECK 约束、查询/外键索引）如果采纳，需要生成对应迁移并在测试环境验证存量数据兼容性。
- 初始化脚本 `script.sql` 用于新环境基线；已有环境通过 Alembic 升级，不要直接重跑整库脚本覆盖。

---

## 八、SQL 脚本说明与使用

### 8.1 文件与执行顺序

```bash
# MySQL 8.0+（生产/上线）
mysql -u root -p < docs/design/db/script.sql
mysql -u root -p chenguang < docs/design/db/init_data.sql

# SQLite（开发期，可选；当前项目默认由 SQLAlchemy create_all / Alembic 建库）
sqlite3 chenguang.db < docs/design/db/script_sqlite.sql
sqlite3 chenguang.db < docs/design/db/init_data_sqlite.sql
# 或使用 Python 执行（Windows 无 sqlite3 CLI 时）
python -c "import sqlite3,pathlib; c=sqlite3.connect('chenguang.db'); c.executescript(pathlib.Path('docs/design/db/script_sqlite.sql').read_text(encoding='utf-8')); c.executescript(pathlib.Path('docs/design/db/init_data_sqlite.sql').read_text(encoding='utf-8')); c.commit()"
```

### 8.2 脚本特性

- `script.sql`：MySQL 8.0+、InnoDB、utf8mb4；`CREATE DATABASE IF NOT EXISTS chenguang`；`CREATE TABLE IF NOT EXISTS`；含完整注释、索引、外键、CHECK；文末提供注释版 `DROP TABLE` 重建段。
- `init_data.sql`：MySQL；`SET NAMES utf8mb4` + `USE chenguang`；`INSERT IGNORE` 幂等；含 RBAC 种子与业务演示数据。
- `script_sqlite.sql` / `init_data_sqlite.sql`：SQLite 开发期等价脚本；已实际在 SQLite 上执行验证（表、约束、外键检查、幂等重复执行、bcrypt 密码校验、JSON 提取、`json_valid` 非法 JSON 拒绝、知识库分段范围 CHECK 均通过）。
- **验证状态说明**：当前执行环境未安装 MySQL 服务/客户端，`script.sql` / `init_data.sql` 依据 MySQL 8.0 语法编写并人工逐条核对（未在真实 MySQL 实例上执行）；建议在 CI 或部署环境用 `mysql --execute="SOURCE ..."` 回归一次。

### 8.3 与现有开发流程的衔接

- 当前 `bootstrap_db.py` 优先调用 `init_data.py`（ORM `create_all`）并用 Alembic `stamp head`；开发期继续使用该流程即可，`script_sqlite.sql` 可作为结构核对/独立初始化手段。
- 上线前将 `config.py:DATABASE_URL` 切换为 MySQL，执行 `script.sql` + `init_data.sql`（或 Alembic upgrade head + 升级后的种子脚本）。
- 如使用 `script_sqlite.sql` 初始化开发库，需在应用连接层启用 `PRAGMA foreign_keys=ON`（或继续依赖 Service 显式清理），否则 SQLite 的级联删除/置空不会触发。

---

## 九、与代码实现的对齐及演进建议

### 9.1 本设计相对现状代码/计划书的增强（上线基线层面）

设计计划书明确 V2 本期不做迁移，以下内容属于**数据库基线设计增强**，若采纳需通过 Alembic 迁移落地：

1. 新增 `CHECK` 约束：布尔字段（`is_active`/`is_superuser`/`is_default`/`is_current`）、计数（`document_count`/`segment_count`/`word_count`/`token_count`/`hit_count`/`call_count_7d`）、延迟（`avg_latency`）、上下文长度与价格（`context_length`、`input_price/output_price`）、知识库分段/检索参数范围（与现有 Schema 对齐）、阈值（`similarity_threshold`）、成功率 0~100、分段 `position > 0` 等；**字符串状态/类型字段未加数据库枚举约束**，仍由 Service 写入约定值 / 后续 Schema 校验负责；
2. 新增唯一约束 `UNIQUE(document_id, position)`（分段位置唯一）；**未新增** `UNIQUE(prompt_id, version)`、`UNIQUE(agent_id, version)`（现有发布/回滚/再发布流程可能复用旧版本号，强行加约束会导致 500，见 9.2）；
3. 新增查询/外键索引（如 `idx_models_status`、`idx_prompts_category/status`、`idx_documents_kb_status`、`idx_agents_type/status` 等）；并去除了被复合索引最左前缀覆盖的冗余单列索引（`idx_documents_knowledge_base_id`、`idx_segments_document_id`、`idx_prompt_versions_prompt_id`、`idx_agent_versions_agent_id`）；
4. 统一外键命名与 `ON UPDATE CASCADE`（当前 ORM 仅声明 `ON DELETE`，MySQL 默认 `ON UPDATE RESTRICT`；主键自增场景影响很小，可通过迁移统一）；
5. SQLite 脚本为 JSON 列新增 `json_valid()` CHECK 约束（MySQL 由 JSON 类型原生校验）。

### 9.2 需在实现阶段关注的已知缺口（来自 PRD/计划书）

| 缺口 | 影响 | 建议 |
|---|---|---|
| SQLite 默认未开启 `PRAGMA foreign_keys=ON` | `ON DELETE CASCADE/SET NULL` 在开发库不生效，删除模型/知识库/Prompt 等可能残留关联数据 | 连接层开启 PRAGMA（如 SQLAlchemy `event.listen(connect)` 执行）或 Service 显式清理；补测试覆盖 |
| 删除模型未显式置空 `agents.model_id` | 悬空引用（SQLite 外键关闭时更明显） | 按 `model-plan.md` Task 2 在 Service 中更新 `agents.model_id=NULL`；MySQL 下 SET NULL 自动生效 |
| Agent `config` 五段结构 vs 前端/种子扁平键 | 真实 API 创建/更新时配置键被 Schema 忽略而丢失 | 统一 `AgentConfigSchema` 五段结构，更新种子数据/前端表单或补充转换 |
| Prompt/Agent 回滚请求体 `version`（string）vs 后端 `version_id`（int） | 真实模式回滚 422 | 前后端对齐字段（建议统一 `version_id`，符合数据库版本快照 ID 语义） |
| `models.is_default` 无数据库唯一约束 | 并发创建/更新可能产生多个默认模型 | Service 事务 + 锁；或后续加唯一约束/Redis 分布式锁 |
| `model_providers.name` 无唯一索引 | 并发创建可能重名（当前 Service 查重） | 视业务要求增加唯一索引或保持 Service 校验 + 事务锁 |
| `init_data.py` 仅 12 个权限码、无 `viewer` | 不满足 V3 §5.6 种子同步要求 | 按 SEED-01~07 改造为幂等同步，或使用本报告初始化脚本作为基线 |
| 版本号重复风险（Prompt/Agent 发布→回滚→再发布） | 现有 Service 按主表当前版本 +1，回滚后再次发布会生成重复版本号（如 v1.0→v1.1→回滚 v1.0→再发布 v1.1）；因此基线未建 `(id, version)` 唯一约束 | 建议 Service 改为按版本历史最大版本号/独立序列递增，补测试后再评估增加唯一约束 |
| `models` 的 CHECK 严于现有 Pydantic Schema | `ModelCreate/ModelUpdate` 未限制 `context_length`、`input_price/output_price`，提交负数会触发 DB CHECK 返回 500 | 代码侧补齐 `context_length >= 1`、`input_price >= 0`、`output_price >= 0` 校验（与 DB CHECK 对齐），或上线前评估放宽约束 |
| `segments.position > 0` 约定 | 现有 `init_data.py` 从 1 开始编号；后续真实分段生成器必须同样从 1 开始，否则写入被 CHECK 拒绝 | 分段生成实现遵循 1-based position，并用 `UNIQUE(document_id, position)` 防重 |
| SQLite 与 MySQL 的 JSON/长度行为差异 | SQLite 不强制 VARCHAR 长度、`JSON` 亲和性为 NUMERIC；MySQL 严格模式校验长度且原生校验 JSON | 本设计已在 SQLite 脚本加 `json_valid()` CHECK；建议 Pydantic Schema 按列长度补 `max_length`；报告 2.1 已披露 |
| 供应商 `api_key` 明文存储 | 安全风险 | 上线前加密/KMS 托管，接口只写不读 |

---

## 十、设计检查清单

- [x] 每张表都有主键
- [x] 所有实体关系均有外键约束（逻辑引用除外并已标注）
- [x] 每条外键均定义 `ON DELETE` 策略
- [x] 所有外键列均有索引
- [x] 高频查询/筛选/排序列有索引（索引见 5.2）
- [x] 金额使用 `DECIMAL`，比率使用 `DECIMAL`，未使用 `FLOAT` 存金额
- [x] 必填字段 `NOT NULL`
- [x] 必要唯一约束（用户名、邮箱、角色/权限编码、模型标识、工具名、分段位置；版本号唯一因兼容性暂不强制，见 9.2）
- [x] 关键 `CHECK` 约束（布尔、计数、价格、阈值）
- [x] 实体表均含 `created_at`、`updated_at`
- [x] 建表/初始化脚本可重复执行（SQLite 已实测；MySQL 采用 `IF NOT EXISTS` + `INSERT IGNORE`）
- [x] 概念模型/物理模型 ER 图已生成 PNG + HTML 源并居中、高清展示
- [x] 规划候选表（对话日志/数据统计）已单列附录，不混入本期 DDL

---

## 附录 A：权限码目录与默认授权矩阵

| ID | 权限码 | 权限名称 | 所属资源 | 说明 | admin | operator | viewer |
|---:|---|---|---|---|:---:|:---:|:---:|
| 1 | `user:list` | 查看用户 | 用户 | 用户列表、搜索、详情、用户角色查询 | ✓ | ✓ | ✓ |
| 2 | `user:create` | 创建用户 | 用户 | 创建用户 | ✓ | — | — |
| 3 | `user:update` | 修改用户 | 用户 | 预留（当前无更新用户接口） | ✓ | — | — |
| 4 | `user:delete` | 删除用户 | 用户 | 删除用户 | ✓ | — | — |
| 5 | `user:assign` | 分配用户角色 | 用户 | 给用户分配角色 | ✓ | — | — |
| 6 | `role:list` | 查看角色 | 角色 | 角色列表、搜索、详情 | ✓ | ✓ | ✓ |
| 7 | `role:create` | 创建角色 | 角色 | 创建角色 | ✓ | — | — |
| 8 | `role:update` | 修改角色 | 角色 | 更新角色信息 | ✓ | — | — |
| 9 | `role:delete` | 删除角色 | 角色 | 删除角色 | ✓ | — | — |
| 10 | `role:assign` | 分配角色权限 | 角色 | 给角色分配权限 | ✓ | — | — |
| 11 | `permission:list` | 查看权限 | 权限 | 权限列表、搜索、详情 | ✓ | ✓ | ✓ |
| 12 | `permission:create` | 创建权限 | 权限 | 创建权限 | ✓ | — | — |
| 13 | `permission:update` | 修改权限 | 权限 | 更新权限 | ✓ | — | — |
| 14 | `permission:delete` | 删除权限 | 权限 | 删除权限 | ✓ | — | — |
| 15 | `provider:list` | 查看供应商 | 供应商 | 供应商列表、详情 | ✓ | ✓ | ✓ |
| 16 | `provider:create` | 创建供应商 | 供应商 | 创建供应商 | ✓ | — | — |
| 17 | `provider:update` | 修改供应商 | 供应商 | 更新供应商 | ✓ | — | — |
| 18 | `provider:delete` | 删除供应商 | 供应商 | 删除供应商 | ✓ | — | — |
| 19 | `provider:test` | 测试供应商连接 | 供应商 | 测试连接 | ✓ | — | — |
| 20 | `model:list` | 查看模型 | 模型 | 模型列表、详情 | ✓ | ✓ | ✓ |
| 21 | `model:create` | 添加模型 | 模型 | 创建模型 | ✓ | — | — |
| 22 | `model:update` | 修改模型 | 模型 | 更新模型 | ✓ | — | — |
| 23 | `model:delete` | 删除模型 | 模型 | 删除模型 | ✓ | — | — |
| 24 | `prompt:list` | 查看Prompt | Prompt | 列表、详情、版本列表 | ✓ | ✓ | ✓ |
| 25 | `prompt:create` | 创建Prompt | Prompt | 创建 | ✓ | ✓ | — |
| 26 | `prompt:update` | 修改Prompt | Prompt | 更新 | ✓ | ✓ | — |
| 27 | `prompt:delete` | 删除Prompt | Prompt | 删除 | ✓ | — | — |
| 28 | `prompt:publish` | 发布Prompt | Prompt | 发布新版本、回滚版本 | ✓ | ✓ | — |
| 29 | `knowledge:list` | 查看知识库 | 知识库 | 知识库列表/详情、文档列表、分段列表、文档分段 | ✓ | ✓ | ✓ |
| 30 | `knowledge:create` | 创建知识库 | 知识库 | 创建知识库 | ✓ | ✓ | — |
| 31 | `knowledge:update` | 修改知识库 | 知识库 | 更新知识库、更新分段/检索配置、编辑分段 | ✓ | ✓ | — |
| 32 | `knowledge:delete` | 删除知识库及内容 | 知识库 | 删除知识库、删除文档、删除分段 | ✓ | — | — |
| 33 | `knowledge:upload` | 上传/重试文档 | 知识库 | 上传文档、重试失败文档 | ✓ | ✓ | — |
| 34 | `knowledge:retrieve` | 检索测试 | 知识库 | 检索测试 | ✓ | ✓ | — |
| 35 | `tool:list` | 查看工具 | 工具 | 列表、详情 | ✓ | ✓ | ✓ |
| 36 | `tool:create` | 注册工具 | 工具 | 创建工具 | ✓ | ✓ | — |
| 37 | `tool:update` | 修改/启停工具 | 工具 | 更新工具、启用工具、禁用工具 | ✓ | ✓ | — |
| 38 | `tool:delete` | 删除工具 | 工具 | 删除工具 | ✓ | — | — |
| 39 | `tool:test` | 测试工具 | 工具 | 调用工具测试 | ✓ | ✓ | — |
| 40 | `agent:list` | 查看Agent | Agent | 列表、详情、版本列表 | ✓ | ✓ | ✓ |
| 41 | `agent:create` | 创建Agent | Agent | 创建Agent | ✓ | ✓ | — |
| 42 | `agent:update` | 修改/启停Agent | Agent | 更新Agent、启动Agent、停止Agent | ✓ | ✓ | — |
| 43 | `agent:delete` | 删除Agent | Agent | 删除Agent | ✓ | — | — |
| 44 | `agent:publish` | 发布/回滚Agent | Agent | 发布版本、回滚版本 | ✓ | ✓ | — |
| 45 | `agent:*` | Agent管理 | 通配 | Agent 的增删改查与版本管理 | ✓ | — | — |
| 46 | `model:*` | 模型管理 | 通配 | 模型模块全部操作 | ✓ | — | — |
| 47 | `prompt:*` | Prompt管理 | 通配 | Prompt 模块全部操作 | ✓ | — | — |
| 48 | `knowledge:*` | 知识库管理 | 通配 | 知识库模块全部操作 | ✓ | — | — |
| 49 | `tool:*` | 工具管理 | 通配 | 工具模块全部操作 | ✓ | — | — |

> 说明：`admin` 拥有全部权限码；`operator` 与 `viewer` 按上表默认授权；管理员可在 `/system/roles` 调整。通配权限码 `agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*` 仅作为既有保留项授予 `admin`。

---

## 附录 B：后续规划候选表（不纳入本期 `script.sql`）

来源：`docs/design/plans/conversation-plan.md`、`docs/design/plans/analytics-plan.md`。计划书明确本期无物理表；以下为后续后端化前需评审的候选设计草案，**待需求对齐后再通过 Alembic 迁移落库**。

### B.1 对话日志候选表

**`conversations` 会话表**

| 字段 | 类型（MySQL） | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `session_key` | VARCHAR(100) | NOT NULL, UNIQUE | 会话唯一标识 |
| `agent_id` | BIGINT | NULL, FK → `agents.id` ON DELETE SET NULL | 关联 Agent（可空） |
| `agent_version` | VARCHAR(50) | NULL | 当时的 Agent 版本号 |
| `user_identifier` | VARCHAR(100) | NULL | 用户/渠道标识 |
| `channel` | VARCHAR(50) | NULL | 渠道（web/api 等） |
| `status` | VARCHAR(50) | NOT NULL, DEFAULT `'active'` | 会话状态 |
| `turn_count` | INT | NOT NULL, DEFAULT 0 | 轮次数量 |
| `total_tokens` | INT | NOT NULL, DEFAULT 0 | 总 Token 数 |
| `started_at` | DATETIME | NULL | 开始时间 |
| `ended_at` | DATETIME | NULL | 结束时间 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引**：`uk_conversations_session_key(session_key)`、`idx_conversations_agent_id(agent_id)`、`idx_conversations_started_at(started_at)`。

**`conversation_turns` 对话轮次表**

| 字段 | 类型（MySQL） | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `conversation_id` | BIGINT | NOT NULL, FK → `conversations.id` ON DELETE CASCADE | 所属会话 |
| `turn_index` | INT | NOT NULL | 轮次序号（从 1 开始） |
| `role` | VARCHAR(20) | NOT NULL | `user`/`assistant`/`system`/`tool` |
| `content` | TEXT | NULL | 消息内容 |
| `ref_payload` | JSON | NULL | 知识库引用（候选原字段名 `references` 为 MySQL 保留字，建议改名为 `ref_payload` 并对齐前端/接口） |
| `tool_calls` | JSON | NULL | 工具调用轨迹 |
| `prompt_tokens` | INT | NOT NULL, DEFAULT 0 | 输入 Token |
| `completion_tokens` | INT | NOT NULL, DEFAULT 0 | 输出 Token |
| `latency_ms` | INT | NOT NULL, DEFAULT 0 | 耗时（ms） |
| `status` | VARCHAR(30) | NULL | 状态 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引**：`uk_conversation_turns_conv_index(conversation_id, turn_index)`（最左前缀覆盖按 `conversation_id` 查询，无需另建单列索引）。

### B.2 数据统计候选表

**`daily_metrics` 日聚合指标表**

| 字段 | 类型（MySQL） | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `stat_date` | DATE | NOT NULL | 统计日期 |
| `agent_id` | BIGINT | NULL, FK → `agents.id` ON DELETE SET NULL | Agent 维度（可空） |
| `model_id` | BIGINT | NULL, FK → `models.id` ON DELETE SET NULL | 模型维度（可空） |
| `call_count` | INT | NOT NULL, DEFAULT 0 | 调用次数 |
| `success_count` | INT | NOT NULL, DEFAULT 0 | 成功次数 |
| `prompt_tokens` | INT | NOT NULL, DEFAULT 0 | 输入 Token |
| `completion_tokens` | INT | NOT NULL, DEFAULT 0 | 输出 Token |
| `total_cost` | DECIMAL(12,4) | NOT NULL, DEFAULT 0 | 总成本 |
| `currency` | VARCHAR(10) | NOT NULL, DEFAULT `'USD'` | 币种 |
| `avg_latency_ms` | INT | NOT NULL, DEFAULT 0 | 平均延迟 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引/唯一键**：`uk_daily_metrics_date_agent_model(stat_date, agent_id, model_id)`（最左前缀覆盖按 `stat_date` 查询，无需另建单列索引；注意 MySQL 中 `NULL` 参与唯一键时可能允许多行，建议以 `0` 或生成列归一化空维度后确保唯一）。

**`evaluation_tasks` 效果评估任务表**

| 字段 | 类型（MySQL） | 约束/默认 | 说明 |
|---|---|---|---|
| `id` | BIGINT | PK, AUTO_INCREMENT | 主键 |
| `agent_id` | BIGINT | NULL, FK → `agents.id` ON DELETE SET NULL | 被测 Agent |
| `name` | VARCHAR(200) | NOT NULL | 任务名称 |
| `status` | VARCHAR(30) | NOT NULL, DEFAULT `'pending'` | `pending`/`running`/`completed`/`failed` |
| `metrics` | JSON | NULL | 指标结果 |
| `started_at` | DATETIME | NULL | 开始时间 |
| `finished_at` | DATETIME | NULL | 结束时间 |
| `created_at` / `updated_at` | DATETIME | NOT NULL, DEFAULT CURRENT_TIMESTAMP / ON UPDATE | 时间戳 |

**索引**：`idx_evaluation_tasks_agent_id(agent_id)`、`idx_evaluation_tasks_status(status)`。

---

## 附录 C：Redis 键与代码入口对照

| Redis 键 | 当前代码位置 | 说明 |
|---|---|---|
| `captcha:{uuid}`（一期保持现有键名） | `src/modules/captcha/service.py`（`CAPTCHA_KEY_PREFIX = "captcha:"`，`CAPTCHA_EXPIRE = 300`） | 生成：`create_captcha`；校验：`verify_captcha`；V3 要求校验失败也应删除（一次性消费） |
| Redis 客户端 | `src/infra/redis_cache.py` | 开发期 `fakeredis.aioredis.FakeRedis(decode_responses=True)`；生产替换为 `redis.asyncio` 真实客户端 |
| 权限/会话缓存 | 无（按 V3 不引入权限 Redis 缓存） | 如后续新增，遵循 2.3 节命名规范 |
