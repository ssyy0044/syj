-- =============================================================================
-- 辰光 Agent 平台 · 数据库建库建表脚本（SQLite 开发期）
-- 文件：docs/design/db/script_sqlite.sql
-- 说明：
--   1. 当前开发阶段本地免 Docker 使用 SQLite（sqlite+aiosqlite:///./chenguang.db），
--      生产/上线环境切换 MySQL，MySQL 脚本见 docs/design/db/script.sql。
--   2. 类型映射：MySQL BIGINT -> SQLite INTEGER PRIMARY KEY AUTOINCREMENT；
--      TINYINT(1) -> BOOLEAN；JSON -> JSON（声明类型亲和性为 NUMERIC，对象/数组文本以 TEXT 值存储）；DATETIME -> DATETIME。
--   3. SQLite 的 updated_at 无 ON UPDATE CURRENT_TIMESTAMP，由 SQLAlchemy 的
--      onupdate=func.now() 维护；本脚本仅设置默认值。
--   4. 共 15 张表：RBAC 5 张 + 业务 10 张。
-- =============================================================================

PRAGMA foreign_keys = ON;

-- -----------------------------------------------------------------------------
-- 1. users 用户表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `users` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `username` VARCHAR(50) NOT NULL,
  `email` VARCHAR(100) NOT NULL,
  `hashed_password` VARCHAR(255) NOT NULL,
  `is_active` BOOLEAN NOT NULL DEFAULT 1,
  `is_superuser` BOOLEAN NOT NULL DEFAULT 0,
  `last_login` DATETIME NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT `uk_users_username` UNIQUE (`username`),
  CONSTRAINT `uk_users_email` UNIQUE (`email`),
  CONSTRAINT `chk_users_is_active` CHECK (`is_active` IN (0, 1)),
  CONSTRAINT `chk_users_is_superuser` CHECK (`is_superuser` IN (0, 1))
);

-- -----------------------------------------------------------------------------
-- 2. roles 角色表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `roles` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `code` VARCHAR(100) NOT NULL,
  `name` VARCHAR(100) NOT NULL,
  `description` VARCHAR(200) NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT `uk_roles_code` UNIQUE (`code`)
);

-- -----------------------------------------------------------------------------
-- 3. permissions 权限表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `permissions` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `code` VARCHAR(100) NOT NULL,
  `name` VARCHAR(100) NOT NULL,
  `description` VARCHAR(200) NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT `uk_permissions_code` UNIQUE (`code`)
);

-- -----------------------------------------------------------------------------
-- 4. user_roles 用户-角色关联表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `user_roles` (
  `user_id` INTEGER NOT NULL,
  `role_id` INTEGER NOT NULL,
  PRIMARY KEY (`user_id`, `role_id`),
  CONSTRAINT `fk_user_roles_user_id` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `fk_user_roles_role_id` FOREIGN KEY (`role_id`) REFERENCES `roles` (`id`) ON DELETE CASCADE ON UPDATE CASCADE
);
CREATE INDEX IF NOT EXISTS `idx_user_roles_role_id` ON `user_roles` (`role_id`);

-- -----------------------------------------------------------------------------
-- 5. role_permissions 角色-权限关联表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `role_permissions` (
  `role_id` INTEGER NOT NULL,
  `permission_id` INTEGER NOT NULL,
  PRIMARY KEY (`role_id`, `permission_id`),
  CONSTRAINT `fk_role_permissions_role_id` FOREIGN KEY (`role_id`) REFERENCES `roles` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `fk_role_permissions_permission_id` FOREIGN KEY (`permission_id`) REFERENCES `permissions` (`id`) ON DELETE CASCADE ON UPDATE CASCADE
);
CREATE INDEX IF NOT EXISTS `idx_role_permissions_permission_id` ON `role_permissions` (`permission_id`);

-- -----------------------------------------------------------------------------
-- 6. model_providers 模型供应商表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `model_providers` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `name` VARCHAR(100) NOT NULL,
  `type` VARCHAR(50) NOT NULL,
  `status` VARCHAR(50) NOT NULL DEFAULT 'disconnected',
  `endpoint` VARCHAR(500) NOT NULL,
  `api_key` TEXT NULL,
  `description` VARCHAR(500) NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS `idx_model_providers_type` ON `model_providers` (`type`);
