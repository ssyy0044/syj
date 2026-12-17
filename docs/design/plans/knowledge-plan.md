# 知识库模块（Knowledge）设计与实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 本文档为设计/实施计划，只描述架构、UI、数据库与任务边界，**不包含实现代码**。

**Goal:** 完成知识库（RAG）模块的前后端分离设计：知识库配置（分段策略、检索策略、向量化模型）、文档上传与状态流转、文档分段查看/编辑/删除、检索测试，并在 V2 RBAC 下接入 `knowledge:list/create/update/delete/upload/retrieve` 权限码与前端权限联动。

**Architecture:** 后端 `src/modules/knowledge` 五件套提供 `/api/v1/knowledge-bases` 15 条路由；领域模型为 `KnowledgeBase 1:N Document 1:N Segment`，同时 `Segment` 冗余 `knowledge_base_id` 便于按库检索/查询。文件上传落对象存储抽象（V2 本地默认 `STORAGE_BACKEND=local`，落 `storage/`，字段名沿用 `minio_path` 存对象键），文档初始 `pending`，处理由后台任务/预留流程推进。前端 `/knowledge` 系列页面通过 `app/src/services/knowledge.ts` 交互，静态原型参考 `docs/ui/v5_kb.html`。

**Tech Stack:** 后端 Python 3.13 + FastAPI + SQLAlchemy 2.0（async）+ Pydantic v2 + 对象存储抽象（本地/MinIO）；前端 React 19 + TypeScript + Vite + React Router v7 + Tailwind + shadcn；测试 pytest + pytest-asyncio。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（权限映射、UI 权限、验收 #9/#12/#13）；`docs/PROJECT_SPEC.md`（模块基线）

## Global Constraints

- 前后端分离（PC React Web，无移动端/小程序）；后端五件套分层。
- 响应体 `{"code": 200, "message": "success", "data": ...}`；业务异常 `BizException` 返回 HTTP 200 + 业务 code。
- 所有接口默认要求登录；权限码 `knowledge:list / knowledge:create / knowledge:update / knowledge:delete / knowledge:upload / knowledge:retrieve`；保留通配码 `knowledge:*`。
- 表结构沿用现有 `knowledge_bases`、`documents`、`segments`，V2 不新增表、不改字段、不做迁移。
- **SQLite 外键前置条件**：本地 `sqlite+aiosqlite` 默认未开启 `PRAGMA foreign_keys=ON`，数据库级 `ON DELETE CASCADE` 默认不生效；删除知识库/文档必须保持 ORM 关系级联（`cascade="all, delete-orphan"`，走 `repo.delete()` 而非绕过 ORM 的 `delete_by_id`）**并用测试锁定**最终无孤儿文档/分段；若改为直接 SQL 删除，则需 Service 显式清理或在连接层开启 SQLite 外键 PRAGMA（非表结构迁移）。
- 前端按响应体 `code` 处理 401/403；无权限按钮隐藏或禁用；Mock 模式返回超管/全量权限。
- 本阶段只产出文档，不编写实现代码。

## Review Focus

- **权限拆分与 PRD 映射一致**：上传文档与重试失败文档归 `knowledge:upload`；编辑/配置/分段编辑归 `knowledge:update`；删除知识库/文档/分段归 `knowledge:delete`；检索测试归独立的 `knowledge:retrieve`（`viewer` 无此权限）。（Task 3 / 测试 `test_knowledge_permission_matrix`）
- **计数器一致性**：上传/删除文档、删除分段、段落数变化时 `knowledge_bases.document_count / segment_count` 与 `documents.segment_count` 必须同步且不为负；删除文档同时删除其分段与对象存储文件。（Task 2 / 测试 `test_counts_updated_on_upload_and_delete`、`test_delete_document_removes_object_and_segments`）
- **重试仅限失败文档**：非 `failed` 状态重试返回 `43011`；重试后重置 `status=pending`、`segment_count=0`、清理 `error_message`。（Task 2 / 测试 `test_retry_only_failed_document`）
- **跨知识库/文档归属校验**：路径中的 `kb_id`、`doc_id`、`seg_id` 必须属于同一知识库；不匹配返回 `43002`（文档）或 `43003`（分段），不能越权操作其他知识库数据。（Task 1 / 测试 `test_segment_must_belong_to_document_and_kb`、`test_document_must_belong_to_kb`）
- **不支持文件类型与上传失败**：文件 MIME 类型不在现有白名单（含 pdf/doc/docx/txt/md/html/csv/xls/xlsx，详见 2.3）返回 `43002`；上传失败不产生孤立文档记录或计数递增。（Task 2 / 测试 `test_unsupported_file_type_rejected`）

