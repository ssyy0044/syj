-- =============================================================================
-- 辰光 Agent 平台 · 数据库建库建表脚本（MySQL 8.0+）
-- 文件：docs/design/db/script.sql
-- 依据：docs/prd/PROJECT_SPEC_V3.md、docs/design/plans/*.md
-- 说明：
--   1. 生产/上线环境关系型数据库选型为 MySQL 8.0+（InnoDB / utf8mb4）。
--   2. 当前开发阶段使用 SQLite，对应脚本见 docs/design/db/script_sqlite.sql。
--   3. 共 15 张表：RBAC 5 张 + 业务 10 张。
--   4. 本脚本可重复执行（CREATE TABLE IF NOT EXISTS）；如需彻底重建，请手工执行文末
--      注释中的 DROP 段（会删除全部数据，请先备份）。
--   5. 规划中的对话日志/数据统计候选表未纳入本期，见设计报告附录 B。
-- =============================================================================

SET NAMES utf8mb4;

CREATE DATABASE IF NOT EXISTS `chenguang`
  DEFAULT CHARACTER SET utf8mb4
  DEFAULT COLLATE utf8mb4_unicode_ci;

USE `chenguang`;

SET FOREIGN_KEY_CHECKS = 1;

-- =============================================================================
-- 一、RBAC 表（用户 / 角色 / 权限 / 关联表）
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. users 用户表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `users` (
  `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `username` VARCHAR(50) NOT NULL COMMENT '用户名',
  `email` VARCHAR(100) NOT NULL COMMENT '邮箱',
  `hashed_password` VARCHAR(255) NOT NULL COMMENT 'bcrypt 密码哈希',
  `is_active` TINYINT(1) NOT NULL DEFAULT 1 COMMENT '是否启用：1 启用 / 0 禁用（禁用后请求统一 401）',
  `is_superuser` TINYINT(1) NOT NULL DEFAULT 0 COMMENT '是否超级管理员：1 是（全权限放行）/ 0 否',
  `last_login` DATETIME NULL DEFAULT NULL COMMENT '最后登录时间（登录成功时更新）',
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_users_username` (`username`),
  UNIQUE KEY `uk_users_email` (`email`),
  CONSTRAINT `chk_users_is_active` CHECK (`is_active` IN (0, 1)),
  CONSTRAINT `chk_users_is_superuser` CHECK (`is_superuser` IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='用户表';

-- -----------------------------------------------------------------------------
-- 2. roles 角色表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `roles` (
  `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `code` VARCHAR(100) NOT NULL COMMENT '角色编码（唯一）：admin/operator/viewer 或自定义编码',
  `name` VARCHAR(100) NOT NULL COMMENT '角色名称',
  `description` VARCHAR(200) NULL DEFAULT NULL COMMENT '角色描述',
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_roles_code` (`code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='角色表';

-- -----------------------------------------------------------------------------
-- 3. permissions 权限表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `permissions` (
  `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `code` VARCHAR(100) NOT NULL COMMENT '权限编码（唯一）：资源:操作，如 agent:create；支持资源:* 通配',
  `name` VARCHAR(100) NOT NULL COMMENT '权限名称',
  `description` VARCHAR(200) NULL DEFAULT NULL COMMENT '权限描述',
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_permissions_code` (`code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='权限表';

-- -----------------------------------------------------------------------------
-- 4. user_roles 用户-角色关联表（复合主键，无时间戳）
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `user_roles` (
  `user_id` BIGINT NOT NULL COMMENT '用户 ID',
  `role_id` BIGINT NOT NULL COMMENT '角色 ID',
  PRIMARY KEY (`user_id`, `role_id`),
  KEY `idx_user_roles_role_id` (`role_id`),
  CONSTRAINT `fk_user_roles_user_id` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `fk_user_roles_role_id` FOREIGN KEY (`role_id`) REFERENCES `roles` (`id`) ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='用户-角色关联表';

-- -----------------------------------------------------------------------------
-- 5. role_permissions 角色-权限关联表（复合主键，无时间戳）
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `role_permissions` (
  `role_id` BIGINT NOT NULL COMMENT '角色 ID',
  `permission_id` BIGINT NOT NULL COMMENT '权限 ID',
  PRIMARY KEY (`role_id`, `permission_id`),
  KEY `idx_role_permissions_permission_id` (`permission_id`),
  CONSTRAINT `fk_role_permissions_role_id` FOREIGN KEY (`role_id`) REFERENCES `roles` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `fk_role_permissions_permission_id` FOREIGN KEY (`permission_id`) REFERENCES `permissions` (`id`) ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='角色-权限关联表';

-- =============================================================================
-- 二、业务表（供应商 / 模型 / Prompt / 知识库 / 工具 / Agent）
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 6. model_providers 模型供应商表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `model_providers` (
  `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `name` VARCHAR(100) NOT NULL COMMENT '供应商名称（业务唯一，由 Service 查重）',
  `type` VARCHAR(50) NOT NULL COMMENT '供应商类型：openai/anthropic/aliyun/azure/local/custom',
  `status` VARCHAR(50) NOT NULL DEFAULT 'disconnected' COMMENT '连接状态：connected/disconnected/error',
  `endpoint` VARCHAR(500) NOT NULL COMMENT 'API 端点地址',
  `api_key` TEXT NULL COMMENT 'API 密钥（只写不读，不返回前端；当前为演示/明文存储，加密列为后续范围）',
  `description` VARCHAR(500) NULL DEFAULT NULL COMMENT '供应商描述',
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  KEY `idx_model_providers_type` (`type`),
  KEY `idx_model_providers_status` (`status`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='模型供应商表';

-- -----------------------------------------------------------------------------
-- 7. models 大语言模型表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `models` (
  `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `name` VARCHAR(100) NOT NULL COMMENT '模型显示名称',
  `model_id` VARCHAR(100) NOT NULL COMMENT '模型标识符，如 gpt-4o（唯一）',
  `provider_id` BIGINT NOT NULL COMMENT '所属供应商 ID',
  `capabilities` VARCHAR(500) NULL DEFAULT NULL COMMENT '能力标签，逗号分隔：function_call,vision,streaming',
  `context_length` INT NOT NULL DEFAULT 4096 COMMENT '上下文窗口大小（tokens）',
  `status` VARCHAR(50) NOT NULL DEFAULT 'available' COMMENT '状态：available/unavailable/rate_limited',
  `input_price` DECIMAL(10,6) NOT NULL DEFAULT 0.000000 COMMENT '输入价格（每 1K tokens）',
  `output_price` DECIMAL(10,6) NOT NULL DEFAULT 0.000000 COMMENT '输出价格（每 1K tokens）',
  `currency` VARCHAR(10) NOT NULL DEFAULT 'USD' COMMENT '货币单位',
  `is_default` TINYINT(1) NOT NULL DEFAULT 0 COMMENT '是否默认模型：1 是 / 0 否（全局至多一个，由 Service 保证）',
  `description` TEXT NULL COMMENT '模型描述',
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_models_model_id` (`model_id`),
  KEY `idx_models_provider_id` (`provider_id`),
  KEY `idx_models_status` (`status`),
  KEY `idx_models_is_default` (`is_default`),
  CONSTRAINT `fk_models_provider_id` FOREIGN KEY (`provider_id`) REFERENCES `model_providers` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `chk_models_context_length` CHECK (`context_length` > 0),
  CONSTRAINT `chk_models_prices` CHECK (`input_price` >= 0 AND `output_price` >= 0),
  CONSTRAINT `chk_models_is_default` CHECK (`is_default` IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='大语言模型表';

-- -----------------------------------------------------------------------------
-- 8. prompts Prompt 模板表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `prompts` (
  `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `name` VARCHAR(200) NOT NULL COMMENT 'Prompt 名称',
  `description` VARCHAR(500) NULL DEFAULT NULL COMMENT '描述',
  `category` VARCHAR(50) NOT NULL DEFAULT 'general' COMMENT '分类',
  `tags` JSON NULL COMMENT '标签数组（JSON，如 ["客服","问答"]）',
  `content` TEXT NOT NULL COMMENT 'Prompt 正文内容',
  `variables` JSON NULL COMMENT '变量定义数组（JSON，元素含 name/type/description/default_value/required）',
  `version` VARCHAR(50) NOT NULL DEFAULT 'v0.1' COMMENT '当前版本号',
  `status` VARCHAR(50) NOT NULL DEFAULT 'draft' COMMENT '状态：draft/published',
  `created_by` VARCHAR(100) NULL DEFAULT NULL COMMENT '创建者',
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  KEY `idx_prompts_category` (`category`),
  KEY `idx_prompts_status` (`status`),
  KEY `idx_prompts_created_by` (`created_by`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='Prompt 模板表';

-- -----------------------------------------------------------------------------
-- 9. prompt_versions Prompt 版本表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `prompt_versions` (
  `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `prompt_id` BIGINT NOT NULL COMMENT '所属 Prompt ID',
  `version` VARCHAR(50) NOT NULL COMMENT '版本号，如 v1.0',
  `content` TEXT NOT NULL COMMENT '该版本的内容快照',
  `changelog` VARCHAR(500) NULL DEFAULT NULL COMMENT '变更说明',
  `is_current` TINYINT(1) NOT NULL DEFAULT 0 COMMENT '是否为当前版本：1 是 / 0 否（同一 Prompt 至多一个 1，由 Service 保证）',
  `published_by` VARCHAR(100) NULL DEFAULT NULL COMMENT '发布者',
  `published_at` DATETIME NULL DEFAULT NULL COMMENT '发布时间',
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  KEY `idx_prompt_versions_prompt_current` (`prompt_id`, `is_current`),
  CONSTRAINT `fk_prompt_versions_prompt_id` FOREIGN KEY (`prompt_id`) REFERENCES `prompts` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `chk_prompt_versions_is_current` CHECK (`is_current` IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='Prompt 版本表';

-- -----------------------------------------------------------------------------
-- 10. knowledge_bases 知识库表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `knowledge_bases` (
  `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `name` VARCHAR(200) NOT NULL COMMENT '知识库名称',
  `description` VARCHAR(500) NULL DEFAULT NULL COMMENT '描述',
  `status` VARCHAR(50) NOT NULL DEFAULT 'empty' COMMENT '状态：ready/indexing/error/empty',
  `document_count` INT NOT NULL DEFAULT 0 COMMENT '文档数量（冗余计数）',
  `segment_count` INT NOT NULL DEFAULT 0 COMMENT '分段数量（冗余计数）',
  `embedding_model` VARCHAR(100) NOT NULL DEFAULT 'text-embedding-ada-002' COMMENT '向量化模型',
  `chunk_method` VARCHAR(20) NOT NULL DEFAULT 'fixed' COMMENT '分段方式：fixed/sentence/paragraph',
  `chunk_size` INT NOT NULL DEFAULT 500 COMMENT '分段大小（tokens）',
  `chunk_overlap` INT NOT NULL DEFAULT 50 COMMENT '重叠大小（tokens）',
  `retrieval_strategy` VARCHAR(20) NOT NULL DEFAULT 'hybrid' COMMENT '检索策略：vector/fulltext/hybrid',
  `top_k` INT NOT NULL DEFAULT 5 COMMENT '返回结果数',
  `similarity_threshold` FLOAT NOT NULL DEFAULT 0.7 COMMENT '相似度阈值（0~1）',
  `created_by` VARCHAR(100) NULL DEFAULT NULL COMMENT '创建者',
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  KEY `idx_knowledge_bases_status` (`status`),
  KEY `idx_knowledge_bases_created_by` (`created_by`),
  CONSTRAINT `chk_knowledge_bases_counts` CHECK (`document_count` >= 0 AND `segment_count` >= 0),
  CONSTRAINT `chk_knowledge_bases_chunk` CHECK (`chunk_size` BETWEEN 100 AND 2000 AND `chunk_overlap` BETWEEN 0 AND 500),
  CONSTRAINT `chk_knowledge_bases_top_k` CHECK (`top_k` BETWEEN 1 AND 20),
  CONSTRAINT `chk_knowledge_bases_threshold` CHECK (`similarity_threshold` >= 0 AND `similarity_threshold` <= 1)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='知识库表';

-- -----------------------------------------------------------------------------
-- 11. documents 知识库文档表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `documents` (
  `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `knowledge_base_id` BIGINT NOT NULL COMMENT '所属知识库 ID',
  `file_name` VARCHAR(500) NOT NULL COMMENT '文件名',
  `file_type` VARCHAR(50) NOT NULL COMMENT '文件类型：pdf/docx/md/txt/html/csv 等',
  `file_size` VARCHAR(50) NULL DEFAULT NULL COMMENT '文件大小（展示字符串，如 4.2 KB）',
  `minio_path` VARCHAR(1000) NULL DEFAULT NULL COMMENT '对象存储路径/对象键（本地存储同样使用该字段）',
  `status` VARCHAR(50) NOT NULL DEFAULT 'pending' COMMENT '处理状态：pending/processing/completed/failed',
  `segment_count` INT NOT NULL DEFAULT 0 COMMENT '分段数量',
  `word_count` INT NOT NULL DEFAULT 0 COMMENT '字数',
  `error_message` TEXT NULL COMMENT '处理错误信息',
  `uploaded_by` VARCHAR(100) NULL DEFAULT NULL COMMENT '上传者',
  `processed_at` DATETIME NULL DEFAULT NULL COMMENT '处理完成时间',
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  KEY `idx_documents_kb_status` (`knowledge_base_id`, `status`),
  CONSTRAINT `fk_documents_knowledge_base_id` FOREIGN KEY (`knowledge_base_id`) REFERENCES `knowledge_bases` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `chk_documents_counts` CHECK (`segment_count` >= 0 AND `word_count` >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='知识库文档表';

-- -----------------------------------------------------------------------------
-- 12. segments 文档分段表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `segments` (
  `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `knowledge_base_id` BIGINT NOT NULL COMMENT '所属知识库 ID（冗余，便于按库查询）',
  `document_id` BIGINT NOT NULL COMMENT '所属文档 ID',
  `position` INT NOT NULL COMMENT '在文档中的位置序号（从 1 开始）',
  `content` TEXT NOT NULL COMMENT '分段内容',
  `word_count` INT NOT NULL DEFAULT 0 COMMENT '字数',
  `token_count` INT NOT NULL DEFAULT 0 COMMENT 'Token 数',
  `hit_count` INT NOT NULL DEFAULT 0 COMMENT '检索命中次数',
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_segments_document_position` (`document_id`, `position`),
  KEY `idx_segments_knowledge_base_id` (`knowledge_base_id`),
  CONSTRAINT `fk_segments_knowledge_base_id` FOREIGN KEY (`knowledge_base_id`) REFERENCES `knowledge_bases` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `fk_segments_document_id` FOREIGN KEY (`document_id`) REFERENCES `documents` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `chk_segments_position` CHECK (`position` > 0),
  CONSTRAINT `chk_segments_counts` CHECK (`word_count` >= 0 AND `token_count` >= 0 AND `hit_count` >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='文档分段表';

-- -----------------------------------------------------------------------------
-- 13. tools 工具表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `tools` (
  `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `name` VARCHAR(200) NOT NULL COMMENT '工具名称（唯一）',
  `description` TEXT NULL COMMENT '工具描述',
  `type` VARCHAR(50) NOT NULL COMMENT '工具类型：builtin/http_api/custom_function',
  `status` VARCHAR(50) NOT NULL DEFAULT 'disabled' COMMENT '状态：enabled/disabled/error',
  `config` JSON NULL COMMENT '工具配置（结构随类型而异）',
  `function_definition` JSON NULL COMMENT 'Function Calling 定义（OpenAI 格式）',
  `call_count_7d` INT NOT NULL DEFAULT 0 COMMENT '近 7 天调用次数',
  `success_rate` DECIMAL(5,2) NOT NULL DEFAULT 0.00 COMMENT '成功率（%）',
  `avg_latency` INT NOT NULL DEFAULT 0 COMMENT '平均延迟（ms）',
  `created_by` VARCHAR(100) NULL DEFAULT NULL COMMENT '创建者',
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_tools_name` (`name`),
  KEY `idx_tools_type` (`type`),
  KEY `idx_tools_status` (`status`),
  CONSTRAINT `chk_tools_success_rate` CHECK (`success_rate` >= 0 AND `success_rate` <= 100),
  CONSTRAINT `chk_tools_counters` CHECK (`call_count_7d` >= 0 AND `avg_latency` >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='工具表';

-- -----------------------------------------------------------------------------
-- 14. agents Agent 表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `agents` (
  `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `name` VARCHAR(200) NOT NULL COMMENT 'Agent 名称',
  `description` TEXT NULL COMMENT '描述',
  `type` VARCHAR(50) NOT NULL COMMENT '类型：conversation/tool/analysis/creative/workflow',
  `status` VARCHAR(50) NOT NULL DEFAULT 'draft' COMMENT '状态：active/inactive/error/draft',
  `model_id` BIGINT NULL DEFAULT NULL COMMENT '关联模型 ID（可空；删除模型时置 NULL）',
  `config` JSON NULL COMMENT 'Agent 完整配置（五段：model/prompt/rag/tools/advanced）',
  `success_rate` DECIMAL(5,2) NOT NULL DEFAULT 0.00 COMMENT '成功率（%）',
  `call_count_7d` INT NOT NULL DEFAULT 0 COMMENT '近 7 天调用次数',
  `version` VARCHAR(50) NOT NULL DEFAULT 'v0.1' COMMENT '当前版本号',
  `created_by` VARCHAR(100) NULL DEFAULT NULL COMMENT '创建者',
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  KEY `idx_agents_model_id` (`model_id`),
  KEY `idx_agents_type` (`type`),
  KEY `idx_agents_status` (`status`),
  CONSTRAINT `fk_agents_model_id` FOREIGN KEY (`model_id`) REFERENCES `models` (`id`) ON DELETE SET NULL ON UPDATE CASCADE,
  CONSTRAINT `chk_agents_success_rate` CHECK (`success_rate` >= 0 AND `success_rate` <= 100),
  CONSTRAINT `chk_agents_call_count` CHECK (`call_count_7d` >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='Agent 表';

-- -----------------------------------------------------------------------------
-- 15. agent_versions Agent 版本表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `agent_versions` (
  `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `agent_id` BIGINT NOT NULL COMMENT '所属 Agent ID',
  `version` VARCHAR(50) NOT NULL COMMENT '版本号',
  `config` JSON NULL COMMENT '该版本的配置快照',
  `changelog` VARCHAR(500) NULL DEFAULT NULL COMMENT '变更说明',
  `is_current` TINYINT(1) NOT NULL DEFAULT 0 COMMENT '是否为当前版本：1 是 / 0 否（同一 Agent 至多一个 1，由 Service 保证）',
  `published_by` VARCHAR(100) NULL DEFAULT NULL COMMENT '发布者',
  `published_at` DATETIME NULL DEFAULT NULL COMMENT '发布时间',
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  KEY `idx_agent_versions_agent_current` (`agent_id`, `is_current`),
  CONSTRAINT `fk_agent_versions_agent_id` FOREIGN KEY (`agent_id`) REFERENCES `agents` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `chk_agent_versions_is_current` CHECK (`is_current` IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='Agent 版本表';

-- =============================================================================
-- 三、可选：彻底重建（谨慎使用，会删除全部数据）
-- =============================================================================
-- SET FOREIGN_KEY_CHECKS = 0;
-- DROP TABLE IF EXISTS `agent_versions`;
-- DROP TABLE IF EXISTS `agents`;
-- DROP TABLE IF EXISTS `tools`;
-- DROP TABLE IF EXISTS `segments`;
-- DROP TABLE IF EXISTS `documents`;
-- DROP TABLE IF EXISTS `knowledge_bases`;
-- DROP TABLE IF EXISTS `prompt_versions`;
-- DROP TABLE IF EXISTS `prompts`;
-- DROP TABLE IF EXISTS `models`;
-- DROP TABLE IF EXISTS `model_providers`;
-- DROP TABLE IF EXISTS `role_permissions`;
-- DROP TABLE IF EXISTS `user_roles`;
-- DROP TABLE IF EXISTS `permissions`;
-- DROP TABLE IF EXISTS `roles`;
-- DROP TABLE IF EXISTS `users`;
-- SET FOREIGN_KEY_CHECKS = 1;