CREATE INDEX IF NOT EXISTS `idx_model_providers_status` ON `model_providers` (`status`);

-- -----------------------------------------------------------------------------
-- 7. models 大语言模型表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `models` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `name` VARCHAR(100) NOT NULL,
  `model_id` VARCHAR(100) NOT NULL,
  `provider_id` INTEGER NOT NULL,
  `capabilities` VARCHAR(500) NULL,
  `context_length` INTEGER NOT NULL DEFAULT 4096,
  `status` VARCHAR(50) NOT NULL DEFAULT 'available',
  `input_price` DECIMAL(10,6) NOT NULL DEFAULT 0,
  `output_price` DECIMAL(10,6) NOT NULL DEFAULT 0,
  `currency` VARCHAR(10) NOT NULL DEFAULT 'USD',
  `is_default` BOOLEAN NOT NULL DEFAULT 0,
  `description` TEXT NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT `uk_models_model_id` UNIQUE (`model_id`),
  CONSTRAINT `fk_models_provider_id` FOREIGN KEY (`provider_id`) REFERENCES `model_providers` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `chk_models_context_length` CHECK (`context_length` > 0),
  CONSTRAINT `chk_models_prices` CHECK (`input_price` >= 0 AND `output_price` >= 0),
  CONSTRAINT `chk_models_is_default` CHECK (`is_default` IN (0, 1))
);
CREATE INDEX IF NOT EXISTS `idx_models_provider_id` ON `models` (`provider_id`);
CREATE INDEX IF NOT EXISTS `idx_models_status` ON `models` (`status`);
CREATE INDEX IF NOT EXISTS `idx_models_is_default` ON `models` (`is_default`);

-- -----------------------------------------------------------------------------
-- 8. prompts Prompt 模板表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `prompts` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `name` VARCHAR(200) NOT NULL,
  `description` VARCHAR(500) NULL,
  `category` VARCHAR(50) NOT NULL DEFAULT 'general',
  `tags` JSON NULL,
  `content` TEXT NOT NULL,
  `variables` JSON NULL,
  `version` VARCHAR(50) NOT NULL DEFAULT 'v0.1',
  `status` VARCHAR(50) NOT NULL DEFAULT 'draft',
  `created_by` VARCHAR(100) NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT `chk_prompts_tags_json` CHECK (`tags` IS NULL OR json_valid(`tags`)),
  CONSTRAINT `chk_prompts_variables_json` CHECK (`variables` IS NULL OR json_valid(`variables`))
);
CREATE INDEX IF NOT EXISTS `idx_prompts_category` ON `prompts` (`category`);
CREATE INDEX IF NOT EXISTS `idx_prompts_status` ON `prompts` (`status`);
CREATE INDEX IF NOT EXISTS `idx_prompts_created_by` ON `prompts` (`created_by`);

-- -----------------------------------------------------------------------------
-- 9. prompt_versions Prompt 版本表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `prompt_versions` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `prompt_id` INTEGER NOT NULL,
  `version` VARCHAR(50) NOT NULL,
  `content` TEXT NOT NULL,
  `changelog` VARCHAR(500) NULL,
  `is_current` BOOLEAN NOT NULL DEFAULT 0,
  `published_by` VARCHAR(100) NULL,
  `published_at` DATETIME NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT `fk_prompt_versions_prompt_id` FOREIGN KEY (`prompt_id`) REFERENCES `prompts` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `chk_prompt_versions_is_current` CHECK (`is_current` IN (0, 1))
);
CREATE INDEX IF NOT EXISTS `idx_prompt_versions_prompt_current` ON `prompt_versions` (`prompt_id`, `is_current`);