---

## 一、模块范围

- 知识库：创建、列表（分页/搜索）、详情、更新基本信息、更新分段/检索配置、删除（级联删除文档与分段，并清理其文档的对象存储文件）。
- 文档：上传（多类型白名单）、列表、删除、失败重试；状态 `pending / processing / completed / failed`。
- 分段：按文档/按知识库分页查询、编辑内容、删除。
- 检索测试：按策略（`vector / fulltext / hybrid`）、`top_k`、`similarity_threshold` 返回命中分段与分数。
- 权限接入与前端按钮控制。

非范围：真实向量化入库/全文索引实现、文档解析执行器（当前为后台任务预留/待实现）、分段合并/批量重编辑、跨库联合检索。

## 二、架构设计

### 2.1 后端结构

| 层 | 文件 | 职责 |
|---|---|---|
| API | `src/modules/knowledge/api.py` | `/api/v1/knowledge-bases` 15 条路由；挂载 `require_permission`；上传接口同时需要当前用户记录 `uploaded_by`；接收 `UploadFile` 与 `BackgroundTasks` |
| Service | `src/modules/knowledge/service.py` | 错误码 `43001/43002/43003/43011`；文件类型校验、对象存储写入/删除、状态流转、计数器维护、分段查询/编辑/删除、检索测试 |
| Repository | `src/modules/knowledge/repository.py` | `KnowledgeBase / Document / Segment` 查询、分页、按知识库筛选 |
| Model | `src/modules/knowledge/model.py` | ORM `KnowledgeBase`、`Document`、`Segment` |
| Schema | `src/modules/knowledge/schema.py` | 知识库创建/更新/配置更新/Read，文档 Read（`uploaded_at` 由 `created_at` 映射），分段 Read/Update，检索请求/结果，字段范围约束 |

### 2.2 接口清单与权限（PRD 3.4.2）

| 方法与路径 | 说明 | 所需权限 |
|---|---|---|
| `GET /api/v1/knowledge-bases` | 知识库列表 | `knowledge:list` |
| `GET /api/v1/knowledge-bases/{kb_id}` | 知识库详情 | `knowledge:list` |
| `GET /api/v1/knowledge-bases/{kb_id}/documents` | 文档列表 | `knowledge:list` |
| `GET /api/v1/knowledge-bases/{kb_id}/documents/{doc_id}/segments` | 文档分段列表 | `knowledge:list` |
| `GET /api/v1/knowledge-bases/{kb_id}/segments` | 知识库分段列表 | `knowledge:list` |
| `POST /api/v1/knowledge-bases` | 创建知识库 | `knowledge:create` |
| `PUT /api/v1/knowledge-bases/{kb_id}` | 更新知识库基本信息 | `knowledge:update` |
| `PUT /api/v1/knowledge-bases/{kb_id}/config` | 更新分段/检索配置 | `knowledge:update` |
| `PUT /api/v1/knowledge-bases/{kb_id}/segments/{seg_id}` | 编辑分段 | `knowledge:update` |
| `POST /api/v1/knowledge-bases/{kb_id}/documents` | 上传文档（multipart） | `knowledge:upload` |
| `POST /api/v1/knowledge-bases/{kb_id}/documents/{doc_id}/retry` | 重试失败文档 | `knowledge:upload` |
| `DELETE /api/v1/knowledge-bases/{kb_id}` | 删除知识库 | `knowledge:delete` |
| `DELETE /api/v1/knowledge-bases/{kb_id}/documents/{doc_id}` | 删除文档 | `knowledge:delete` |
| `DELETE /api/v1/knowledge-bases/{kb_id}/segments/{seg_id}` | 删除分段 | `knowledge:delete` |
| `POST /api/v1/knowledge-bases/{kb_id}/retrieval-test` | 检索测试 | `knowledge:retrieve` |

