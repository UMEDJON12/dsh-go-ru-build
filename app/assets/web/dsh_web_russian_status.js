// The pinned DSH Web has two fallback EN strings for a settled turn without
// an answer. Correct only those built-in status slots, not transcript text.
(function () {
  if (window.__dshAppRussianStatus || typeof MutationObserver !== 'function') return;
  window.__dshAppRussianStatus = true;

  const html = document.documentElement;
  const flow = '[data-chat-flow]';
  const rowKind = '[data-chat-flow-kind]';
  const rowSelector = '[data-chat-flow-kind="turn-process"], [data-chat-flow-kind="turn-tail"]';
  const nodeSlot = ':scope > [data-slot="conversation.chat.node"]';
  const short = ['No reply received', 'Ответ не получен'];
  const detail = [
    'This turn ended without a visible reply. Check the process or tool results before sending a follow-up.',
    'Запрос завершён, но ответа нет. Перед повторной отправкой проверьте ход выполнения или результаты инструментов.',
  ];
  const owned = new Map();
  let watched = new WeakMap();
  let active = false;

  function russian() {
    return /^ru(?:-|$)/i.test(html.lang);
  }

  function onlyText(element) {
    const text = element && element.firstChild;
    return text && text.nodeType === 3 && !text.nextSibling ? text : null;
  }

  function slots(row) {
    const slot = row.querySelector(nodeSlot);
    const turn = row.getAttribute('data-chat-turn');
    if (!slot || turn === null) return [];
    if (row.getAttribute('data-chat-flow-kind') === 'turn-process') {
      const button = slot.querySelector('button[data-turn-process][data-turn-process-messages="0"]');
      if (!button || button.getAttribute('data-turn-process') !== turn) return [];
      const label = button.firstElementChild;
      const live = button.previousElementSibling;
      return [
        [label && label.matches('span') ? onlyText(label) : null, short],
        [live && live.matches('span[role="status"][aria-live="polite"][aria-atomic="true"]') ? onlyText(live) : null, short],
      ];
    }
    const notice = slot.querySelector('[data-turn-tail] > div[data-turn-no-reply="true"][role="status"]');
    return notice && notice.parentElement.getAttribute('data-turn-tail') === turn ? [[onlyText(notice), detail]] : [];
  }

  function patch(text, words) {
    if (!text || text.data !== words[0]) return;
    owned.set(text, words);
    text.data = words[1];
  }

  function restore(text, words) {
    if (text.data === words[1]) text.data = words[0];
    owned.delete(text);
  }

  const statuses = new MutationObserver((records) => {
    if (!active || !russian()) return;
    const rows = new Set();
    for (const record of records) {
      const row = watched.get(record.target);
      if (row) rows.add(row);
    }
    for (const row of rows) update(row);
  });

  function update(row) {
    if (!row.isConnected || !row.closest(flow)) return;
    for (const [text, words] of slots(row)) {
      if (!text) continue;
      if (!watched.has(text)) {
        watched.set(text, row);
        statuses.observe(text, {characterData: true});
      }
      patch(text, words);
    }
  }

  // Added whole transcript branches may contain several status rows. The
  // normally streaming case updates a reply/user row, which is skipped
  // without reading any text or searching its descendants.
  function collect(element, rows) {
    if (element.nodeType !== 1) return;
    if (element.matches(rowKind)) {
      if (element.matches(rowSelector)) rows.add(element);
      return;
    }
    for (const row of element.querySelectorAll(rowSelector)) rows.add(row);
  }

  const structure = new MutationObserver((records) => {
    if (!active || !russian()) return;
    const rows = new Set();
    let removed = false;
    for (const record of records) {
      const row = record.target.closest(rowKind);
      if (row) {
        if (!row.matches(rowSelector)) continue;
        rows.add(row);
      } else {
        for (const element of record.addedNodes) collect(element, rows);
      }
      removed ||= record.removedNodes.length !== 0;
    }
    if (removed) {
      for (const [text, words] of owned) {
        if (!text.isConnected) restore(text, words);
      }
    }
    for (const row of rows) update(row);
  });

  function languageChanged() {
    const enabled = russian();
    if (enabled === active) return;
    active = enabled;
    if (active) {
      structure.observe(html, {childList: true, subtree: true});
      for (const row of html.querySelectorAll(rowSelector)) update(row);
    } else {
      structure.disconnect();
      statuses.disconnect();
      watched = new WeakMap();
      for (const [text, words] of owned) restore(text, words);
    }
  }

  new MutationObserver(languageChanged).observe(html, {attributes: true, attributeFilter: ['lang']});
  languageChanged();
})();
