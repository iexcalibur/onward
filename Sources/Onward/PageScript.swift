/// Claude's eyes and hands inside a page. It runs in a world of its own next to the page's scripts: the page
/// cannot see it, call it or change it. One copy sits in every frame.
enum PageScript {
    static let source = #"""
(() => {
  if (globalThis.onward) return;
  const byRef = new Map(), refOf = new WeakMap(); let next = 1;
  const clean = (t, n = 200) => (t || '').replace(/\s+/g, ' ').trim().slice(0, n);
  const refFor = (el) => { let r = refOf.get(el); if (!r) { r = next++; refOf.set(el, r); byRef.set(r, new WeakRef(el)); } return r; };
  const seen = (el) => { try { return el.checkVisibility({ checkVisibilityCSS: true }); } catch { return el.getClientRects().length > 0; } };
  const ROLES = ['button', 'link', 'checkbox', 'radio', 'tab', 'option', 'menuitem', 'combobox', 'switch', 'textbox', 'searchbox'];
  const kindOf = (el) => {
    const tag = el.localName, role = (el.getAttribute('role') || '').toLowerCase();
    if (tag === 'input') {
      const t = el.type;
      if (t === 'hidden') return '';
      if (['submit', 'button', 'reset', 'image'].includes(t)) return 'button';
      if (['checkbox', 'radio', 'file'].includes(t)) return t;
      return 'field';
    }
    if (tag === 'textarea') return 'field';
    if (tag === 'select') return 'select';
    if (ROLES.includes(role)) return role === 'textbox' || role === 'searchbox' ? 'field' : role;
    if (tag === 'button' || tag === 'summary') return 'button';
    if (tag === 'a' && el.hasAttribute('href')) return 'link';
    if (el.isContentEditable && !(el.parentElement && el.parentElement.isContentEditable)) return 'field';
    return '';
  };
  const textOf = (id, el) => id.split(/\s+/).map((x) => { const n = el.getRootNode().getElementById?.(x); return n ? n.innerText || n.textContent : ''; }).join(' ');
  const labelOf = (el) => {
    const by = el.getAttribute('aria-labelledby');
    let name = el.getAttribute('aria-label') || (by ? textOf(by, el) : '');
    if (!name && el.labels && el.labels.length) name = [...el.labels].map((l) => l.innerText).join(' ');
    if (!name && ['submit', 'button', 'reset'].includes(el.type) && el.localName === 'input') name = el.value;
    if (!name && ['input', 'textarea', 'select'].includes(el.localName)) name = el.placeholder || el.name;
    if (!name) name = el.innerText || el.getAttribute('title') || el.querySelector?.('img[alt]')?.alt || '';
    return clean(name);
  };
  const passwordIn = (root) => !!root && [...root.querySelectorAll('input[type=password]')].some(seen);
  const formOf = (el) => el.form || el.closest?.('form');
  const isSearch = (el, form) => {
    if (form && (form.getAttribute('role') === 'search' || form.closest('[role=search]'))) return true;
    if (el.type === 'search' || el.getAttribute('role') === 'searchbox') return true;
    const fields = form ? [...form.elements].filter((f) => f.localName === 'input' && ['text', 'search', ''].includes(f.type)) : [el];
    return !!fields.length && fields.length <= 4 && !form?.querySelector('textarea,input[type=file],input[type=email],input[type=tel]')
      && fields.every((f) => /search|keyword|location|city|skills|designation|job title/i.test([labelOf(f), f.name, f.id, f.placeholder].join(' ')));
  };
  const get = (ref) => { const el = byRef.get(Number(ref))?.deref(); if (!el || !el.isConnected) throw new Error('No control has that ref now. Read the page again.'); return el; };
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));