### 2.3 业务规则

- 错误码：知识库不存在 `43001`；文档不存在/不支持的文件类型 `43002`；分段不存在 `43003`；仅失败文档可重试 `43011`。
- 创建知识库初始 `status="empty"`，`document_count=0`、`segment_count=0`，记录 `created_by`。
- 分段参数范围：`chunk_size 100–2000`、`chunk_overlap 0–500`、`top_k 1–20`、`similarity_threshold 0.0–1.0`；`chunk_method`：`fixed/sentence/paragraph`；`retrieval_strategy`：`vector/fulltext/hybrid`。
- 上传：支持类型以现有 MIME 白名单实现为准 —— `application/pdf`、`application/msword`、`application/vnd.openxmlformats-officedocument.wordprocessingml.document`、`text/plain`、`text/markdown`、`text/html`、`text/csv`、`application/vnd.ms-excel`、`application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`（覆盖 pdf / doc / docx / txt / md / html / csv / xls / xlsx）；`file_type` 列存文件扩展名（`pdf/docx/md/txt/html/csv` 等）；仅支持上述类型，其他返回 `43002`。文件写入对象存储得到对象键存入 `minio_path`；创建 `Document(status="pending", segment_count=0)`；`knowledge_bases.document_count + 1`；预留后台处理任务。
- 删除文档：**先删对象存储文件**（异常捕获并记录日志，不阻断后续数据库清理），再删除数据库记录（ORM 级联删除分段）并同步 `document_count - 1`、`segment_count` 减去该文档分段落数（下限 0）；对象删除失败的孤儿文件由后续定期清理任务补偿。
- 删除知识库：先查询其下全部文档的 `minio_path`，逐个删除对象存储文件（异常仅记录日志不阻断），再删除知识库记录（ORM 级联清理文档与分段），避免整库删除留下孤儿对象。
- 删除分段：`documents.segment_count` 与 `knowledge_bases.segment_count` 同步减 1，下限 0。
- 重试：仅 `failed` 文档；**删除该文档旧分段并同步扣减 `knowledge_bases.segment_count`**，重置 `status="pending"`、`segment_count=0`、`error_message=None`，重新入队处理。
- 检索测试：按传入策略/`top_k`/阈值返回 `RetrievalTestResult` 列表（`segment_id/document_id/document_name/content/score/position`）。**现状 `retrieval_test` 为 `TODO` 占位（返回 None）**，Task 3 补齐基于分段的文本相似度检索实现（不依赖向量库），后续再替换真实向量/全文索引。

## 三、UI 设计

### 3.1 页面与路由

| 页面路由 | 页面文件 | 进入权限 | 页面内受控操作 |
|---|---|---|---|
| `/knowledge` | `app/src/pages/knowledge/List.tsx` | `knowledge:list` | 新建 `knowledge:create`；删除 `knowledge:delete` |
| `/knowledge/create` | `app/src/pages/knowledge/Create.tsx` | `knowledge:create` | — |
| `/knowledge/:id` | `app/src/pages/knowledge/Detail.tsx` | `knowledge:list` | 编辑信息/配置 `knowledge:update`；删除知识库 `knowledge:delete`；上传 `knowledge:upload` |
| `/knowledge/:id/documents` | `app/src/pages/knowledge/Documents.tsx` | `knowledge:list` | 上传/重试 `knowledge:upload`；删除文档 `knowledge:delete` |
| `/knowledge/:id/segments` | `app/src/pages/knowledge/Segments.tsx` | `knowledge:list` | 编辑分段 `knowledge:update`；删除分段 `knowledge:delete` |
| `/knowledge/:id/test` | `app/src/pages/knowledge/Test.tsx` | `knowledge:retrieve` 且 `knowledge:list` | 执行检索测试 `knowledge:retrieve` |