-- -----------------------------------------------------------------------------
-- 10. knowledge_bases 知识库表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `knowledge_bases` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `name` VARCHAR(200) NOT NULL,
  `description` VARCHAR(500) NULL,
  `status` VARCHAR(50) NOT NULL DEFAULT 'empty',
  `document_count` INTEGER NOT NULL DEFAULT 0,
  `segment_count` INTEGER NOT NULL DEFAULT 0,
  `embedding_model` VARCHAR(100) NOT NULL DEFAULT 'text-embedding-ada-002',
  `chunk_method` VARCHAR(20) NOT NULL DEFAULT 'fixed',
  `chunk_size` INTEGER NOT NULL DEFAULT 500,
  `chunk_overlap` INTEGER NOT NULL DEFAULT 50,
  `retrieval_strategy` VARCHAR(20) NOT NULL DEFAULT 'hybrid',
  `top_k` INTEGER NOT NULL DEFAULT 5,
  `similarity_threshold` FLOAT NOT NULL DEFAULT 0.7,
  `created_by` VARCHAR(100) NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT `chk_knowledge_bases_counts` CHECK (`document_count` >= 0 AND `segment_count` >= 0),
  CONSTRAINT `chk_knowledge_bases_chunk` CHECK (`chunk_size` BETWEEN 100 AND 2000 AND `chunk_overlap` BETWEEN 0 AND 500),
  CONSTRAINT `chk_knowledge_bases_top_k` CHECK (`top_k` BETWEEN 1 AND 20),
  CONSTRAINT `chk_knowledge_bases_threshold` CHECK (`similarity_threshold` >= 0 AND `similarity_threshold` <= 1)
);
CREATE INDEX IF NOT EXISTS `idx_knowledge_bases_status` ON `knowledge_bases` (`status`);
CREATE INDEX IF NOT EXISTS `idx_knowledge_bases_created_by` ON `knowledge_bases` (`created_by`);

-- -----------------------------------------------------------------------------
-- 11. documents 知识库文档表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `documents` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `knowledge_base_id` INTEGER NOT NULL,
  `file_name` VARCHAR(500) NOT NULL,
  `file_type` VARCHAR(50) NOT NULL,
  `file_size` VARCHAR(50) NULL,
  `minio_path` VARCHAR(1000) NULL,
  `status` VARCHAR(50) NOT NULL DEFAULT 'pending',
  `segment_count` INTEGER NOT NULL DEFAULT 0,
  `word_count` INTEGER NOT NULL DEFAULT 0,
  `error_message` TEXT NULL,
  `uploaded_by` VARCHAR(100) NULL,
  `processed_at` DATETIME NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT `fk_documents_knowledge_base_id` FOREIGN KEY (`knowledge_base_id`) REFERENCES `knowledge_bases` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `chk_documents_counts` CHECK (`segment_count` >= 0 AND `word_count` >= 0)
);
CREATE INDEX IF NOT EXISTS `idx_documents_kb_status` ON `documents` (`knowledge_base_id`, `status`);

-- -----------------------------------------------------------------------------
-- 12. segments 文档分段表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `segments` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `knowledge_base_id` INTEGER NOT NULL,
  `document_id` INTEGER NOT NULL,
  `position` INTEGER NOT NULL,
  `content` TEXT NOT NULL,
  `word_count` INTEGER NOT NULL DEFAULT 0,
  `token_count` INTEGER NOT NULL DEFAULT 0,
  `hit_count` INTEGER NOT NULL DEFAULT 0,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT `uk_segments_document_position` UNIQUE (`document_id`, `position`),
  CONSTRAINT `fk_segments_knowledge_base_id` FOREIGN KEY (`knowledge_base_id`) REFERENCES `knowledge_bases` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `fk_segments_document_id` FOREIGN KEY (`document_id`) REFERENCES `documents` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `chk_segments_position` CHECK (`position` > 0),
  CONSTRAINT `chk_segments_counts` CHECK (`word_count` >= 0 AND `token_count` >= 0 AND `hit_count` >= 0)
);
CREATE INDEX IF NOT EXISTS `idx_segments_knowledge_base_id` ON `segments` (`knowledge_base_id`);