  function read() {
    let out = '';
    const line = () => { if (out && !out.endsWith('\n')) out += '\n'; };
    const show = (el, kind) => {
      const ref = refFor(el), label = labelOf(el); let more = '';
      if (kind === 'field') more = el.type === 'password' ? ' (password, for the person)' : (() => { const v = clean('value' in el ? el.value : el.innerText, 300); return v ? ` value "${v}"` : ' empty'; })();
      if (kind === 'select') more = ` chosen "${clean(el.selectedOptions[0]?.text)}" options: ${[...el.options].slice(0, 40).map((o) => clean(o.text, 60)).join(' | ')}`;
      if (kind === 'checkbox' || kind === 'radio' || kind === 'switch') more = (el.checked ?? el.getAttribute('aria-checked') === 'true') ? ' on' : ' off';
      if (kind === 'file') more = el.files?.length ? ` holds "${el.files[0].name}"` : ' empty';
      if (el.required || el.getAttribute('aria-required') === 'true') more += ' required';
      if (el.disabled || el.getAttribute('aria-disabled') === 'true') more += ' disabled';
      if (el.getAttribute('aria-expanded')) more += el.getAttribute('aria-expanded') === 'true' ? ' open' : ' closed';
      if (el.getAttribute('aria-selected') === 'true' || el.getAttribute('aria-current')) more += ' current';
      if (kind === 'link' && /^https?:/.test(el.href)) { const u = new URL(el.href); more += ` → ${(u.origin === location.origin ? u.pathname : u.origin + u.pathname).slice(0, 160)}${/(jk|jobId|currentJobId|gh_jid|id)=/i.test(u.search) ? u.search.slice(0, 120) : ''}`; }
      out += `[${ref} ${kind} "${label}"${more}] `;
    };
    const walk = (node, skip) => {
      if (node === skip) return;
      if (node.nodeType === 3) { const t = node.data.replace(/\s+/g, ' '); if (t.trim()) out += t; return; }
      if (node.nodeType !== 1) { if (node.nodeType === 11) node.childNodes.forEach((c) => walk(c, skip)); return; }
      const tag = node.localName;
      if (['script', 'style', 'noscript', 'template', 'svg', 'head'].includes(tag)) return;
      const kind = kindOf(node);
      if (kind !== 'file' && kind !== 'checkbox' && kind !== 'radio' && !seen(node) && getComputedStyle(node).display !== 'contents') { node.querySelectorAll?.('input[type=file]').forEach((f) => show(f, 'file')); return; }
      if (kind) { show(node, kind); if (kind !== 'link' && kind !== 'button' && kind !== 'combobox' && kind !== 'option') return; if (kind !== 'link') return; node.querySelectorAll('button,input').forEach((n) => { const k = kindOf(n); if (k && seen(n)) show(n, k); }); return; }
      if (tag === 'br') { line(); return; }
      if (tag === 'img') { const a = clean(node.alt, 80); if (a) out += `(image: ${a}) `; return; }
      const block = !/^inline/.test(getComputedStyle(node).display);
      if (block) line();
      if (/^h[1-6]$/.test(tag)) out += '#'.repeat(+tag[1]) + ' ';
      if (tag === 'li') out += '- ';
      if (node.shadowRoot) walk(node.shadowRoot, skip);
      if (tag === 'slot') node.assignedNodes().forEach((c) => walk(c, skip)); else if (!node.shadowRoot || !node.shadowRoot.querySelector('slot')) node.childNodes.forEach((c) => walk(c, skip));
      if (block) line();
    };
    const dialog = [...document.querySelectorAll('dialog[open],[role=dialog],[role=alertdialog]')].filter(seen).pop();
    if (dialog && document.body) { out += '--- Open dialog ---\n'; walk(dialog); line(); out += '--- Page behind it ---\n'; }
    if (document.body) walk(document.body, dialog);
    return { title: document.title, url: location.href, text: out.replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim(), signIn: passwordIn(document), below: Math.round(document.documentElement.scrollHeight - innerHeight - scrollY), width: innerWidth, height: innerHeight };
  }
  function about(ref) {
    const el = get(ref), form = formOf(el), kind = kindOf(el), typed = kind === 'field';
    const submits = !!form && (typed ? el.localName === 'input' : (el.localName === 'button' || el.localName === 'input') && ['submit', 'image'].includes(el.type));
    return { kind, label: labelOf(el), text: clean(el.innerText || el.value || ''), type: el.getAttribute('type') === null ? '' : el.type || '', autocomplete: el.getAttribute('autocomplete') || '', href: el.href && typeof el.href === 'string' ? el.href : '', submits, search: isSearch(el, form), passwordForm: passwordIn(form) };
  }
  async function click(ref) {
    const el = get(ref);
    if (el.disabled || el.getAttribute('aria-disabled') === 'true') throw new Error('That control is disabled.');
    el.scrollIntoView({ block: 'center', inline: 'nearest' });
    await wait(120);
    const b = el.getBoundingClientRect(), at = { bubbles: true, cancelable: true, composed: true, view: window, button: 0, detail: 1, clientX: b.x + b.width / 2, clientY: b.y + b.height / 2 };
    el.dispatchEvent(new PointerEvent('pointerover', { ...at, pointerId: 1, pointerType: 'mouse' })); el.dispatchEvent(new MouseEvent('mouseover', at));
    el.dispatchEvent(new PointerEvent('pointerdown', { ...at, buttons: 1, pointerId: 1, pointerType: 'mouse', isPrimary: true })); el.dispatchEvent(new MouseEvent('mousedown', { ...at, buttons: 1 }));
    el.focus?.({ preventScroll: true });
    el.dispatchEvent(new PointerEvent('pointerup', { ...at, pointerId: 1, pointerType: 'mouse', isPrimary: true })); el.dispatchEvent(new MouseEvent('mouseup', at));
    if (el.click) el.click(); else el.dispatchEvent(new MouseEvent('click', at));
    return labelOf(el);
  }
  async function type(ref, text, clear) {
    const el = get(ref);
    if (el.disabled || el.readOnly) throw new Error('That field cannot be changed.');
    if (kindOf(el) !== 'field' && !('value' in el) && !el.isContentEditable) throw new Error('That is not a field.');
    el.scrollIntoView({ block: 'center' }); el.focus();
    if (el.localName === 'input' || el.localName === 'textarea') {
      const proto = el.localName === 'input' ? HTMLInputElement.prototype : HTMLTextAreaElement.prototype;
      const value = clear ? text : el.value + text;
      // The page's own framework watches the setter, so the browser's plain one is used and the change is announced.
      Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, value);
      el.dispatchEvent(new InputEvent('input', { bubbles: true, composed: true, inputType: 'insertText', data: text }));
      el.dispatchEvent(new Event('change', { bubbles: true }));
      await wait(60);
      return el.value;
    }
    const target = el.isContentEditable ? el : el.querySelector('input,textarea,[contenteditable=true]');
    if (!target) throw new Error('That is not a field.');
    if (target !== el) return type(refFor(target), text, clear);
    if (clear) document.execCommand('selectAll');
    document.execCommand('insertText', false, text);
    await wait(60);
    return clean(el.innerText, 2000);
  }
  function choose(ref, option) {
    const el = get(ref);
    if (el.localName !== 'select') throw new Error('That is not a drop-down list. Click it, read the page, then click the option.');
    const want = option.trim().toLowerCase(), all = [...el.options];
    const o = all.find((x) => clean(x.text).toLowerCase() === want || x.value.toLowerCase() === want) || all.find((x) => clean(x.text).toLowerCase().includes(want));
    if (!o || o.disabled) throw new Error('There is no such option. Options: ' + all.map((x) => clean(x.text, 60)).join(' | '));
    Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value').set.call(el, o.value);
    o.selected = true;
    el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true }));
    return clean(o.text);
  }
  const active = () => { let a = document.activeElement; while (a?.shadowRoot?.activeElement) a = a.shadowRoot.activeElement; return a || document.body; };
  function press(ref, key) {
    const el = ref ? get(ref) : active();
    if (ref) el.focus?.();
    const o = { key, code: key, keyCode: { Enter: 13, Escape: 27, Tab: 9, ArrowDown: 40, ArrowUp: 38, ArrowLeft: 37, ArrowRight: 39, Backspace: 8 }[key], bubbles: true, cancelable: true, composed: true };
    Object.defineProperty(o, 'which', { value: o.keyCode, enumerable: true });
    const go = el.dispatchEvent(new KeyboardEvent('keydown', o)) && (key !== 'Enter' || el.dispatchEvent(new KeyboardEvent('keypress', o)));
    if (go && key === 'Enter') { const f = formOf(el); if (el.localName === 'input' && f) f.requestSubmit(); else if (['button', 'link'].includes(kindOf(el))) el.click(); }
    if (go && key === 'Backspace' && 'value' in el) type(refFor(el), el.value.slice(0, -1), true);
    if (go && key === 'Tab') { const all = [...document.querySelectorAll('a[href],button,input,select,textarea,[tabindex]')].filter((x) => x.tabIndex >= 0 && !x.disabled && seen(x)); all[(all.indexOf(el) + 1) % all.length]?.focus(); }
    el.dispatchEvent(new KeyboardEvent('keyup', o));
    return true;
  }
  const activeRef = () => { const a = active(); return a && a !== document.body && kindOf(a) ? refFor(a) : 0; };
  function scroll(ref, direction) {
    let el = ref ? get(ref) : null;
    while (el && !(el.scrollHeight > el.clientHeight + 4 && /auto|scroll/.test(getComputedStyle(el).overflowY))) el = el.parentElement;
    const root = document.scrollingElement || document.documentElement;
    if (!el && root.scrollHeight <= innerHeight + 4) el = [...document.querySelectorAll('main,div,section,ul')].filter((x) => x.scrollHeight > x.clientHeight + 40 && x.clientHeight > 200 && /auto|scroll/.test(getComputedStyle(x).overflowY)).sort((a, b) => b.clientHeight * b.clientWidth - a.clientHeight * a.clientWidth)[0];
    el = el || root;
    const step = el.clientHeight * 0.85;
    if (direction === 'top') el.scrollTop = 0; else if (direction === 'bottom') el.scrollTop = el.scrollHeight; else el.scrollTop += direction === 'up' ? -step : step;
    return { above: Math.round(el.scrollTop), below: Math.max(0, Math.round(el.scrollHeight - el.clientHeight - el.scrollTop)) };
  }
  function attach(ref, name, mime, base64) {
    const el = get(ref);
    if (el.localName !== 'input' || el.type !== 'file') throw new Error('That is not a file field.');
    const bytes = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0)), box = new DataTransfer();
    box.items.add(new File([bytes], name, { type: mime }));
    el.files = box.files;
    el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true }));
    return el.files[0]?.name || name;
  }
  // Every job on a list page, with the words on its card.
  function listings() {
    const key = (a) => { try { const u = new URL(a.href); if (!/^https?:$/.test(u.protocol)) return ''; const id = ['jk', 'currentJobId', 'jobId', 'gh_jid'].map((k) => u.searchParams.get(k)).find(Boolean);
      const isJob = /job|career|position|opening|vacanc|\/view\//i.test(u.pathname) && (/\d{4,}/.test(u.pathname) || /[0-9a-f]{8}-[0-9a-f]{4}/.test(u.pathname)); return id && /job/i.test(u.pathname + u.search) ? u.origin + u.pathname + '?' + id : isJob ? u.origin + u.pathname : ''; } catch { return ''; } };
    const links = [...document.querySelectorAll('a[href]')].filter(seen), found = new Map();
    for (const a of links) { const k = key(a), t = clean(a.innerText); if (k && t && !(found.has(k) && found.get(k).t.length >= t.length)) found.set(k, { a, t }); }
    const only = (el, k) => ![...el.querySelectorAll('a[href]')].some((x) => { const o = key(x); return o && o !== k; });
    const jobs = [...found].map(([k, { a, t }]) => {
      let card = a; while (card.parentElement && card.parentElement !== document.body && only(card.parentElement, k) && (card.parentElement.innerText || '').length < 1500) card = card.parentElement;
      let company = '', up = card; for (let i = 0; i < 6 && up && !company; i++, up = up.parentElement) company = clean([...up.querySelectorAll('a[href*="/company/"],[class*="comp-name"],[class*="companyName"],[class*="company-name"],[data-testid*="company"]')].find((x) => clean(x.innerText) && !key(x))?.innerText, 80);
      return { url: a.href, title: clean(a.innerText, 160), company, card: clean((card.innerText || '').replace(/\s*\n\s*/g, ' | '), 500) };
    });
    const nextLink = document.querySelector('a[rel=next]') || links.find((a) => /^next( page)?$/i.test(clean(a.innerText) || clean(a.getAttribute('aria-label'))));
    return { jobs, next: nextLink?.href || '' };
  }
  const plain = (html) => { let t = String(html || ''); for (let i = 0; i < 2 && /&lt;|<\w/.test(t); i++) t = t.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/<li[^>]*>/gi, '\n- ').replace(/<(br|\/p|\/div|\/h\d|\/ul|\/ol)[^>]*>/gi, '\n').replace(/<[^>]+>/g, '');
    return t.replace(/&nbsp;|&#160;/g, ' ').replace(/&quot;/g, '"').replace(/&#0?39;|&rsquo;|&apos;/g, "'").replace(/&amp;/g, '&').replace(/[ \t]+/g, ' ').replace(/\s*\n\s*\n\s*/g, '\n\n').trim(); };
  // One job page: what the site states about the job for search engines, and what a person sees.
  function job() {
    let facts = null; const flat = (x) => Array.isArray(x) ? x.flatMap(flat) : x && typeof x === 'object' ? [x, ...flat(x['@graph'] || [])] : [];
    for (const s of document.querySelectorAll('script[type="application/ld+json"]')) { try { facts = facts || flat(JSON.parse(s.textContent)).find((x) => [].concat(x['@type']).includes('JobPosting')); } catch {} }
    const h1 = clean([...document.querySelectorAll('h1')].find(seen)?.innerText, 160), words = (t) => clean(t).toLowerCase().split(/[^a-z0-9]+/).filter((w) => w.length > 2);
    if (facts && h1 && !words(h1).some((w) => words(facts.title).includes(w))) facts = null; // left over from an earlier page
    let view = read().text.replace(/\[\d+ (?:button|checkbox|radio|menuitem|tab|switch) "[^"]*"[^\]]*\] ?/g, '').replace(/\[\d+ link "([^"]*)"[^\]]*\] ?/g, '$1 ').replace(/\[\d+ [^\]]*\] ?/g, '');
    const start = view.search(/^# /m); if (start > 0) view = view.slice(start);
    const end = view.slice(200).search(/^(#+ .*)?(similar|related|recommended|more) jobs|^#* ?jobs you (might|may)|^#+ (people also|explore)/im); if (end > 0) view = view.slice(0, end + 200);
    const f = facts || {}, places = [].concat(f.jobLocation || []).map((l) => [l.address?.addressLocality, l.address?.addressCountry?.name || l.address?.addressCountry].filter((x) => typeof x === 'string').join(', ')).filter(Boolean);
    if (f.jobLocationType === 'TELECOMMUTE') places.unshift('Remote');
    const v = f.baseSalary?.value, amount = v && (v.minValue || v.value), pay = amount ? `${f.baseSalary.currency || v.currency || ''} ${amount}${v.maxValue ? ' – ' + v.maxValue : ''}${v.unitText ? ' per ' + String(v.unitText).toLowerCase() : ''}`.trim() : '';
    const said = plain(f.description);
    const company = clean(typeof f.hiringOrganization === 'string' ? f.hiringOrganization : f.hiringOrganization?.name, 120) || clean([...document.querySelectorAll('a[href*="/company/"]')].filter(seen).find((x) => clean(x.innerText))?.innerText, 80);
    let title = clean(plain(f.title), 160) || h1; if (company && title.toLowerCase().endsWith(' at ' + company.toLowerCase())) title = title.slice(0, -(company.length + 4));
    // What the page itself shows, when the site states nothing for search engines.
    const line = (re) => clean(view.match(re)?.[1], 120), remote = line(/^Hires remotely(?: in)?\n+(.+)$/m), place = line(/^Location\n+(.+)$/m);
    return { title, company, location: [...new Set(places)].slice(0, 5).join('; ') || [place, remote && `Remote (${remote})`].filter(Boolean).join(' or '), posted: clean(f.datePosted, 10) || line(/^Posted:? (.+)$/m),
      pay: pay || line(/^((?:₹|\$|€|£)[^\n]*\d[^\n]*)$/m), description: (said.length > 400 ? said : view.replace(/\n{2,}/g, '\n')).slice(0, 15000), view: view.slice(0, 15000) };
  }
  const challenge = () => [...document.querySelectorAll('iframe')].some((f) => { const b = f.getBoundingClientRect(); return b.width > 200 && b.height > 60 && seen(f) && /captcha|challenges\.cloudflare|arkoselabs|funcaptcha/i.test(f.src + f.title); });
  globalThis.onward = { read, about, click, type, choose, press, activeRef, scroll, attach, challenge, listings, job, has: (t) => (document.body?.innerText || '').toLowerCase().includes(t.toLowerCase()) };
  webkit.messageHandlers.onwardFrame.postMessage(1);
})();
"""#
}