### 3.2 页面结构与视觉

沿用设计规范（`#2C3E50 / #EFA47F / #1ABC9C / #F5F5F5 / #D7393B`、240px 侧边栏、12 栅格、4px 卡片、固定表头斑马纹、hover 操作、确认弹窗）；参考 `docs/ui/v5_kb.html`。

**`/knowledge` 列表页：**

- 页头标题「知识库管理」+ 面包屑 + 「新建知识库」（`knowledge:create`）。
- 搜索框 + 状态筛选（`ready / indexing / error / empty`）。
- 表格列：名称、描述、状态 badge、文档数、分段数、向量化模型、检索策略、创建者、更新时间、操作（进入详情；删除 `knowledge:delete` 确认弹窗提示级联删除文档与分段）。

**`/knowledge/create` 与详情/编辑：**

- 基本信息：名称、描述、向量化模型（默认 `text-embedding-ada-002`）。
- 分段策略：分段方式下拉（fixed/sentence/paragraph）、分段大小（100–2000，默认 500）、重叠（0–500，默认 50）。
- 检索策略：检索方式（vector/fulltext/hybrid）、Top K（1–20，默认 5）、相似度阈值（0–1，默认 0.7）。
- 详情头部展示统计卡片（文档数/分段数/状态）；操作按钮受权限控制。

**`/knowledge/:id/documents`：**

- 上传区：拖拽/选择文件（白名单类型提示、大小提示），调用上传接口（`knowledge:upload`），展示上传中/成功/失败。
- 表格列：文件名、类型、大小、状态 badge（pending 灰 / processing 蓝 / completed 绿 / failed 红）、分段数、字数、上传人、上传时间、处理时间、操作。
- 失败行展示 `error_message` 与「重试」按钮（`knowledge:upload`）；删除按钮（`knowledge:delete`）确认弹窗。

**`/knowledge/:id/segments`：**

- 顶部可按文档筛选；分页表格列：序号（position）、所属文档、内容摘要、字数、Token 数、命中次数、操作（查看/编辑 `knowledge:update`、删除 `knowledge:delete`）。
- 编辑抽屉/弹窗：多行文本编辑分段内容，保存后刷新列表。

**`/knowledge/:id/test`：**

- 查询输入框 + 策略/`top_k`/阈值调节（默认取知识库配置）。
- 结果列表：分数 badge、来源文档名、位置序号、内容高亮；无结果空状态。

### 3.3 交互与权限

- 菜单「知识库管理」按 `knowledge:list` 过滤；`/knowledge/:id/test` 同时要求 `knowledge:retrieve` 与 `knowledge:list`，缺任一显示 403。
- `viewer` 仅能访问列表/详情/文档/分段查看页，不显示任何写按钮与检索测试入口。
- 检索测试按钮仅在 `knowledge:retrieve` 时显示；无权限时不发请求或展示 403 提示。
- 业务 401 由 `apiClient` 清态跳 `/login`；403 提示「无权限执行此操作」。
- Mock 模式：`mock/knowledge.ts` 保持现有上传/重试/检索模拟，不演示 403。

## 四、数据库设计

### 4.1 概念模型（类图）

