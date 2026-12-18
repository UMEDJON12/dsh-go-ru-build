// Exercises the shipped injection using the DOM shape of DSH 0.2.2-rc.1.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const script = fs.readFileSync(new URL('../../../assets/web/dsh_web_russian_status.js', import.meta.url), 'utf8');
const short = 'No reply received';
const detail = 'This turn ended without a visible reply. Check the process or tool results before sending a follow-up.';
const translated = 'Ответ не получен';
const translatedDetail = 'Запрос завершён, но ответа нет. Перед повторной отправкой проверьте ход выполнения или результаты инструментов.';

function page(language) {
  const observers = [];
  const queries = [];
  let focus;
  class Observer {
    constructor(fn) { this.fn = fn; this.targets = new Map(); this.records = []; observers.push(this); }
    observe(target, options) { this.targets.set(target, options); }
    disconnect() { this.targets.clear(); this.records.length = 0; }
  }
  function record(change) {
    for (const observer of observers) {
      for (const [node, options] of observer.targets) {
        if (node !== change.target && !(options.subtree && inside(change.target, node))) continue;
        if (!options[change.type]) continue;
        if (change.type === 'attributes' && !options.attributeFilter.includes(change.attributeName)) continue;
        observer.records.push(change);
        break;
      }
    }
  }
  function inside(node, root) {
    for (; node; node = node.parentElement) if (node === root) return true;
    return false;
  }
  function flush() {
    for (let round = 0; round < 20; round++) {
      if (observers.every((o) => !o.records.length)) return;
      for (const o of observers) if (o.records.length) o.fn(o.records.splice(0).map((r) => r));
    }
    assert.fail('mutation observers must quiesce');
  }
  class Text {
    nodeType = 3;
    constructor(data) { this._data = data; }
    get data() { return this._data; }
    set data(value) { this._data = value; record({type: 'characterData', target: this}); }
    get nextSibling() { return this.parentElement?.kids[this.parentElement.kids.indexOf(this) + 1] || null; }
    get isConnected() { return inside(this, html); }
  }
  class Element {
    nodeType = 1;
    kids = [];
    constructor(tag, attrs = {}, text = null) {
      this.tag = tag;
      this.attrs = attrs;
      if (text !== null) this.append(new Text(text));
    }
    get lang() { return this.attrs.lang; }
    set lang(value) { this.attrs.lang = value; record({type: 'attributes', target: this, attributeName: 'lang'}); }
    get firstChild() { return this.kids[0] || null; }
    get firstElementChild() { return this.kids.find((k) => k.nodeType === 1) || null; }
    get previousElementSibling() {
      const prior = this.parentElement?.kids.slice(0, this.parentElement.kids.indexOf(this)) || [];
      return prior.reverse().find((k) => k.nodeType === 1) || null;
    }
    get isConnected() { return inside(this, html); }
    getAttribute(key) { return this.attrs[key] ?? null; }
    focus() { focus = this; }
    append(...nodes) {
      for (const n of nodes) { n.parentElement = this; this.kids.push(n); }
      record({type: 'childList', target: this, addedNodes: nodes, removedNodes: []});
      return this;
    }
    replace(old, replacement) {
      this.kids[this.kids.indexOf(old)] = replacement;
      old.parentElement = null;
      replacement.parentElement = this;
      record({type: 'childList', target: this, addedNodes: [replacement], removedNodes: [old]});
    }
    matches(selector) {
      return selector.split(', ').some((part) => {
        const tag = /^[a-z]+/.exec(part)?.[0];
        if (tag && this.tag !== tag) return false;
        return [...part.matchAll(/\[([a-z-]+)(?:="([^"]*)")?\]/g)].every(([, key, value]) =>
          value === undefined ? this.getAttribute(key) !== null : this.getAttribute(key) === value);
      });
    }
    closest(selector) {
      for (let p = this; p; p = p.parentElement) if (p.matches(selector)) return p;
      return null;
    }
    querySelectorAll(selector) {
      queries.push(this);
      if (selector.startsWith(':scope > ')) {
        return this.kids.filter((n) => n.nodeType === 1 && n.matches(selector.slice(9)));
      }
      const chain = selector.split(' > ');
      const all = [];
      const visit = (parent) => {
        for (const n of parent.kids) {
          if (n.nodeType !== 1) continue;
          if (n.matches(chain.at(-1)) && (chain.length === 1 || parent.matches(chain[0]))) all.push(n);
          visit(n);
        }
      };
      visit(this);
      return all;
    }
    querySelector(selector) { return this.querySelectorAll(selector)[0] || null; }
  }

  const html = new Element('html', {lang: language});
  const window = {};
  const document = {documentElement: html, get activeElement() { return focus; }};
  const run = () => vm.runInNewContext(script, {window, document, MutationObserver: Observer});
  const el = (tag, attrs, text) => new Element(tag, attrs, text);
  const flow = () => el('div', {'data-chat-flow': ''});
  const makeRow = (kind, turn) => {
    const row = el('div', {'data-chat-flow-kind': kind, 'data-chat-turn': turn});
    const slot = el('div', {'data-slot': 'conversation.chat.node'});
    return {row: row.append(slot), slot};
  };
  function process({turn = '1', messages = '0', status = short, label = short, original = true} = {}) {
    const {row, slot} = makeRow('turn-process', turn);
    const live = el('span', {role: 'status', 'aria-live': 'polite', 'aria-atomic': 'true'}, status);
    const button = el('button', {'data-turn-process': original ? turn : 'fake', 'data-turn-process-messages': messages});
    const span = el('span', {}, label);
    slot.append(live, button.append(span));
    return {row, span, live, button};
  }
  function tail({turn = '2', raw = detail} = {}) {
    const {row, slot} = makeRow('turn-tail', turn);
    const notice = el('div', {'data-turn-no-reply': 'true', role: 'status'}, raw);
    slot.append(el('div', {'data-turn-tail': turn}).append(notice));
    return {row, notice};
  }
  return {html, document, el, flow, run, flush, observers, queries, process, tail, Text};
}

test('only built-in Russian status text nodes change; focus, roles, real replies and foreign content stay intact', () => {
  const p = page('ru-RU');
  const flow = p.flow();
  const row = p.process();
  const tail = p.tail();
  const user = p.el('div', {'data-chat-flow-kind': 'user'}, detail);
  const reply = p.el('div', {'data-chat-flow-kind': 'assistant'}, short);
  const plugin = p.process({original: false});
  const answered = p.process({messages: '1'});
  const outside = p.tail({turn: 'external'});
  row.button.focus();
  const labelText = row.span.firstChild;
  p.html.append(flow.append(row.row, tail.row, user, reply, plugin.row, answered.row), outside.row);
  p.run();
  p.flush();
  assert.equal(labelText.data, translated);
  assert.equal(row.span.firstChild, labelText);
  assert.equal(row.live.firstChild.data, translated);
  assert.equal(row.live.getAttribute('aria-live'), 'polite');
  assert.equal(p.document.activeElement, row.button);
  assert.equal(tail.notice.firstChild.data, translatedDetail);
  assert.equal(tail.notice.getAttribute('role'), 'status');
  assert.equal(user.firstChild.data, detail);
  assert.equal(reply.firstChild.data, short);
  for (const item of [answered, plugin]) assert.equal(item.span.firstChild.data, short);
  assert.equal(outside.notice.firstChild.data, detail);
});

test('rerender and late mount are picked up; repeated injection and streaming do not traverse the chat', () => {
  const p = page('ru');
  p.run();
  p.run();
  assert.equal(p.observers.length, 3);
  const row = p.process();
  const flow = p.flow();
  const reply = p.el('div', {'data-chat-flow-kind': 'assistant'});
  p.html.append(p.el('main').append(flow.append(row.row, reply)));
  p.flush();
  assert.equal(row.span.firstChild.data, translated);
  row.span.firstChild.data = short;
  row.live.replace(row.live.firstChild, new p.Text(short));
  p.flush();
  assert.equal(row.span.firstChild.data, translated);
  assert.equal(row.live.firstChild.data, translated);
  const queries = p.queries.length;
  const watched = p.observers.map((observer) => observer.targets.size);
  for (let i = 0; i < 50; i++) {
    reply.append(p.el('p', {}, 'unmodified streamed content ' + i));
    reply.kids[0].firstChild.data = short;
    p.flush();
  }
  assert.equal(p.queries.length, queries);
  assert.deepEqual(p.observers.map((observer) => observer.targets.size), watched);
  assert.equal(reply.kids[0].firstChild.data, short);
});

test('other page languages are unchanged and switching away undoes only this bridge’s own text', () => {
  const p = page('en');
  const process = p.process();
  const tail = p.tail();
  p.html.append(p.flow().append(process.row, tail.row));
  p.run();
  p.flush();
  assert.equal(process.span.firstChild.data, short);
  assert.equal(p.queries.length, 0);
  p.html.lang = 'ru';
  p.flush();
  assert.equal(tail.notice.firstChild.data, translatedDetail);
  process.live.firstChild.data = '未收到答复';
  p.html.lang = 'zh-CN';
  p.flush();
  assert.equal(process.span.firstChild.data, short);
  assert.equal(process.live.firstChild.data, '未收到答复');
  assert.equal(tail.notice.firstChild.data, detail);
  const queries = p.queries.length;
  p.html.append(p.flow().append(p.tail().row));
  p.flush();
  assert.equal(p.queries.length, queries);
  assert.equal(p.observers.filter((o) => o.targets.size).length, 1);
});
