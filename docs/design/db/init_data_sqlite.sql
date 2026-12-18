-- =============================================================================
-- 辰光 Agent 平台 · 初始化数据脚本（SQLite 开发期）
-- 文件：docs/design/db/init_data_sqlite.sql
-- 说明：
--   1. 演示账号：admin / 123456（bcrypt 哈希，is_superuser=1，角色 admin）
--   2. RBAC 种子：内置角色 admin/operator/viewer、49 个权限码、默认授权矩阵（V3 §5.4/§5.5）
--   3. 业务演示数据：5 供应商、10 模型、4 Prompt、3 知识库（4 文档/8 分段）、4 工具、4 Agent
--   4. 使用 INSERT OR IGNORE INTO 保证空库可重复执行（幂等）；先执行 script_sqlite.sql
--      注意：仅建议空库初始化使用；已有库增量同步请按 V3 SEED-01~07 的按 code 幂等逻辑执行，勿直接重跑本脚本（固定 ID 可能错配）
--   5. 权限码参照 V3 §5.4.1 全量目录；通配权限 agent:*/model:*/prompt:*/knowledge:*/tool:* 仅授予 admin
-- =============================================================================

-- ---------- 1. 角色 ----------
INSERT OR IGNORE INTO `roles` (`id`, `code`, `name`, `description`) VALUES (1, 'admin', '管理员', '系统管理员，拥有全部权限');
INSERT OR IGNORE INTO `roles` (`id`, `code`, `name`, `description`) VALUES (2, 'operator', '运营人员', '日常业务操作人员');
INSERT OR IGNORE INTO `roles` (`id`, `code`, `name`, `description`) VALUES (3, 'viewer', '只读用户', '仅可查看各模块');

-- ---------- 2. 权限（49 个） ----------
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (1, 'user:list', '查看用户', '用户列表、搜索、详情、用户角色查询');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (2, 'user:create', '创建用户', '创建用户');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (3, 'user:update', '修改用户', '预留（当前无更新用户接口）');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (4, 'user:delete', '删除用户', '删除用户');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (5, 'user:assign', '分配用户角色', '给用户分配角色');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (6, 'role:list', '查看角色', '角色列表、搜索、详情');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (7, 'role:create', '创建角色', '创建角色');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (8, 'role:update', '修改角色', '更新角色信息');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (9, 'role:delete', '删除角色', '删除角色');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (10, 'role:assign', '分配角色权限', '给角色分配权限');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (11, 'permission:list', '查看权限', '权限列表、搜索、详情');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (12, 'permission:create', '创建权限', '创建权限');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (13, 'permission:update', '修改权限', '更新权限');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (14, 'permission:delete', '删除权限', '删除权限');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (15, 'provider:list', '查看供应商', '供应商列表、详情');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (16, 'provider:create', '创建供应商', '创建供应商');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (17, 'provider:update', '修改供应商', '更新供应商');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (18, 'provider:delete', '删除供应商', '删除供应商');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (19, 'provider:test', '测试供应商连接', '测试连接');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (20, 'model:list', '查看模型', '模型列表、详情');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (21, 'model:create', '添加模型', '创建模型');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (22, 'model:update', '修改模型', '更新模型');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (23, 'model:delete', '删除模型', '删除模型');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (24, 'prompt:list', '查看Prompt', '列表、详情、版本列表');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (25, 'prompt:create', '创建Prompt', '创建');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (26, 'prompt:update', '修改Prompt', '更新');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (27, 'prompt:delete', '删除Prompt', '删除');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (28, 'prompt:publish', '发布Prompt', '发布新版本、回滚版本');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (29, 'knowledge:list', '查看知识库', '知识库列表/详情、文档列表、分段列表、文档分段');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (30, 'knowledge:create', '创建知识库', '创建知识库');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (31, 'knowledge:update', '修改知识库', '更新知识库、更新分段/检索配置、编辑分段');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (32, 'knowledge:delete', '删除知识库及内容', '删除知识库、删除文档、删除分段');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (33, 'knowledge:upload', '上传/重试文档', '上传文档、重试失败文档');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (34, 'knowledge:retrieve', '检索测试', '检索测试');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (35, 'tool:list', '查看工具', '列表、详情');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (36, 'tool:create', '注册工具', '创建工具');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (37, 'tool:update', '修改/启停工具', '更新工具、启用工具、禁用工具');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (38, 'tool:delete', '删除工具', '删除工具');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (39, 'tool:test', '测试工具', '调用工具测试');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (40, 'agent:list', '查看Agent', '列表、详情、版本列表');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (41, 'agent:create', '创建Agent', '创建Agent');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (42, 'agent:update', '修改/启停Agent', '更新Agent、启动Agent、停止Agent');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (43, 'agent:delete', '删除Agent', '删除Agent');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (44, 'agent:publish', '发布/回滚Agent', '发布版本、回滚版本');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (45, 'agent:*', 'Agent管理', 'Agent 的增删改查与版本管理');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (46, 'model:*', '模型管理', '模型模块全部操作');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (47, 'prompt:*', 'Prompt管理', 'Prompt 模块全部操作');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (48, 'knowledge:*', '知识库管理', '知识库模块全部操作');
INSERT OR IGNORE INTO `permissions` (`id`, `code`, `name`, `description`) VALUES (49, 'tool:*', '工具管理', '工具模块全部操作');