-- -----------------------------------------------------------------------------
-- 13. tools 工具表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `tools` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `name` VARCHAR(200) NOT NULL,
  `description` TEXT NULL,
  `type` VARCHAR(50) NOT NULL,
  `status` VARCHAR(50) NOT NULL DEFAULT 'disabled',
  `config` JSON NULL,
  `function_definition` JSON NULL,
  `call_count_7d` INTEGER NOT NULL DEFAULT 0,
  `success_rate` DECIMAL(5,2) NOT NULL DEFAULT 0,
  `avg_latency` INTEGER NOT NULL DEFAULT 0,
  `created_by` VARCHAR(100) NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT `uk_tools_name` UNIQUE (`name`),
  CONSTRAINT `chk_tools_success_rate` CHECK (`success_rate` >= 0 AND `success_rate` <= 100),
  CONSTRAINT `chk_tools_counters` CHECK (`call_count_7d` >= 0 AND `avg_latency` >= 0),
  CONSTRAINT `chk_tools_config_json` CHECK (`config` IS NULL OR json_valid(`config`)),
  CONSTRAINT `chk_tools_function_definition_json` CHECK (`function_definition` IS NULL OR json_valid(`function_definition`))
);
CREATE INDEX IF NOT EXISTS `idx_tools_type` ON `tools` (`type`);
CREATE INDEX IF NOT EXISTS `idx_tools_status` ON `tools` (`status`);

-- -----------------------------------------------------------------------------
-- 14. agents Agent 表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `agents` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `name` VARCHAR(200) NOT NULL,
  `description` TEXT NULL,
  `type` VARCHAR(50) NOT NULL,
  `status` VARCHAR(50) NOT NULL DEFAULT 'draft',
  `model_id` INTEGER NULL,
  `config` JSON NULL,
  `success_rate` DECIMAL(5,2) NOT NULL DEFAULT 0,
  `call_count_7d` INTEGER NOT NULL DEFAULT 0,
  `version` VARCHAR(50) NOT NULL DEFAULT 'v0.1',
  `created_by` VARCHAR(100) NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT `fk_agents_model_id` FOREIGN KEY (`model_id`) REFERENCES `models` (`id`) ON DELETE SET NULL ON UPDATE CASCADE,
  CONSTRAINT `chk_agents_success_rate` CHECK (`success_rate` >= 0 AND `success_rate` <= 100),
  CONSTRAINT `chk_agents_call_count` CHECK (`call_count_7d` >= 0),
  CONSTRAINT `chk_agents_config_json` CHECK (`config` IS NULL OR json_valid(`config`))
);
CREATE INDEX IF NOT EXISTS `idx_agents_model_id` ON `agents` (`model_id`);
CREATE INDEX IF NOT EXISTS `idx_agents_type` ON `agents` (`type`);
CREATE INDEX IF NOT EXISTS `idx_agents_status` ON `agents` (`status`);

-- -----------------------------------------------------------------------------
-- 15. agent_versions Agent 版本表
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `agent_versions` (
  `id` INTEGER PRIMARY KEY AUTOINCREMENT,
  `agent_id` INTEGER NOT NULL,
  `version` VARCHAR(50) NOT NULL,
  `config` JSON NULL,
  `changelog` VARCHAR(500) NULL,
  `is_current` BOOLEAN NOT NULL DEFAULT 0,
  `published_by` VARCHAR(100) NULL,
  `published_at` DATETIME NULL,
  `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT `fk_agent_versions_agent_id` FOREIGN KEY (`agent_id`) REFERENCES `agents` (`id`) ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT `chk_agent_versions_is_current` CHECK (`is_current` IN (0, 1)),
  CONSTRAINT `chk_agent_versions_config_json` CHECK (`config` IS NULL OR json_valid(`config`))
);
CREATE INDEX IF NOT EXISTS `idx_agent_versions_agent_current` ON `agent_versions` (`agent_id`, `is_current`);

-- -----------------------------------------------------------------------------
-- 可选：彻底重建（谨慎使用，会删除全部数据）
-- -----------------------------------------------------------------------------
-- PRAGMA foreign_keys = OFF;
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
-- PRAGMA foreign_keys = ON;