```mermaid
classDiagram
    class KnowledgeBase {
      +bigint id
      +string name
      +string description
      +string status
      +int document_count
      +int segment_count
      +string embedding_model
      +string chunk_method
      +int chunk_size
      +int chunk_overlap
      +string retrieval_strategy
      +int top_k
      +float similarity_threshold
      +string created_by
      +datetime created_at
      +datetime updated_at
    }
    class Document {
      +bigint id
      +bigint knowledge_base_id
      +string file_name
      +string file_type
      +string file_size
      +string minio_path
      +string status
      +int segment_count
      +int word_count
      +string error_message
      +string uploaded_by
      +datetime processed_at
      +datetime created_at
      +datetime updated_at
    }
    class Segment {
      +bigint id
      +bigint knowledge_base_id
      +bigint document_id
      +int position
      +string content
      +int word_count
      +int token_count
      +int hit_count
      +datetime created_at
      +datetime updated_at
    }
    KnowledgeBase "1" *-- "0..*" Document : 包含文档(CASCADE)
    Document "1" *-- "0..*" Segment : 切分为分段(CASCADE)
    KnowledgeBase "1" -- "0..*" Segment : 冗余归属
```

### 4.2 物理模型（ER 图）

```mermaid
erDiagram
    KNOWLEDGE_BASES {
        bigint id PK "主键 自增"
        varchar name "知识库名称"
        varchar description "描述 可空"
        varchar status "状态 ready/indexing/error/empty"
        int document_count "文档数量 默认0"
        int segment_count "分段数量 默认0"
        varchar embedding_model "向量化模型"
        varchar chunk_method "分段方式 fixed/sentence/paragraph"
        int chunk_size "分段大小 tokens 默认500"
        int chunk_overlap "重叠 tokens 默认50"
        varchar retrieval_strategy "检索策略 vector/fulltext/hybrid"
        int top_k "返回结果数 默认5"
        float similarity_threshold "相似度阈值 默认0.7"
        varchar created_by "创建者"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    DOCUMENTS {
        bigint id PK "主键 自增"
        bigint knowledge_base_id FK "所属知识库 CASCADE"
        varchar file_name "文件名"
        varchar file_type "扩展名 pdf/doc/xlsx 等 MIME白名单校验"
        varchar file_size "文件大小"
        varchar minio_path "对象存储路径"
        varchar status "pending/processing/completed/failed"
        int segment_count "分段数量"
        int word_count "字数"
        text error_message "错误信息"
        varchar uploaded_by "上传者"
        datetime processed_at "处理完成时间"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    SEGMENTS {
        bigint id PK "主键 自增"
        bigint knowledge_base_id FK "所属知识库 CASCADE"
        bigint document_id FK "所属文档 CASCADE"
        int position "文档内序号"
        text content "分段内容"
        int word_count "字数"
        int token_count "Token数"
        int hit_count "命中次数"
        datetime created_at "创建时间"
        datetime updated_at "更新时间"
    }
    KNOWLEDGE_BASES ||--o{ DOCUMENTS : "包含"
    DOCUMENTS ||--o{ SEGMENTS : "切分"
    KNOWLEDGE_BASES ||--o{ SEGMENTS : "冗余归属"
```

### 4.3 物理表结构

**knowledge_bases**

| 字段 | 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| id | BIGINT（SQLite INTEGER） | PK, AUTO_INCREMENT | 主键 |
| name | VARCHAR(200) | NOT NULL | 知识库名称 |
| description | VARCHAR(500) | NULL | 描述 |
| status | VARCHAR(50) | NOT NULL, DEFAULT `empty` | `ready / indexing / error / empty` |
| document_count | INTEGER | NOT NULL, DEFAULT 0 | 文档数量（冗余计数） |
| segment_count | INTEGER | NOT NULL, DEFAULT 0 | 分段数量（冗余计数） |
| embedding_model | VARCHAR(100) | NOT NULL, DEFAULT `text-embedding-ada-002` | 向量化模型 |
| chunk_method | VARCHAR(20) | NOT NULL, DEFAULT `fixed` | `fixed / sentence / paragraph` |
| chunk_size | INTEGER | NOT NULL, DEFAULT 500 | 分段大小（tokens） |
| chunk_overlap | INTEGER | NOT NULL, DEFAULT 50 | 重叠大小（tokens） |
| retrieval_strategy | VARCHAR(20) | NOT NULL, DEFAULT `hybrid` | `vector / fulltext / hybrid` |
| top_k | INTEGER | NOT NULL, DEFAULT 5 | 返回结果数 |
| similarity_threshold | FLOAT | NOT NULL, DEFAULT 0.7 | 相似度阈值 |
| created_by | VARCHAR(100) | NULL | 创建者 |
| created_at / updated_at | DATETIME | DEFAULT now | 时间戳 |

