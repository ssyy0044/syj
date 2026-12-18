/* ============================================================
   应用外壳：图标雪碧图、导航、顶栏
   由 app.js 在页面加载后调用 window.renderShell()
   ============================================================ */
(function () {
  var ICONS = {
    home: '<path d="M3 10.5 12 3l9 7.5"/><path d="M5 9.5V21h14V9.5"/><path d="M9.5 21v-6h5v6"/>',
    bot: '<rect x="4" y="7" width="16" height="12" rx="3"/><path d="M12 3v4M2 12v3M22 12v3"/><circle cx="9" cy="12.5" r="1" fill="currentColor" stroke="none"/><circle cx="15" cy="12.5" r="1" fill="currentColor" stroke="none"/><path d="M9.5 16h5"/>',
    layers: '<path d="m12 3 9 5-9 5-9-5 9-5Z"/><path d="m3 12 9 5 9-5"/><path d="m3 16 9 5 9-5"/>',
    server: '<rect x="3" y="4" width="18" height="7" rx="2"/><rect x="3" y="13" width="18" height="7" rx="2"/><path d="M7 7.5h.01M7 16.5h.01"/>',
    spark: '<path d="m12 3 1.7 5.3L19 10l-5.3 1.7L12 17l-1.7-5.3L5 10l5.3-1.7L12 3Z"/><path d="m18.5 15 .7 2.1 2.1.7-2.1.7-.7 2.1-.7-2.1-2.1-.7 2.1-.7.7-2.1Z"/>',
    book: '<path d="M4 5.5A2.5 2.5 0 0 1 6.5 3H20v15H6.5A2.5 2.5 0 0 0 4 20.5v-15Z"/><path d="M4 20.5A2.5 2.5 0 0 0 6.5 23H20v-5"/><path d="M8.5 7.5H16M8.5 11H13"/>',
    wrench: '<path d="M14.6 6.4a4 4 0 0 0-5.3 5.1l-5.8 5.8a1.5 1.5 0 0 0 0 2.1l1.1 1.1a1.5 1.5 0 0 0 2.1 0l5.8-5.8a4 4 0 0 0 5.1-5.3l-2.5 2.5-2.3-.5-.5-2.3 2.3-2.7Z"/>',
    chat: '<path d="M21 11.5a8.5 8.5 0 0 1-12.2 7.6L4 20.5l1.4-4.5A8.5 8.5 0 1 1 21 11.5Z"/><path d="M8.5 11.5h.01M12.5 11.5h.01M16.5 11.5h.01"/>',
    chart: '<path d="M4 4v16h16"/><path d="M8 15v-3M12.5 15V8M17 15v-5"/>',
    gear: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .34 1.87l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.7 1.7 0 0 0-1.87-.34 1.7 1.7 0 0 0-1.03 1.56V21a2 2 0 1 1-4 0v-.09A1.7 1.7 0 0 0 9 19.36a1.7 1.7 0 0 0-1.87.34l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.7 1.7 0 0 0 .34-1.87 1.7 1.7 0 0 0-1.56-1.03H3a2 2 0 1 1 0-4h.09A1.7 1.7 0 0 0 4.64 9a1.7 1.7 0 0 0-.34-1.87l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.7 1.7 0 0 0 1.87.34H9a1.7 1.7 0 0 0 1.03-1.56V3a2 2 0 1 1 4 0v.09a1.7 1.7 0 0 0 1.03 1.56 1.7 1.7 0 0 0 1.87-.34l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.7 1.7 0 0 0-.34 1.87V9a1.7 1.7 0 0 0 1.56 1.03H21a2 2 0 1 1 0 4h-.09a1.7 1.7 0 0 0-1.56 1.03Z"/>',
    users: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/>',
    shield: '<path d="M12 3 4.5 6v5.5c0 4.4 3 7.7 7.5 9.5 4.5-1.8 7.5-5.1 7.5-9.5V6L12 3Z"/><path d="m9 12 2 2 4-4"/>',
    key: '<circle cx="8" cy="15" r="4"/><path d="m10.8 12.2 8.2-8.2M16 7l2.5 2.5M13.5 9.5 16 12"/>',
    clipboard: '<rect x="5" y="4" width="14" height="17" rx="2"/><path d="M9 4V3h6v1M9 10h6M9 14h6M9 18h4"/>',
    bell: '<path d="M18 8a6 6 0 0 0-12 0c0 7-3 8-3 8h18s-3-1-3-8"/><path d="M13.7 21a2 2 0 0 1-3.4 0"/>',
    sliders: '<path d="M4 6h5M13 6h7M4 12h9M17 12h3M4 18h3M11 18h9"/><circle cx="11" cy="6" r="2"/><circle cx="15" cy="12" r="2"/><circle cx="9" cy="18" r="2"/>',
    user: '<circle cx="12" cy="8" r="4"/><path d="M4 21a8 8 0 0 1 16 0"/>',
    logout: '<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><path d="m16 17 5-5-5-5M21 12H9"/>',
    search: '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
    'chevron-down': '<path d="m6 9 6 6 6-6"/>',
    'chevron-right': '<path d="m9 6 6 6-6 6"/>',
    'chevron-left': '<path d="m15 6-6 6 6 6"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    edit: '<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4Z"/>',
    trash: '<path d="M3 6h18M8 6V4h8v2M19 6l-1 14H6L5 6M10 11v5M14 11v5"/>',
    play: '<path d="M7 4v16l13-8L7 4Z"/>',
    stop: '<rect x="6" y="6" width="12" height="12" rx="1.5"/>',
    refresh: '<path d="M21 12a9 9 0 1 1-2.6-6.4"/><path d="M21 3v6h-6"/>',
    download: '<path d="M12 3v12m-5-4 5 5 5-5M5 21h14"/>',
    upload: '<path d="M12 17V5m-5 4 5-5 5 5M5 21h14"/>',
    filter: '<path d="M3 5h18l-7 8v5l-4 2v-7L3 5Z"/>',
    check: '<path d="m5 12.5 4.5 4.5L19 7"/>',
    x: '<path d="M6 6l12 12M18 6 6 18"/>',
    copy: '<rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/>',
    eye: '<path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12Z"/><circle cx="12" cy="12" r="3"/>',
    'arrow-left': '<path d="M19 12H5m6-6-6 6 6 6"/>',
    'arrow-right': '<path d="M5 12h14m-6-6 6 6-6 6"/>',
    clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    star: '<path d="m12 3 2.7 5.6 6.2.9-4.5 4.3 1.1 6.2L12 17.1 6.5 20l1.1-6.2L3.1 9.5l6.2-.9L12 3Z"/>',
    terminal: '<path d="m4 17 6-5-6-5M12 19h8"/>',
    send: '<path d="M22 2 11 13M22 2 15 22l-4-9-9-4 20-7Z"/>',
    info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 8h.01"/>',
    lock: '<rect x="4" y="10" width="16" height="11" rx="2"/><path d="M8 10V7a4 4 0 0 1 8 0v3"/>',
    folder: '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7Z"/>',
    file: '<path d="M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9l-6-6Z"/><path d="M14 3v6h6"/>',
    database: '<ellipse cx="12" cy="5.5" rx="8" ry="3"/><path d="M4 5.5v6c0 1.7 3.6 3 8 3s8-1.3 8-3v-6"/><path d="M4 11.5v6c0 1.7 3.6 3 8 3s8-1.3 8-3v-6"/>',
    activity: '<path d="M3 12h4l2.5-7 5 14L17 12h4"/>',
    zap: '<path d="M13 2 4 14h7l-1 8 9-12h-7l1-8Z"/>',
    globe: '<circle cx="12" cy="12" r="9"/><path d="M3 12h18"/><path d="M12 3a14 14 0 0 1 0 18 14 14 0 0 1 0-18Z"/>',
    external: '<path d="M14 4h6v6M20 4 10 14M19 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1h5"/>',
    menu: '<path d="M4 7h16M4 12h16M4 17h16"/>',
    alert: '<path d="M12 3 2.5 20h19L12 3Z"/><path d="M12 9v5M12 17h.01"/>',
    more: '<circle cx="5" cy="12" r="1.2" fill="currentColor" stroke="none"/><circle cx="12" cy="12" r="1.2" fill="currentColor" stroke="none"/><circle cx="19" cy="12" r="1.2" fill="currentColor" stroke="none"/>',
    code: '<path d="m8 8-4 4 4 4M16 8l4 4-4 4M14 5l-4 14"/>',
    cpu: '<rect x="7" y="7" width="10" height="10" rx="2"/><path d="M9 2v3M15 2v3M9 19v3M15 19v3M2 9h3M2 15h3M19 9h3M19 15h3"/>',
    link: '<path d="M10 13a5 5 0 0 0 7.5.5l2-2a5 5 0 0 0-7-7l-1.2 1.2"/><path d="M14 11a5 5 0 0 0-7.5-.5l-2 2a5 5 0 0 0 7 7l1.2-1.2"/>',
    grid: '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>',
    save: '<path d="M19 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11l5 5v11a2 2 0 0 1-2 2Z"/><path d="M7 3v6h8V3M7 21v-7h10v7"/>'
  };

  var NAV = [
    { key: 'dashboard', label: '工作台', icon: 'home', href: 'dashboard.html' },
    { key: 'agents', label: 'Agent 管理', icon: 'bot', href: 'agents.html' },
    {
      key: 'models-group',
      label: '模型管理',
      icon: 'layers',
      children: [
        { key: 'models', label: '模型列表', href: 'models.html' },
        { key: 'providers', label: '模型供应商', href: 'model-providers.html' }
      ]
    },
    { key: 'prompts', label: 'Prompt 管理', icon: 'spark', href: 'prompts.html' },
    { key: 'knowledge', label: '知识库', icon: 'book', href: 'knowledge.html' },
    { key: 'tools', label: '工具管理', icon: 'wrench', href: 'tools.html' },
    { key: 'conversations', label: '对话日志', icon: 'chat', href: 'conversations.html' },
    {
      key: 'analytics-group',
      label: '数据统计',
      icon: 'chart',
      children: [
        { key: 'analytics-usage', label: '使用统计', href: 'analytics-usage.html' },
        { key: 'analytics-costs', label: '成本分析', href: 'analytics-costs.html' },
        { key: 'analytics-evaluation', label: '效果评估', href: 'analytics-evaluation.html' }
      ]
    },
    {
      key: 'system-group',
      label: '系统管理',
      icon: 'gear',
      children: [
        { key: 'system-users', label: '用户管理', href: 'system-users.html' },
        { key: 'system-roles', label: '角色管理', href: 'system-roles.html' },
        { key: 'system-permissions', label: '权限管理', href: 'system-permissions.html' },
        { key: 'system-api-keys', label: 'API 密钥', href: 'system-api-keys.html' },
        { key: 'system-audit', label: '审计日志', href: 'system-audit.html' },
        { key: 'system-alerts', label: '告警规则', href: 'system-alerts.html' },
        { key: 'system-settings', label: '系统配置', href: 'system-settings.html' }
      ]
    }
  ];

  var PAGES = {
    dashboard: { nav: 'dashboard', crumbs: ['工作台'] },
    agents: { nav: 'agents', crumbs: ['Agent 管理'] },
    'agent-create': { nav: 'agents', crumbs: [['Agent 管理', 'agents.html'], '创建 Agent'] },
    'agent-detail': { nav: 'agents', crumbs: [['Agent 管理', 'agents.html'], 'Agent 详情'] },
    'agent-test': { nav: 'agents', crumbs: [['Agent 管理', 'agents.html'], '对话测试'] },
    'agent-versions': { nav: 'agents', crumbs: [['Agent 管理', 'agents.html'], '版本历史'] },
    'agent-monitor': { nav: 'agents', crumbs: [['Agent 管理', 'agents.html'], '运行监控'] },
    models: { nav: 'models', crumbs: ['模型管理'] },
    'model-create': { nav: 'models', crumbs: [['模型管理', 'models.html'], '添加模型'] },
    'model-providers': { nav: 'providers', crumbs: [['模型管理', 'models.html'], '模型供应商'] },
    'model-test': { nav: 'models', crumbs: [['模型管理', 'models.html'], '模型测试'] },
    prompts: { nav: 'prompts', crumbs: ['Prompt 管理'] },
    'prompt-create': { nav: 'prompts', crumbs: [['Prompt 管理', 'prompts.html'], '创建 Prompt'] },
    'prompt-versions': { nav: 'prompts', crumbs: [['Prompt 管理', 'prompts.html'], '版本历史'] },
    knowledge: { nav: 'knowledge', crumbs: ['知识库'] },
    'knowledge-create': { nav: 'knowledge', crumbs: [['知识库', 'knowledge.html'], '新建知识库'] },
    'knowledge-detail': { nav: 'knowledge', crumbs: [['知识库', 'knowledge.html'], '知识库详情'] },
    'knowledge-documents': { nav: 'knowledge', crumbs: [['知识库', 'knowledge.html'], '文档管理'] },
    'knowledge-segments': { nav: 'knowledge', crumbs: [['知识库', 'knowledge.html'], '分段管理'] },
    'knowledge-test': { nav: 'knowledge', crumbs: [['知识库', 'knowledge.html'], '检索测试'] },
    tools: { nav: 'tools', crumbs: ['工具管理'] },
    'tool-create': { nav: 'tools', crumbs: [['工具管理', 'tools.html'], '注册工具'] },
    'tool-detail': { nav: 'tools', crumbs: [['工具管理', 'tools.html'], '工具详情'] },
    conversations: { nav: 'conversations', crumbs: ['对话日志'] },
    'conversation-detail': { nav: 'conversations', crumbs: [['对话日志', 'conversations.html'], '对话详情'] },
    'analytics-usage': { nav: 'analytics-usage', crumbs: [['数据统计', 'analytics-usage.html'], '使用统计'] },
    'analytics-costs': { nav: 'analytics-costs', crumbs: [['数据统计', 'analytics-costs.html'], '成本分析'] },
    'analytics-evaluation': { nav: 'analytics-evaluation', crumbs: [['数据统计', 'analytics-evaluation.html'], '效果评估'] },
    'system-users': { nav: 'system-users', crumbs: [['系统管理', 'system-users.html'], '用户管理'] },
    'system-roles': { nav: 'system-roles', crumbs: [['系统管理', 'system-roles.html'], '角色管理'] },
    'system-permissions': { nav: 'system-permissions', crumbs: [['系统管理', 'system-permissions.html'], '权限管理'] },
    'system-api-keys': { nav: 'system-api-keys', crumbs: [['系统管理', 'system-api-keys.html'], 'API 密钥'] },
    'system-audit': { nav: 'system-audit', crumbs: [['系统管理', 'system-audit.html'], '审计日志'] },
    'system-alerts': { nav: 'system-alerts', crumbs: [['系统管理', 'system-alerts.html'], '告警规则'] },
    'system-settings': { nav: 'system-settings', crumbs: [['系统管理', 'system-settings.html'], '系统配置'] },
    profile: { nav: null, crumbs: ['个人信息'] },
    settings: { nav: null, crumbs: ['个人设置'] },
    forbidden: { nav: null, crumbs: ['无权限'] }
  };

  function icon(name, cls) {
    return (
      '<svg class="icon ' +
      (cls || '') +
      '" aria-hidden="true"><use href="#i-' +
      name +
      '"></use></svg>'
    );
  }

  function brandMark() {
    return (
      '<svg class="brand-mark" viewBox="0 0 36 36" aria-hidden="true">' +
      '<defs>' +
      '<linearGradient id="bm-g" x1="0" y1="0" x2="1" y2="1">' +
      '<stop offset="0" stop-color="#8fc6e8"/><stop offset="0.55" stop-color="#3a8cc2"/><stop offset="1" stop-color="#1f6493"/>' +
      '</linearGradient>' +
      '</defs>' +
      '<rect width="36" height="36" rx="10" fill="url(#bm-g)"/>' +
      '<path d="M10 24h16" stroke="#ffffff" stroke-width="2.2" stroke-linecap="round" opacity="0.95"/>' +
      '<path d="M12.5 24a5.5 5.5 0 0 1 11 0Z" fill="#ffffff"/>' +
      '<path d="M18 10.5v2.6M10.6 13.4l1.6 1.6M25.4 13.4l-1.6 1.6" stroke="#ffffff" stroke-width="1.8" stroke-linecap="round" opacity="0.85"/>' +
      '<circle cx="18" cy="26.8" r="1" fill="#ffffff" opacity="0.65"/>' +
      '</svg>'
    );
  }

  function renderSprite() {
    var symbols = Object.keys(ICONS)
      .map(function (name) {
        return '<symbol id="i-' + name + '" viewBox="0 0 24 24">' + ICONS[name] + '</symbol>';
      })
      .join('');
    var svg =
      '<svg xmlns="http://www.w3.org/2000/svg" class="svg-sprite" aria-hidden="true">' +
      symbols +
      '</svg>';
    document.body.insertAdjacentHTML('afterbegin', svg);
  }

  function renderSidebar(page, activeNav) {
    var html =
      '<a class="brand" href="dashboard.html" aria-label="辰光 Agent 工作台">' +
      brandMark() +
      '<span><span class="brand-name">辰光 Agent</span><span class="brand-sub">智能体平台</span></span>' +
      '</a>' +
      '<div class="sidebar-rule"></div>' +
      '<nav class="nav-scroll" aria-label="主导航">' +
      '<div class="nav-label">平台</div>';

    NAV.forEach(function (item) {
      if (item.children) {
        var groupActive = item.children.some(function (c) {
          return c.key === activeNav;
        });
        html +=
          '<div class="nav-group' +
          (groupActive ? ' is-open is-active' : '') +
          '" data-nav-group>' +
          '<button type="button" class="nav-item" data-nav-toggle aria-expanded="' +
          (groupActive ? 'true' : 'false') +
          '">' +
          icon(item.icon) +
          '<span>' +
          item.label +
          '</span>' +
          icon('chevron-right', 'nav-chevron') +
          '</button>' +
          '<div class="nav-sub">';
        item.children.forEach(function (c) {
          var active = c.key === activeNav;
          html +=
            '<a class="nav-sub-item' +
            (active ? ' is-active' : '') +
            '" href="' +
            c.href +
            '"' +
            (active ? ' aria-current="page"' : '') +
            '>' +
            c.label +
            '</a>';
        });
        html += '</div></div>';
      } else {
        var isActive = item.key === activeNav;
        html +=
          '<a class="nav-item' +
          (isActive ? ' is-active' : '') +
          '" href="' +
          item.href +
          '"' +
          (isActive ? ' aria-current="page"' : '') +
          '>' +
          icon(item.icon) +
          '<span>' +
          item.label +
          '</span></a>';
      }
    });

    html +=
      '</nav>' +
      '<div class="sidebar-foot">' +
      '<a class="foot-link" href="profile.html">' +
      icon('user') +
      '<span>个人信息</span></a>' +
      '<a class="foot-link" href="settings.html">' +
      icon('sliders') +
      '<span>个人设置</span></a>' +
      '<a class="sidebar-user" href="profile.html">' +
      '<span class="avatar">管</span>' +
      '<span class="sidebar-user-meta"><span class="sidebar-user-name">管理员</span><span class="sidebar-user-role">超级管理员</span></span>' +
      '<span class="env-chip">本地</span>' +
      '</a>' +
      '</div>';

    return html;
  }

  function renderTopbar(meta) {
    var crumbs = meta.crumbs || ['未命名'];
    var crumbHtml = '<a href="dashboard.html">首页</a>';
    crumbs.forEach(function (c, i) {
      crumbHtml += icon('chevron-right', 'sep');
      if (Array.isArray(c)) {
        crumbHtml +=
          '<a href="' + c[1] + '">' + c[0] + '</a>';
      } else {
        var isLast = i === crumbs.length - 1;
        crumbHtml += isLast
          ? '<span class="current">' + c + '</span>'
          : '<span>' + c + '</span>';
      }
    });

    return (
      '<button type="button" class="icon-btn topbar-menu-btn" data-nav-open aria-label="打开导航">' +
      icon('menu') +
      '</button>' +
      '<nav class="crumbs" aria-label="面包屑">' +
      crumbHtml +
      '</nav>' +
      '<div class="topbar-spacer"></div>' +
      '<div class="global-search">' +
      icon('search') +
      '<input type="search" placeholder="搜索 Agent、知识库、工具…" aria-label="全局搜索" data-global-search />' +
      '<kbd>Ctrl K</kbd>' +
      '</div>' +
      '<span class="topbar-status">模型服务正常</span>' +
      '<div class="topbar-divider"></div>' +
      '<div class="dropdown">' +
      '<button type="button" class="icon-btn" data-menu-toggle="notif-menu" aria-label="通知">' +
      icon('bell') +
      '<span class="dot-badge"></span>' +
      '</button>' +
      '<div class="menu menu-lg" id="notif-menu" hidden>' +
      '<div class="menu-head"><strong>通知</strong><span>3 条未读消息</span></div>' +
      '<a class="menu-note" href="system-alerts.html"><span class="dot warn"></span><span>邮件处理 Agent 错误率升至 6.8%，已触发告警规则<time>8 分钟前</time></span></a>' +
      '<a class="menu-note" href="knowledge-detail.html"><span class="dot"></span><span>知识库「产品手册 2026」索引构建完成，共 1,284 个分段<time>26 分钟前</time></span></a>' +
      '<a class="menu-note" href="analytics-costs.html"><span class="dot"></span><span>本月 Token 配额已使用 68%，费用较上月同期增长 12%<time>1 小时前</time></span></a>' +
      '<div class="menu-sep"></div>' +
      '<a class="menu-item" href="system-alerts.html">' + icon('bell') + '查看全部告警</a>' +
      '</div>' +
      '</div>' +
      '<div class="dropdown">' +
      '<button type="button" class="user-trigger" data-menu-toggle="user-menu" aria-label="账户菜单">' +
      '<span class="avatar avatar-sm">管</span>' +
      '<span>管理员</span>' +
      icon('chevron-down') +
      '</button>' +
      '<div class="menu" id="user-menu" hidden>' +
      '<div class="menu-head"><strong>管理员</strong><span>admin@example.com</span></div>' +
      '<a class="menu-item" href="profile.html">' + icon('user') + '个人信息</a>' +
      '<a class="menu-item" href="settings.html">' + icon('sliders') + '个人设置</a>' +
      '<a class="menu-item" href="forbidden.html">' + icon('lock') + '无权限页面演示</a>' +
      '<div class="menu-sep"></div>' +
      '<a class="menu-item danger" href="login.html">' + icon('logout') + '退出登录</a>' +
      '</div>' +
      '</div>'
    );
  }

  window.renderShell = function () {
    var page = document.body.getAttribute('data-page') || '';
    var meta = PAGES[page] || { nav: null, crumbs: ['页面'] };

    renderSprite();

    var sidebar = document.querySelector('[data-sidebar]');
    if (sidebar) {
      sidebar.innerHTML = renderSidebar(page, meta.nav);
    } else {
      var shell = document.getElementById('app-shell');
      if (shell) {
        shell.innerHTML =
          '<aside class="sidebar" data-sidebar></aside>' +
          '<div class="sidebar-scrim" data-nav-close></div>' +
          '<div class="app-main"><header class="topbar"><div class="topbar-inner" data-topbar></div></header><main class="page" id="page-root"></main></div>';
        document.querySelector('[data-sidebar]').innerHTML = renderSidebar(page, meta.nav);
      }
    }

    var topbar = document.querySelector('[data-topbar]');
    if (topbar) {
      topbar.innerHTML = renderTopbar(meta);
    }
  };

  window.__ICON_NAMES__ = Object.keys(ICONS);
})();