-- ---------- 3. 演示管理员用户（admin / 123456） ----------
INSERT OR IGNORE INTO `users` (`id`, `username`, `email`, `hashed_password`, `is_active`, `is_superuser`) VALUES (1, 'admin', 'admin@example.com', '$2b$12$uiQ0g.wnvNxjs93BkSm9fOxDkMbP/qfF/GgGjsHFEDqavGzISs45G', 1, 1);

-- ---------- 4. 用户-角色关联 ----------
INSERT OR IGNORE INTO `user_roles` (`user_id`, `role_id`) VALUES (1, 1);

-- ---------- 5. 角色-权限关联（默认授权矩阵） ----------
-- admin: 全部权限（含通配码）
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 1);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 2);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 3);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 4);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 5);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 6);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 7);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 8);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 9);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 10);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 11);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 12);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 13);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 14);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 15);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 16);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 17);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 18);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 19);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 20);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 21);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 22);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 23);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 24);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 25);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 26);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 27);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 28);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 29);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 30);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 31);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 32);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 33);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 34);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 35);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 36);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 37);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 38);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 39);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 40);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 41);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 42);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 43);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 44);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 45);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 46);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 47);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 48);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (1, 49);
-- operator: 业务模块可增改/发布（不可删除），用户/角色/权限/供应商/模型只读
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 1);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 6);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 11);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 15);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 20);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 24);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 25);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 26);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 28);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 29);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 30);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 31);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 33);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 34);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 35);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 36);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 37);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 39);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 40);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 41);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 42);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (2, 44);
-- viewer: 仅 *:list 只读权限
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (3, 1);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (3, 6);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (3, 11);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (3, 15);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (3, 20);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (3, 24);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (3, 29);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (3, 35);
INSERT OR IGNORE INTO `role_permissions` (`role_id`, `permission_id`) VALUES (3, 40);