**documents**

| 字段 | 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| id | BIGINT | PK, AUTO_INCREMENT | 主键 |
| knowledge_base_id | BIGINT | NOT NULL, FK → `knowledge_bases.id` ON DELETE CASCADE | 所属知识库 |
| file_name | VARCHAR(500) | NOT NULL | 文件名 |
| file_type | VARCHAR(50) | NOT NULL | 文件扩展名（`pdf / doc / docx / md / txt / html / csv / xls / xlsx` 等，入库前经 MIME 白名单校验） |
| file_size | VARCHAR(50) | NULL | 文件大小（展示字符串） |
| minio_path | VARCHAR(1000) | NULL | 对象存储键（本地存储同样使用该字段） |
| status | VARCHAR(50) | NOT NULL, DEFAULT `pending` | `pending / processing / completed / failed` |
| segment_count | INTEGER | NOT NULL, DEFAULT 0 | 分段数量 |
| word_count | INTEGER | NOT NULL, DEFAULT 0 | 字数 |
| error_message | TEXT | NULL | 处理错误信息 |
| uploaded_by | VARCHAR(100) | NULL | 上传者 |
| processed_at | DATETIME | NULL | 处理完成时间 |
| created_at / updated_at | DATETIME | DEFAULT now | 时间戳 |

**segments**

| 字段 | 类型 | 约束/默认 | 说明 |
|---|---|---|---|
| id | BIGINT | PK, AUTO_INCREMENT | 主键 |
| knowledge_base_id | BIGINT | NOT NULL, FK → `knowledge_bases.id` ON DELETE CASCADE | 所属知识库（冗余便于按库查询） |
| document_id | BIGINT | NOT NULL, FK → `documents.id` ON DELETE CASCADE | 所属文档 |
| position | INTEGER | NOT NULL | 在文档中的位置序号 |
| content | TEXT | NOT NULL | 分段内容 |
| word_count | INTEGER | NOT NULL, DEFAULT 0 | 字数 |
| token_count | INTEGER | NOT NULL, DEFAULT 0 | Token 数 |
| hit_count | INTEGER | NOT NULL, DEFAULT 0 | 检索命中次数 |
| created_at / updated_at | DATETIME | DEFAULT now | 时间戳 |

**关系与约束：**

- 删除知识库级联删除文档与分段；删除文档级联删除分段（ORM `cascade="all, delete-orphan"` + DB `ON DELETE CASCADE`）。
- `document_count / segment_count` 为冗余统计字段，写入/删除路径同步维护。
- 建议（后续迁移，非 V2）：`segments(document_id, position)` 联合唯一/索引、`documents(knowledge_base_id, status)` 索引以优化查询；本期不迁移。
- `minio_path` 字段名沿用历史命名，V2 本地存储实现下存本地对象键/路径。

### 4.4 Schema 数据约定

- `KnowledgeBaseCreate`：`name`、`description?`、`embedding_model="text-embedding-ada-002"`、`chunk_method="fixed"`、`chunk_size=500 (100–2000)`、`chunk_overlap=50 (0–500)`、`retrieval_strategy="hybrid"`、`top_k=5 (1–20)`、`similarity_threshold=0.7 (0.0–1.0)`。
- `KnowledgeBaseUpdate`：`name / description / embedding_model` 可选；`KnowledgeBaseConfigUpdate`：配置 7 字段可选并带范围约束。
- `DocumentRead`：`uploaded_at` 由 `Document.created_at` 映射；含 `status/segment_count/word_count/error_message/processed_at`。
- `SegmentUpdate`：`content?`；`RetrievalTestRequest`：`query`、`strategy="hybrid"`、`top_k=5`、`similarity_threshold=0.7`；`RetrievalTestResult`：`segment_id/document_id/document_name/content/score/position`。

