/* ============================================================
   原型交互脚本：导航、菜单、弹窗、标签页、筛选、演示动作
   ============================================================ */
(function () {
  'use strict';

  if (typeof window.renderShell === 'function') {
    window.renderShell();
  }

  function $(sel, root) {
    return (root || document).querySelector(sel);
  }

  function $all(sel, root) {
    return Array.prototype.slice.call((root || document).querySelectorAll(sel));
  }

  function icon(name) {
    return (
      '<svg class="icon" aria-hidden="true"><use href="#i-' + name + '"></use></svg>'
    );
  }

  /* ---------------- Toast ---------------- */
  var toastRoot = $('#toast-root');
  if (!toastRoot) {
    toastRoot = document.createElement('div');
    toastRoot.id = 'toast-root';
    toastRoot.className = 'toast-root';
    toastRoot.setAttribute('aria-live', 'polite');
    document.body.appendChild(toastRoot);
  }

  var TOAST_ICON = {
    success: 'check',
    warn: 'alert',
    info: 'info'
  };

  window.toast = function (message, type) {
    var kind = type || 'success';
    var el = document.createElement('div');
    el.className = 'toast ' + kind;
    el.innerHTML = icon(TOAST_ICON[kind] || 'check') + '<span>' + message + '</span>';
    toastRoot.appendChild(el);
    window.setTimeout(function () {
      el.classList.add('is-leaving');
      window.setTimeout(function () {
        el.remove();
      }, 220);
    }, 2600);
  };

  var toastEl = document.querySelector('[data-toast]');

  /* ---------------- 侧边导航 ---------------- */
  document.addEventListener('click', function (e) {
    var toggle = e.target.closest('[data-nav-toggle]');
    if (toggle) {
      var group = toggle.closest('[data-nav-group]');
      if (group) {
        var open = group.classList.toggle('is-open');
        toggle.setAttribute('aria-expanded', open ? 'true' : 'false');
      }
      return;
    }
    if (e.target.closest('[data-nav-open]')) {
      document.body.classList.add('nav-open');
      return;
    }
    if (e.target.closest('[data-nav-close]')) {
      document.body.classList.remove('nav-open');
      return;
    }
    var navLink = e.target.closest('.sidebar a');
    if (navLink && !navLink.getAttribute('href').startsWith('#')) {
      document.body.classList.remove('nav-open');
    }
  });

  /* ---------------- 下拉菜单 ---------------- */
  function closeMenus(except) {
    $all('.menu').forEach(function (m) {
      if (m !== except) m.hidden = true;
    });
  }

  document.addEventListener('click', function (e) {
    var trigger = e.target.closest('[data-menu-toggle]');
    if (trigger) {
      e.stopPropagation();
      var menu = document.getElementById(trigger.getAttribute('data-menu-toggle'));
      if (menu) {
        var willOpen = menu.hidden;
        closeMenus(menu);
        menu.hidden = !willOpen;
      }
      return;
    }
    if (!e.target.closest('.menu')) {
      closeMenus(null);
    }
  });

  /* ---------------- 弹窗 ---------------- */
  function openModal(layer) {
    layer.hidden = false;
    document.body.style.overflow = 'hidden';
    var focusable = layer.querySelector('input:not([type="hidden"]), textarea, select, button');
    if (focusable) window.setTimeout(function () { focusable.focus(); }, 40);
  }

  function closeModal(layer) {
    layer.hidden = true;
    if (!document.querySelector('.modal-layer:not([hidden])')) {
      document.body.style.overflow = '';
    }
  }

  document.addEventListener('click', function (e) {
    var opener = e.target.closest('[data-modal-open]');
    if (opener) {
      var id = opener.getAttribute('data-modal-open').replace(/^#/, '');
      var layer = document.getElementById(id);
      if (layer) openModal(layer);
      return;
    }
    if (e.target.closest('[data-modal-close]')) {
      var l = e.target.closest('.modal-layer');
      if (l) closeModal(l);
      return;
    }
    if (e.target.classList && e.target.classList.contains('modal-backdrop')) {
      closeModal(e.target.closest('.modal-layer'));
    }
  });

  document.addEventListener('keydown', function (e) {
    if (e.key === 'Escape') {
      var open = $all('.modal-layer').filter(function (l) { return !l.hidden; }).pop();
      if (open) closeModal(open);
      closeMenus(null);
    }
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
      var gs = $('[data-global-search]');
      if (gs) {
        e.preventDefault();
        gs.focus();
        gs.select();
      }
    }
  });

  var globalSearch = $('[data-global-search]');
  if (globalSearch) {
    globalSearch.addEventListener('keydown', function (e) {
      if (e.key === 'Enter' && globalSearch.value.trim()) {
        e.preventDefault();
        window.toast('全局搜索「' + globalSearch.value.trim() + '」为原型演示', 'info');
      }
    });
  }

  /* ---------------- 确认弹窗（共享） ---------------- */
  var confirmLayer = document.createElement('div');
  confirmLayer.className = 'modal-layer';
  confirmLayer.id = 'confirm-layer';
  confirmLayer.hidden = true;
  confirmLayer.innerHTML =
    '<div class="modal-backdrop"></div>' +
    '<div class="modal" role="dialog" aria-modal="true" aria-labelledby="confirm-title">' +
    '<div class="modal-head"><div><div class="modal-title" id="confirm-title">确认操作</div>' +
    '<div class="modal-sub" id="confirm-sub"></div></div>' +
    '<button type="button" class="icon-btn" data-modal-close aria-label="关闭">' + icon('x') + '</button></div>' +
    '<div class="modal-body"><p class="confirm-copy" id="confirm-body"></p></div>' +
    '<div class="modal-foot"><button type="button" class="btn btn-secondary" data-modal-close>取消</button>' +
    '<button type="button" class="btn btn-danger-solid" id="confirm-ok">确认</button></div></div>';
  document.body.appendChild(confirmLayer);

  var pendingConfirm = null;

  document.addEventListener('click', function (e) {
    var trigger = e.target.closest('[data-confirm]');
    if (!trigger) return;
    e.preventDefault();
    pendingConfirm = trigger;
    $('#confirm-title').textContent = trigger.getAttribute('data-confirm-title') || '确认操作';
    $('#confirm-sub').textContent = trigger.getAttribute('data-confirm-sub') || '';
    $('#confirm-body').textContent = trigger.getAttribute('data-confirm');
    var okBtn = $('#confirm-ok');
    okBtn.textContent = trigger.getAttribute('data-confirm-ok') || '确认';
    okBtn.className = trigger.getAttribute('data-confirm-danger') === 'false' ? 'btn btn-primary' : 'btn btn-danger-solid';
    openModal(confirmLayer);
  });

  $('#confirm-ok').addEventListener('click', function () {
    var trigger = pendingConfirm;
    closeModal(confirmLayer);
    if (!trigger) return;
    if (trigger.hasAttribute('data-remove-row')) {
      var row = trigger.closest('tr');
      if (row) row.remove();
    }
    var msg = trigger.getAttribute('data-confirm-done') || '操作已完成（原型演示）';
    window.toast(msg, 'success');
    pendingConfirm = null;
  });

  /* ---------------- 标签页 ---------------- */
  document.addEventListener('click', function (e) {
    var tab = e.target.closest('[data-tab]');
    if (!tab) return;
    var scope = tab.closest('.tab-scope');
    if (!scope) return;
    var name = tab.getAttribute('data-tab');
    $all('[data-tab]', scope).forEach(function (t) {
      var on = t === tab;
      t.classList.toggle('is-active', on);
      t.setAttribute('aria-selected', on ? 'true' : 'false');
    });
    $all('[data-panel]', scope).forEach(function (p) {
      p.hidden = p.getAttribute('data-panel') !== name;
    });
  });

  /* ---------------- 分段筛选（纯样式切换） ---------------- */
  document.addEventListener('click', function (e) {
    var btn = e.target.closest('.segmented-btn');
    if (!btn) return;
    var group = btn.closest('.segmented');
    if (!group) return;
    $all('.segmented-btn', group).forEach(function (b) {
      b.classList.toggle('is-active', b === btn);
    });
    var target = group.getAttribute('data-seg-target');
    var value = btn.getAttribute('data-seg-value') || '';
    if (target) {
      $all(target).forEach(function (el) {
        el.textContent = value || btn.textContent.trim();
      });
    }
  });

  /* ---------------- 表格筛选 ---------------- */
  function applyFilters(scopeKey) {
    var controls = $all('[data-filter-target="' + scopeKey + '"]');
    var table = document.querySelector(scopeKey);
    if (!table) return;
    var rows = $all('tbody tr', table);
    var visible = 0;
    rows.forEach(function (row) {
      var show = true;
      controls.forEach(function (ctrl) {
        var val = (ctrl.value || '').trim();
        if (!val) return;
        var key = ctrl.getAttribute('data-filter-key');
        if (key) {
          if ((row.getAttribute('data-' + key) || '') !== val) show = false;
        } else if (row.textContent.toLowerCase().indexOf(val.toLowerCase()) === -1) {
          show = false;
        }
      });
      row.hidden = !show;
      if (show) visible += 1;
    });
    var empty = document.querySelector(scopeKey + '-empty');
    if (empty) empty.hidden = visible > 0;
  }

  $all('[data-filter-target]').forEach(function (ctrl) {
    var evt = ctrl.tagName === 'SELECT' ? 'change' : 'input';
    ctrl.addEventListener(evt, function () {
      applyFilters(ctrl.getAttribute('data-filter-target'));
    });
  });

  /* ---------------- 开关 ---------------- */
  document.addEventListener('click', function (e) {
    var sw = e.target.closest('[data-switch], .switch[role="switch"]');
    if (!sw) return;
    var next = sw.getAttribute('aria-checked') !== 'true';
    sw.setAttribute('aria-checked', next ? 'true' : 'false');
    var msg = sw.getAttribute('data-switch-msg');
    if (msg) window.toast(msg.replace('{state}', next ? '已启用' : '已停用'), 'success');
  });

  /* ---------------- 复制 ---------------- */
  document.addEventListener('click', function (e) {
    var btn = e.target.closest('[data-copy]');
    if (!btn) return;
    var text = btn.getAttribute('data-copy') || '';
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).catch(function () {});
    }
    window.toast('已复制到剪贴板', 'success');
  });

  /* ---------------- data-toast 动作 ---------------- */
  document.addEventListener('click', function (e) {
    var btn = e.target.closest('[data-toast]');
    if (!btn) return;
    if (btn.closest('form[data-demo-form]')) return;
    if (btn.hasAttribute('data-loading')) {
      if (btn.classList.contains('is-loading')) return;
      var original = btn.innerHTML;
      btn.classList.add('is-loading');
      btn.innerHTML = '处理中…';
      window.setTimeout(function () {
        btn.classList.remove('is-loading');
        btn.innerHTML = original;
        window.toast(btn.getAttribute('data-toast'), btn.getAttribute('data-toast-type') || 'success');
      }, 650);
      return;
    }
    window.toast(btn.getAttribute('data-toast'), btn.getAttribute('data-toast-type') || 'success');
  });

  /* ---------------- 表单演示 ---------------- */
  $all('form[data-demo-form]').forEach(function (form) {
    form.addEventListener('submit', function (e) {
      e.preventDefault();
      var msg = form.getAttribute('data-toast') || '已保存（原型演示）';
      window.toast(msg, 'success');
    });
  });

  /* ---------------- 供应商连接测试 ---------------- */
  $all('[data-test-provider]').forEach(function (btn) {
    btn.addEventListener('click', function (e) {
      e.stopPropagation();
      if (btn.classList.contains('is-loading')) return;
      var row = btn.closest('tr');
      var original = btn.textContent;
      btn.classList.add('is-loading');
      btn.textContent = '测试中…';
      window.setTimeout(function () {
        btn.classList.remove('is-loading');
        btn.textContent = original;
        if (row) {
          var badge = row.querySelector('[data-provider-status]');
          if (badge) {
            badge.className = 'badge badge-success';
            badge.textContent = '已连接';
          }
        }
        window.toast('连接测试成功，延迟 182 ms', 'success');
      }, 750);
    });
  });

  /* ---------------- 检索测试演示 ---------------- */
  $all('[data-retrieval-run]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      var q = document.getElementById('retrieval-query');
      if (q && !q.value.trim()) {
        window.toast('请先输入查询问题', 'warn');
        if (q.focus) q.focus();
        return;
      }
      var panel = document.getElementById('retrieval-results');
      var empty = document.getElementById('retrieval-empty');
      if (panel) panel.hidden = false;
      if (empty) empty.hidden = true;
      var echo = document.getElementById('retrieval-echo');
      if (q && echo) echo.textContent = q.value.trim();
      window.toast('已完成检索，返回 Top 5 分段', 'success');
    });
  });

  /* ---------------- 工具测试演示 ---------------- */
  $all('[data-tool-run]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      var out = document.querySelector(btn.getAttribute('data-tool-result'));
      if (!out) return;
      var original = out.textContent;
      out.textContent = '正在执行工具…';
      window.setTimeout(function () {
        out.textContent = original;
        window.toast('工具执行成功，耗时 342 ms', 'success');
      }, 700);
    });
  });

  /* ---------------- 对话演示 ---------------- */
  function esc(s) {
    return s.replace(/[&<>"]/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c];
    });
  }

  function nowTime() {
    var d = new Date();
    return (
      ('0' + d.getHours()).slice(-2) + ':' + ('0' + d.getMinutes()).slice(-2)
    );
  }

  $all('[data-chat-form]').forEach(function (form) {
    var wrap = form.closest('[data-chat]');
    var log = wrap ? form.closest('.chat-shell').querySelector('[data-chat-log]') : null;
    var input = form.querySelector('textarea');
    var reply = form.getAttribute('data-reply') || '已收到你的消息。这是原型演示回复，接入真实 Agent 后将返回模型生成的答案。';

    function send() {
      if (!input || !log) return;
      var text = input.value.trim();
      if (!text) {
        window.toast('请输入消息内容', 'warn');
        return;
      }
      var userHtml =
        '<div class="msg msg-user"><span class="msg-avatar">我</span><div class="msg-body">' +
        '<div class="msg-meta">' + nowTime() + '</div>' +
        '<div class="bubble">' + esc(text) + '</div></div></div>';
      log.insertAdjacentHTML('beforeend', userHtml);
      input.value = '';
      autoSize(input);
      log.scrollTop = log.scrollHeight;

      var typingHtml =
        '<div class="msg msg-assistant" data-typing><span class="msg-avatar">辰</span>' +
        '<div class="msg-body"><div class="msg-meta">辰光 Agent · 正在生成</div>' +
        '<div class="bubble"><span class="typing"><i></i><i></i><i></i></span></div></div></div>';
      log.insertAdjacentHTML('beforeend', typingHtml);
      log.scrollTop = log.scrollHeight;

      window.setTimeout(function () {
        var typing = log.querySelector('[data-typing]');
        if (typing) typing.remove();
        var replyHtml =
          '<div class="msg msg-assistant"><span class="msg-avatar">辰</span>' +
          '<div class="msg-body"><div class="msg-meta">辰光 Agent <span>·</span> ' + nowTime() + '</div>' +
          '<div class="bubble">' + esc(reply) + '</div></div></div>';
        log.insertAdjacentHTML('beforeend', replyHtml);
        log.scrollTop = log.scrollHeight;
      }, 850);
    }

    form.addEventListener('submit', function (e) {
      e.preventDefault();
      send();
    });

    if (input) {
      input.addEventListener('keydown', function (e) {
        if (e.key === 'Enter' && !e.shiftKey) {
          e.preventDefault();
          send();
        }
      });
      input.addEventListener('input', function () { autoSize(input); });
    }

    if (wrap) {
      $all('[data-suggest]', wrap).forEach(function (chip) {
        chip.addEventListener('click', function () {
          if (!input) return;
          input.value = chip.getAttribute('data-suggest') || chip.textContent.trim();
          send();
        });
      });
    }
  });

  function autoSize(el) {
    el.style.height = 'auto';
    el.style.height = Math.min(el.scrollHeight, 110) + 'px';
  }

  /* ---------------- 清空对话 ---------------- */
  $all('[data-chat-clear]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      var scope = btn.closest('.page') || document;
      var log = scope.querySelector('[data-chat-log]');
      if (!log) return;
      $all('.msg', log).forEach(function (m, i) {
        if (i > 0) m.remove();
      });
      window.toast('已清空当前会话', 'info');
    });
  });

  /* ---------------- 详情页标签跳转 ---------------- */
  $all('[data-tab-jump]').forEach(function (btn) {
    btn.addEventListener('click', function () {
      var tab = document.querySelector('[data-tab="' + btn.getAttribute('data-tab-jump') + '"]');
      if (tab) tab.click();
      window.scrollTo({ top: 0, behavior: 'smooth' });
    });
  });

  /* ---------------- 文件上传演示 ---------------- */
  $all('input[type="file"][data-upload]').forEach(function (input) {
    input.addEventListener('change', function () {
      var names = Array.prototype.slice.call(input.files || []).map(function (f) { return f.name; });
      if (names.length) {
        window.toast('已选择 ' + names.length + ' 个文件，开始上传（原型演示）', 'success');
      }
      input.value = '';
    });
  });

  /* ---------------- 登录页 ---------------- */
  var loginForm = $('[data-login-form]');
  if (loginForm) {
    var captchaSvg = $('[data-captcha]');
    var codes = ['7K3M', 'R9PX', 'H4WD', '2NQ8'];
    var codeIdx = 0;

    function captchaMarkup(code) {
      var chars = code.split('').map(function (ch, i) {
        return (
          '<text x="' + (18 + i * 23) + '" y="' + (28 + (i % 2 ? 3 : -2)) + '" ' +
          'transform="rotate(' + (i % 2 ? 7 : -6) + ' ' + (18 + i * 23) + ' 24)" ' +
          'font-family="Bahnschrift, Segoe UI, sans-serif" font-size="22" font-weight="700" ' +
          'fill="' + (i % 2 ? '#1e658f' : '#2b7db4') + '">' + ch + '</text>'
        );
      }).join('');
      return (
        '<svg viewBox="0 0 108 40" role="img" aria-label="图形验证码">' +
        '<rect width="108" height="40" fill="#eaf4fb"/>' +
        '<path d="M4 30 C 26 12, 48 36, 72 18 S 98 22, 106 12" fill="none" stroke="#afd1e9" stroke-width="1.4"/>' +
        '<path d="M2 12 C 30 26, 60 6, 104 28" fill="none" stroke="#c9e0f0" stroke-width="1.2"/>' +
        '<circle cx="14" cy="8" r="1.2" fill="#7fb6da"/><circle cx="92" cy="32" r="1.2" fill="#7fb6da"/>' +
        '<circle cx="54" cy="6" r="1" fill="#9cc6e2"/><circle cx="30" cy="35" r="1" fill="#9cc6e2"/>' +
        chars +
        '</svg>'
      );
    }

    if (captchaSvg) {
      captchaSvg.innerHTML = captchaMarkup(codes[0]);
      captchaSvg.addEventListener('click', function () {
        codeIdx = (codeIdx + 1) % codes.length;
        captchaSvg.innerHTML = captchaMarkup(codes[codeIdx]);
        window.toast('验证码已刷新（原型演示）', 'info');
      });
    }

    loginForm.addEventListener('submit', function (e) {
      e.preventDefault();
      var username = loginForm.querySelector('[name="username"]').value.trim();
      var password = loginForm.querySelector('[name="password"]').value.trim();
      var code = loginForm.querySelector('[name="captcha"]').value.trim();
      if (!username || !password) {
        window.toast('请输入用户名和密码', 'warn');
        return;
      }
      if (!code) {
        window.toast('请输入验证码', 'warn');
        return;
      }
      var btn = loginForm.querySelector('[type="submit"]');
      btn.textContent = '登录中…';
      btn.classList.add('is-loading');
      window.setTimeout(function () {
        window.location.href = 'dashboard.html';
      }, 520);
    });
  }
})();