-- ---------- 6. 模型供应商 ----------
INSERT OR IGNORE INTO `model_providers` (`id`, `name`, `type`, `status`, `endpoint`, `api_key`, `description`) VALUES (1, 'OpenAI', 'openai', 'connected', 'https://api.openai.com/v1', 'sk-demo-openai-key', 'OpenAI 官方 API，支持 GPT-4o 等模型');
INSERT OR IGNORE INTO `model_providers` (`id`, `name`, `type`, `status`, `endpoint`, `api_key`, `description`) VALUES (2, 'Anthropic', 'anthropic', 'connected', 'https://api.anthropic.com', 'sk-ant-demo-key', 'Anthropic Claude 系列模型');
INSERT OR IGNORE INTO `model_providers` (`id`, `name`, `type`, `status`, `endpoint`, `api_key`, `description`) VALUES (3, '阿里云通义千问', 'aliyun', 'connected', 'https://dashscope.aliyuncs.com/compatible-mode/v1', 'sk-demo-aliyun-key', '阿里云通义千问大模型服务');
INSERT OR IGNORE INTO `model_providers` (`id`, `name`, `type`, `status`, `endpoint`, `api_key`, `description`) VALUES (4, '智谱AI', 'custom', 'connected', 'https://open.bigmodel.cn/api/paas/v4', 'sk-demo-zhipu-key', '智谱 AI GLM 系列模型');
INSERT OR IGNORE INTO `model_providers` (`id`, `name`, `type`, `status`, `endpoint`, `api_key`, `description`) VALUES (5, 'DeepSeek', 'custom', 'connected', 'https://api.deepseek.com', 'sk-demo-deepseek-key', '深度求索 DeepSeek 大模型');

-- ---------- 7. 大语言模型 ----------
INSERT OR IGNORE INTO `models` (`id`, `name`, `model_id`, `provider_id`, `capabilities`, `context_length`, `status`, `input_price`, `output_price`, `currency`, `is_default`, `description`) VALUES (1, 'GPT-4o', 'gpt-4o', 1, 'function_call,vision,streaming', 128000, 'available', 5.0, 15.0, 'USD', 1, 'OpenAI 旗舰多模态模型，支持视觉与工具调用');
INSERT OR IGNORE INTO `models` (`id`, `name`, `model_id`, `provider_id`, `capabilities`, `context_length`, `status`, `input_price`, `output_price`, `currency`, `is_default`, `description`) VALUES (2, 'GPT-4o Mini', 'gpt-4o-mini', 1, 'function_call,streaming', 128000, 'available', 0.15, 0.6, 'USD', 0, '轻量高效，适合日常对话与简单任务');
INSERT OR IGNORE INTO `models` (`id`, `name`, `model_id`, `provider_id`, `capabilities`, `context_length`, `status`, `input_price`, `output_price`, `currency`, `is_default`, `description`) VALUES (3, 'Claude 3.5 Sonnet', 'claude-3-5-sonnet-20241022', 2, 'function_call,streaming', 200000, 'available', 3.0, 15.0, 'USD', 0, 'Anthropic 新一代主力模型，长上下文表现优秀');
INSERT OR IGNORE INTO `models` (`id`, `name`, `model_id`, `provider_id`, `capabilities`, `context_length`, `status`, `input_price`, `output_price`, `currency`, `is_default`, `description`) VALUES (4, 'Claude 3.5 Haiku', 'claude-3-5-haiku-20241022', 2, 'streaming', 200000, 'available', 0.8, 4.0, 'USD', 0, 'Anthropic 轻量快速模型');
INSERT OR IGNORE INTO `models` (`id`, `name`, `model_id`, `provider_id`, `capabilities`, `context_length`, `status`, `input_price`, `output_price`, `currency`, `is_default`, `description`) VALUES (5, '通义千问 Qwen-Max', 'qwen-max', 3, 'function_call,streaming', 32000, 'available', 0.8, 2.0, 'USD', 0, '阿里云旗舰推理模型');
INSERT OR IGNORE INTO `models` (`id`, `name`, `model_id`, `provider_id`, `capabilities`, `context_length`, `status`, `input_price`, `output_price`, `currency`, `is_default`, `description`) VALUES (6, '通义千问 Qwen-Plus', 'qwen-plus', 3, 'function_call,streaming', 128000, 'available', 0.28, 0.92, 'USD', 0, '通义千问高性价比模型');
INSERT OR IGNORE INTO `models` (`id`, `name`, `model_id`, `provider_id`, `capabilities`, `context_length`, `status`, `input_price`, `output_price`, `currency`, `is_default`, `description`) VALUES (7, '智谱 GLM-4', 'glm-4', 4, 'function_call,streaming', 128000, 'available', 1.0, 1.0, 'USD', 0, '智谱 AI 通用大模型');
INSERT OR IGNORE INTO `models` (`id`, `name`, `model_id`, `provider_id`, `capabilities`, `context_length`, `status`, `input_price`, `output_price`, `currency`, `is_default`, `description`) VALUES (8, '智谱 GLM-4-Flash', 'glm-4-flash', 4, 'streaming', 128000, 'available', 0.05, 0.05, 'USD', 0, '智谱免费轻量模型');
INSERT OR IGNORE INTO `models` (`id`, `name`, `model_id`, `provider_id`, `capabilities`, `context_length`, `status`, `input_price`, `output_price`, `currency`, `is_default`, `description`) VALUES (9, 'DeepSeek Chat', 'deepseek-chat', 5, 'function_call,streaming', 64000, 'available', 0.05, 0.28, 'USD', 0, 'DeepSeek 通用对话模型');
INSERT OR IGNORE INTO `models` (`id`, `name`, `model_id`, `provider_id`, `capabilities`, `context_length`, `status`, `input_price`, `output_price`, `currency`, `is_default`, `description`) VALUES (10, 'DeepSeek Coder', 'deepseek-coder', 5, 'function_call,streaming', 128000, 'available', 0.14, 0.28, 'USD', 0, 'DeepSeek 代码生成专用模型');