## 五、实施任务分解（不含代码）

### Task 1：知识库与分段归属/更新规则

**Files:**
- Modify: `src/modules/knowledge/service.py`、`schema.py`、`repository.py`
- Test: `test/test_knowledge.py`（新增）

**Interfaces:**
- Consumes: `KnowledgeBase/Document/Segment` Repository、`BizException`
- Produces: 错误码 `43001/43002/43003`；`kb_id` 与 `doc_id/seg_id` 归属校验；配置字段范围校验。

- [ ] **Step 1: 写测试断言**：`test_kb_not_found_returns_43001`；`test_segment_must_belong_to_document_and_kb`；`test_document_must_belong_to_kb`（文档不属于路径 `kb_id` 返回 `43002`）；`test_update_kb_config_partial`（None 不覆盖、越界值校验失败）；`test_create_kb_defaults`（`empty`、计数 0、默认策略）。现有已满足项作为回归锁定用例，真实缺口预期失败。
- [ ] **Step 2: 基线确认** 运行 `pytest test/test_knowledge.py -v`：已满足项通过并锁定，真实缺口用例失败。
- [ ] **Step 3: 补齐/修正 Service 归属校验与参数约束**。
- [ ] **Step 4: 运行** 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 2：文档上传、删除、重试与计数器

**Files:**
- Modify: `src/modules/knowledge/service.py`、`repository.py`、`api.py`
- Test: `test/test_knowledge.py`

**Interfaces:**
- Consumes: 对象存储客户端抽象（本地/ MinIO）、`BackgroundTasks`
- Produces: 上传创建 `pending` 文档并递增计数；删除清理对象与分段并递减计数；重试仅接受 `failed`（`43011`）。

- [ ] **Step 1: 写测试断言**：`test_unsupported_file_type_rejected`（非 MIME 白名单返回 `43002`）；`test_counts_updated_on_upload_and_delete`；`test_delete_document_removes_object_and_segments`；`test_delete_kb_cascades_documents_and_segments`（通过 ORM 级联删除，SQLite 下仍无孤儿记录）；`test_delete_kb_removes_objects`（整库删除逐个清理其文档对象）；`test_retry_only_failed_document`；`test_retry_clears_old_segments_and_syncs_count`（重试删除旧分段并扣减 KB `segment_count`）；`test_delete_segment_decrements_counts`。
- [ ] **Step 2: 基线确认** 运行确认上传/删除计数的现有行为、删除知识库未清理对象文件、重试未同步 KB 计数等真实缺口失败。
- [ ] **Step 3: 实现/修正上传、删除、重试与计数维护**：统一「先删对象（异常仅记录日志不阻断）→ 删库/更新计数」顺序；删除知识库前遍历删除其文档对象；保持 ORM 级联删除（不得改用 `delete_by_id` 绕过关系级联）；重试清理旧分段并同步 KB 计数；计数下限 0。
- [ ] **Step 4: 运行** 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 3：检索测试与路由权限挂载

**Files:**
- Modify: `src/modules/knowledge/api.py`、`src/modules/knowledge/service.py`
- Test: `test/test_knowledge.py`、`test/test_rbac.py`

**Interfaces:**
- Consumes: `require_permission`（`rbac-plan.md` Task 3）、`get_current_user`（上传者）
- Produces: 15 条路由按 2.2 挂载权限；上传接口合并当前用户与 `knowledge:upload`；检索测试仅 `knowledge:retrieve`。

- [ ] **Step 1: 写测试断言**：`test_knowledge_permission_matrix`（viewer 仅 GET，非 list 路由与检索测试均 403；operator 按矩阵有 retrieve、无 delete，删除类用例 403；缺 `knowledge:retrieve` 时检索测试 403）；`test_retrieval_test_returns_results`（实现后按 `top_k`/阈值过滤结果，当前 `retrieval_test` 返回 None 为真实缺口）。
- [ ] **Step 2: 基线确认** 运行确认真实缺口失败。
- [ ] **Step 3: 挂载权限与实现检索测试**（基于分段内容的文本相似度打分与阈值/TopK 过滤，不依赖向量库）。
- [ ] **Step 4: 运行** `pytest test/test_knowledge.py test/test_rbac.py -v` 通过。
- [ ] **Step 5: 提交** 单行中文摘要。

### Task 4：前端知识库页面权限联动与 API 对接

**Files:**
- Modify: `app/src/pages/knowledge/List.tsx`、`Create.tsx`、`Detail.tsx`、`Documents.tsx`、`Segments.tsx`、`Test.tsx`、`app/src/services/api/knowledge.ts`
- Note: `app/src/services/types/knowledge.ts` 为旧 camelCase 类型（当前页面未引用，实际消费 `services/api/knowledge.ts` 的 snake_case 类型），本次不修改并标注待清理
- Verify: `docs/ui/v5_kb.html`

**Interfaces:**
- Consumes: `usePermission()`（`rbac-plan.md` Task 9）、`knowledgeService`
- Produces: 路由权限映射按 3.1（`App.tsx` 守卫接入由 `rbac-plan.md` Task 10 统一实施，本任务核对）；按钮 `knowledge:create/update/upload/delete/retrieve` 控制；文档状态/错误展示；检索结果展示。

- [ ] **Step 1: 核对缺口**（上传/重试权限均 `knowledge:upload`；分段编辑 `knowledge:update`；删除三处 `knowledge:delete`；检索测试页面双权限）。
- [ ] **Step 2: 修改页面与服务类型**，文件上传使用 multipart 与统一错误处理。
- [ ] **Step 3: 运行** `cd app && npm run lint && npm run build` 通过。
- [ ] **Step 4: 人工验收** 权限显隐、403、上传失败提示、检索测试。
- [ ] **Step 5: 提交** 单行中文摘要。

## 六、验收对照

| 验收项 | 覆盖 |
|---|---|
| 路由权限遍历（PRD #9） | RBAC 参数化测试 + Task 3 |
| viewer/operator 矩阵（#12，含检索测试 403） | Task 3 `test_knowledge_permission_matrix` |
| 前端路由/按钮权限（#13–#15） | Task 4 |
| 上传/重试/删除计数与存储清理 | Task 2 |
| 分段归属与范围约束 | Task 1 |
| Mock 模式兼容（#16） | Task 4 人工验收 |

## 七、风险与依赖

- 依赖 `rbac-plan.md` 的权限基础设施与前端权限上下文；知识库上传接口原有 `get_current_user` 需与 `require_permission("knowledge:upload")` 合并。
- 文档解析与向量化处理当前为预留（后台任务注释/模拟），`documents.status` 可能长期停留 `pending`；与真实解析器/向量库的集成需另立计划。
- `hit_count`、状态 `indexing` 的自动推进尚无后台任务闭环，需后续工作流补齐。
- 本地存储与 MinIO 的对象删除失败时计数与数据库可能不一致，统一采用「先删对象（异常仅记录日志不阻断）→ 删库/更新计数」，孤儿对象通过后续定期清理任务补偿。
- 计数为冗余字段，并发上传/删除存在竞态；后续可改数据库原子更新或事务锁（V2 不改表）。
- 检索测试当前 `retrieval_test` 为 TODO（返回 None），计划 Task 3 补齐简单文本相似度实现；真实向量化/全文检索引擎需后续集成。
- 本地 SQLite 默认未开启外键约束，删除知识库/文档依赖 ORM 关系级联（`cascade="all, delete-orphan"` + `repo.delete()`）；计划禁止改用 `delete_by_id` 绕过级联，若改用直接 SQL 删除则需 Service 显式清理或在连接层开启 `PRAGMA foreign_keys=ON`，测试夹具需验证无孤儿文档/分段。
- 删除知识库已补充对象存储清理步骤（遍历其文档 `minio_path` 删除，异常仅记日志）；对象删除失败残留由后续定期清理任务补偿。