-- ---------- 8. Prompt 模板与版本 ----------
INSERT OR IGNORE INTO `prompts` (`id`, `name`, `description`, `category`, `tags`, `content`, `variables`, `version`, `status`, `created_by`) VALUES (1, '智能客服助手', '通用智能客服系统提示词', 'customer_service', '["客服", "问答", "通用"]', '你是一位专业、耐心的智能客服助手。
请遵循以下原则：
1. 始终使用礼貌、友好的语气回复用户。
2. 当不确定答案时，诚实告知并建议联系人工客服。
3. 优先使用知识库中的信息回答，不要编造事实。
4. 回复简洁明了，避免长篇大论。

用户问题：{{question}}', '[{"name": "question", "description": "用户提出的问题", "type": "string"}]', 'v1.0', 'published', 'admin');
INSERT OR IGNORE INTO `prompt_versions` (`id`, `prompt_id`, `version`, `content`, `changelog`, `is_current`, `published_by`, `published_at`) VALUES (1, 1, 'v1.0', '你是一位专业、耐心的智能客服助手。
请遵循以下原则：
1. 始终使用礼貌、友好的语气回复用户。
2. 当不确定答案时，诚实告知并建议联系人工客服。
3. 优先使用知识库中的信息回答，不要编造事实。
4. 回复简洁明了，避免长篇大论。

用户问题：{{question}}', '初始版本', 1, 'admin', CURRENT_TIMESTAMP);
INSERT OR IGNORE INTO `prompts` (`id`, `name`, `description`, `category`, `tags`, `content`, `variables`, `version`, `status`, `created_by`) VALUES (2, '代码审查专家', '对代码进行专业审查并给出改进建议', 'development', '["代码", "审查", "开发"]', '你是一位资深代码审查专家。请对以下代码进行审查：

代码：
```{{language}}
{{code}}
```

请从以下维度分析：
1. 正确性：是否存在逻辑错误或边界问题
2. 性能：是否有可优化的空间
3. 安全性：是否存在潜在安全隐患
4. 可读性：命名、结构是否清晰
5. 给出具体改进建议', '[{"name": "language", "description": "编程语言", "type": "string"}, {"name": "code", "description": "待审查的代码", "type": "text"}]', 'v1.0', 'published', 'admin');
INSERT OR IGNORE INTO `prompt_versions` (`id`, `prompt_id`, `version`, `content`, `changelog`, `is_current`, `published_by`, `published_at`) VALUES (2, 2, 'v1.0', '你是一位资深代码审查专家。请对以下代码进行审查：

代码：
```{{language}}
{{code}}
```

请从以下维度分析：
1. 正确性：是否存在逻辑错误或边界问题
2. 性能：是否有可优化的空间
3. 安全性：是否存在潜在安全隐患
4. 可读性：命名、结构是否清晰
5. 给出具体改进建议', '初始版本', 1, 'admin', CURRENT_TIMESTAMP);
INSERT OR IGNORE INTO `prompts` (`id`, `name`, `description`, `category`, `tags`, `content`, `variables`, `version`, `status`, `created_by`) VALUES (3, '文案润色助手', '润色和优化中文文案', 'writing', '["文案", "润色", "中文"]', '你是一位资深中文文案编辑。请对以下文案进行润色优化：

原文：
{{text}}

要求：
- 保持原意不变
- 语言更流畅、专业
- 突出核心卖点
- 控制在 {{max_length}} 字以内', '[{"name": "text", "description": "原始文案", "type": "text"}, {"name": "max_length", "description": "最大字数", "type": "number"}]', 'v1.0', 'published', 'admin');
INSERT OR IGNORE INTO `prompt_versions` (`id`, `prompt_id`, `version`, `content`, `changelog`, `is_current`, `published_by`, `published_at`) VALUES (3, 3, 'v1.0', '你是一位资深中文文案编辑。请对以下文案进行润色优化：

原文：
{{text}}

要求：
- 保持原意不变
- 语言更流畅、专业
- 突出核心卖点
- 控制在 {{max_length}} 字以内', '初始版本', 1, 'admin', CURRENT_TIMESTAMP);
INSERT OR IGNORE INTO `prompts` (`id`, `name`, `description`, `category`, `tags`, `content`, `variables`, `version`, `status`, `created_by`) VALUES (4, '多语言翻译', '将文本翻译为指定语言', 'translation', '["翻译", "多语言"]', '你是一位专业翻译。请将以下文本翻译为 {{target_language}}。
要求：
- 准确传达原意
- 符合目标语言表达习惯
- 保留专业术语

原文：
{{text}}', '[{"name": "target_language", "description": "目标语言", "type": "string"}, {"name": "text", "description": "待翻译文本", "type": "text"}]', 'v1.0', 'draft', 'admin');
INSERT OR IGNORE INTO `prompt_versions` (`id`, `prompt_id`, `version`, `content`, `changelog`, `is_current`, `published_by`, `published_at`) VALUES (4, 4, 'v1.0', '你是一位专业翻译。请将以下文本翻译为 {{target_language}}。
要求：
- 准确传达原意
- 符合目标语言表达习惯
- 保留专业术语

原文：
{{text}}', '初始版本', 1, 'admin', CURRENT_TIMESTAMP);

-- ---------- 9. 知识库、文档与分段 ----------
INSERT OR IGNORE INTO `knowledge_bases` (`id`, `name`, `description`, `status`, `document_count`, `segment_count`, `embedding_model`, `chunk_method`, `chunk_size`, `chunk_overlap`, `retrieval_strategy`, `top_k`, `similarity_threshold`, `created_by`) VALUES (1, '产品帮助中心', '产品使用文档、常见问题与操作指南', 'ready', 2, 4, 'text-embedding-ada-002', 'paragraph', 500, 50, 'hybrid', 5, 0.7, 'admin');
INSERT OR IGNORE INTO `documents` (`id`, `knowledge_base_id`, `file_name`, `file_type`, `file_size`, `minio_path`, `status`, `segment_count`, `word_count`, `error_message`, `uploaded_by`, `processed_at`) VALUES (1, 1, '快速入门指南.md', 'md', '4.2 KB', '1/快速入门指南.md', 'completed', 2, 320, NULL, 'admin', CURRENT_TIMESTAMP);
INSERT OR IGNORE INTO `segments` (`id`, `knowledge_base_id`, `document_id`, `position`, `content`, `word_count`, `token_count`, `hit_count`) VALUES (1, 1, 1, 1, '辰光Agent平台是一个一站式 AI Agent 管理平台，支持模型管理、Prompt 编排、知识库 RAG、工具调用和 Agent 版本发布。登录后，管理员可在左侧导航栏进入各模块。', 92, 46, 7);
INSERT OR IGNORE INTO `segments` (`id`, `knowledge_base_id`, `document_id`, `position`, `content`, `word_count`, `token_count`, `hit_count`) VALUES (2, 1, 1, 2, '快速创建第一个 Agent：进入「Agent 管理」点击「新建」，填写名称、选择绑定模型和知识库，配置系统提示词后保存即可。发布版本后可在对话测试中体验效果。', 79, 39, 4);
INSERT OR IGNORE INTO `documents` (`id`, `knowledge_base_id`, `file_name`, `file_type`, `file_size`, `minio_path`, `status`, `segment_count`, `word_count`, `error_message`, `uploaded_by`, `processed_at`) VALUES (2, 1, '常见问题FAQ.md', 'md', '2.8 KB', '1/常见问题FAQ.md', 'completed', 2, 280, NULL, 'admin', CURRENT_TIMESTAMP);
INSERT OR IGNORE INTO `segments` (`id`, `knowledge_base_id`, `document_id`, `position`, `content`, `word_count`, `token_count`, `hit_count`) VALUES (3, 1, 2, 1, '如何重置密码？管理员可在「用户管理」中对指定用户执行重置密码操作，重置后密码为 123456，建议用户首次登录后修改。', 59, 29, 7);
INSERT OR IGNORE INTO `segments` (`id`, `knowledge_base_id`, `document_id`, `position`, `content`, `word_count`, `token_count`, `hit_count`) VALUES (4, 1, 2, 2, '知识库支持哪些文件格式？目前支持 TXT、Markdown、PDF、DOCX、HTML、CSV 六种格式，单个文件建议不超过 10MB。', 68, 34, 4);
INSERT OR IGNORE INTO `knowledge_bases` (`id`, `name`, `description`, `status`, `document_count`, `segment_count`, `embedding_model`, `chunk_method`, `chunk_size`, `chunk_overlap`, `retrieval_strategy`, `top_k`, `similarity_threshold`, `created_by`) VALUES (2, '公司规章制度', '公司内部制度、考勤、报销等规范文档', 'ready', 1, 2, 'text-embedding-ada-002', 'fixed', 500, 50, 'vector', 3, 0.75, 'admin');
INSERT OR IGNORE INTO `documents` (`id`, `knowledge_base_id`, `file_name`, `file_type`, `file_size`, `minio_path`, `status`, `segment_count`, `word_count`, `error_message`, `uploaded_by`, `processed_at`) VALUES (3, 2, '员工考勤制度.pdf', 'pdf', '156 KB', '2/员工考勤制度.pdf', 'completed', 2, 410, NULL, 'admin', CURRENT_TIMESTAMP);
INSERT OR IGNORE INTO `segments` (`id`, `knowledge_base_id`, `document_id`, `position`, `content`, `word_count`, `token_count`, `hit_count`) VALUES (5, 2, 3, 1, '公司实行标准工时制，工作日为周一至周五，上午 9:00 至下午 18:00，午休 12:00-13:30。迟到 30 分钟以内扣半天年假，超过 30 分钟计旷工半天。', 83, 41, 7);
INSERT OR IGNORE INTO `segments` (`id`, `knowledge_base_id`, `document_id`, `position`, `content`, `word_count`, `token_count`, `hit_count`) VALUES (6, 2, 3, 2, '报销流程：员工在 OA 系统提交报销单，附发票原件照片，经部门主管审批后转交财务复核，一般 5 个工作日内到账。单次报销超过 5000 元需总监加签。', 75, 37, 4);
INSERT OR IGNORE INTO `knowledge_bases` (`id`, `name`, `description`, `status`, `document_count`, `segment_count`, `embedding_model`, `chunk_method`, `chunk_size`, `chunk_overlap`, `retrieval_strategy`, `top_k`, `similarity_threshold`, `created_by`) VALUES (3, '技术知识库', '研发团队技术文档、架构设计与最佳实践', 'indexing', 1, 2, 'text-embedding-ada-002', 'sentence', 300, 30, 'hybrid', 5, 0.7, 'admin');
INSERT OR IGNORE INTO `documents` (`id`, `knowledge_base_id`, `file_name`, `file_type`, `file_size`, `minio_path`, `status`, `segment_count`, `word_count`, `error_message`, `uploaded_by`, `processed_at`) VALUES (4, 3, '后端架构设计.md', 'md', '6.5 KB', '3/后端架构设计.md', 'completed', 2, 580, NULL, 'admin', CURRENT_TIMESTAMP);
INSERT OR IGNORE INTO `segments` (`id`, `knowledge_base_id`, `document_id`, `position`, `content`, `word_count`, `token_count`, `hit_count`) VALUES (7, 3, 4, 1, '后端采用 FastAPI + SQLAlchemy 2.0 异步架构，按模块划分 model/schema/repository/service/api 五层结构。数据库支持 MySQL 8.4，缓存使用 Redis，对象存储使用 MinIO。', 122, 61, 7);
INSERT OR IGNORE INTO `segments` (`id`, `knowledge_base_id`, `document_id`, `position`, `content`, `word_count`, `token_count`, `hit_count`) VALUES (8, 3, 4, 2, '认证采用 JWT Bearer Token，登录态与验证码存储于 Redis。接口统一返回 ResponseSchema 结构 {code, message, data}，业务异常通过 BizException 抛出。', 109, 54, 4);

-- ---------- 10. 工具 ----------
INSERT OR IGNORE INTO `tools` (`id`, `name`, `description`, `type`, `status`, `config`, `function_definition`, `call_count_7d`, `success_rate`, `avg_latency`, `created_by`) VALUES (1, '天气查询', '查询指定城市的实时天气信息', 'http_api', 'enabled', '{"method": "GET", "url": "https://api.weather.example.com/current", "headers": {"X-API-Key": "demo-key"}}', '{"name": "get_weather", "description": "查询指定城市的天气", "parameters": {"type": "object", "properties": {"city": {"type": "string", "description": "城市名称，如 北京"}}, "required": ["city"]}}', 128, 98.5, 230, 'admin');
INSERT OR IGNORE INTO `tools` (`id`, `name`, `description`, `type`, `status`, `config`, `function_definition`, `call_count_7d`, `success_rate`, `avg_latency`, `created_by`) VALUES (2, '网络搜索', '调用搜索引擎获取最新信息', 'http_api', 'enabled', '{"method": "POST", "url": "https://api.search.example.com/v1/search"}', '{"name": "web_search", "description": "搜索互联网信息", "parameters": {"type": "object", "properties": {"query": {"type": "string", "description": "搜索关键词"}, "num": {"type": "integer", "description": "返回结果数", "default": 5}}, "required": ["query"]}}', 356, 95.2, 480, 'admin');
INSERT OR IGNORE INTO `tools` (`id`, `name`, `description`, `type`, `status`, `config`, `function_definition`, `call_count_7d`, `success_rate`, `avg_latency`, `created_by`) VALUES (3, '计算器', '执行数学表达式计算', 'builtin', 'enabled', '{"precision": 10}', '{"name": "calculator", "description": "计算数学表达式", "parameters": {"type": "object", "properties": {"expression": {"type": "string", "description": "数学表达式，如 2+3*4"}}, "required": ["expression"]}}', 89, 99.8, 12, 'admin');
INSERT OR IGNORE INTO `tools` (`id`, `name`, `description`, `type`, `status`, `config`, `function_definition`, `call_count_7d`, `success_rate`, `avg_latency`, `created_by`) VALUES (4, '代码执行器', '在沙箱环境中执行 Python 代码并返回结果', 'builtin', 'disabled', '{"timeout": 30, "memory_limit": "512M"}', '{"name": "run_code", "description": "执行 Python 代码", "parameters": {"type": "object", "properties": {"code": {"type": "string", "description": "Python 代码"}}, "required": ["code"]}}', 0, 0.0, 0, 'admin');

-- ---------- 11. Agent 与版本 ----------
INSERT OR IGNORE INTO `agents` (`id`, `name`, `description`, `type`, `status`, `model_id`, `config`, `success_rate`, `call_count_7d`, `version`, `created_by`) VALUES (1, '智能客服助手', '基于知识库的智能客服，回答产品使用问题', 'conversation', 'active', 1, '{"system_prompt": "你是辰光Agent平台的智能客服助手，请基于知识库回答用户问题。", "temperature": 0.7, "max_tokens": 2048, "knowledge_base": "产品帮助中心"}', 96.8, 1240, 'v1.2', 'admin');
INSERT OR IGNORE INTO `agent_versions` (`id`, `agent_id`, `version`, `config`, `changelog`, `is_current`, `published_by`, `published_at`) VALUES (1, 1, 'v1.2', '{"system_prompt": "你是辰光Agent平台的智能客服助手，请基于知识库回答用户问题。", "temperature": 0.7, "max_tokens": 2048, "knowledge_base": "产品帮助中心"}', '初始发布版本', 1, 'admin', CURRENT_TIMESTAMP);
INSERT OR IGNORE INTO `agents` (`id`, `name`, `description`, `type`, `status`, `model_id`, `config`, `success_rate`, `call_count_7d`, `version`, `created_by`) VALUES (2, '代码审查助手', '自动审查代码质量并给出改进建议', 'analysis', 'active', 9, '{"system_prompt": "你是资深代码审查专家，从正确性、性能、安全、可读性维度审查代码。", "temperature": 0.3, "max_tokens": 4096}', 92.3, 568, 'v1.0', 'admin');
INSERT OR IGNORE INTO `agent_versions` (`id`, `agent_id`, `version`, `config`, `changelog`, `is_current`, `published_by`, `published_at`) VALUES (2, 2, 'v1.0', '{"system_prompt": "你是资深代码审查专家，从正确性、性能、安全、可读性维度审查代码。", "temperature": 0.3, "max_tokens": 4096}', '初始发布版本', 1, 'admin', CURRENT_TIMESTAMP);
INSERT OR IGNORE INTO `agents` (`id`, `name`, `description`, `type`, `status`, `model_id`, `config`, `success_rate`, `call_count_7d`, `version`, `created_by`) VALUES (3, '营销文案生成器', '根据产品信息生成营销推广文案', 'creative', 'active', 6, '{"system_prompt": "你是资深营销文案编辑，擅长撰写吸引人的产品推广文案。", "temperature": 0.9, "max_tokens": 1500}', 88.5, 320, 'v1.1', 'admin');
INSERT OR IGNORE INTO `agent_versions` (`id`, `agent_id`, `version`, `config`, `changelog`, `is_current`, `published_by`, `published_at`) VALUES (3, 3, 'v1.1', '{"system_prompt": "你是资深营销文案编辑，擅长撰写吸引人的产品推广文案。", "temperature": 0.9, "max_tokens": 1500}', '初始发布版本', 1, 'admin', CURRENT_TIMESTAMP);
INSERT OR IGNORE INTO `agents` (`id`, `name`, `description`, `type`, `status`, `model_id`, `config`, `success_rate`, `call_count_7d`, `version`, `created_by`) VALUES (4, '数据分析助手', '帮助分析数据并生成可视化报告建议', 'analysis', 'draft', 3, '{"system_prompt": "你是数据分析专家，能够解读数据并给出业务洞察。", "temperature": 0.5, "max_tokens": 3000}', 0.0, 0, 'v0.1', 'admin');
INSERT OR IGNORE INTO `agent_versions` (`id`, `agent_id`, `version`, `config`, `changelog`, `is_current`, `published_by`, `published_at`) VALUES (4, 4, 'v0.1', '{"system_prompt": "你是数据分析专家，能够解读数据并给出业务洞察。", "temperature": 0.5, "max_tokens": 3000}', '初始发布版本', 1, 'admin', CURRENT_TIMESTAMP);

-- 说明：若需重置自增序列，MySQL 可执行 ALTER TABLE ... AUTO_INCREMENT=...；SQLite 首次插入显式 ID 后序列自动对齐。
