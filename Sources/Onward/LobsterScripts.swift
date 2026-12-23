// Made by scripts/import-lobster.mjs from Lobster CLI, MIT License, Copyright (c) 2025-2026 iexcalibur. Do not edit by hand.

/// The extraction layer Friday uses: each script reads the page it runs in and changes nothing the person sees.
enum LobsterScripts {
    static let markdown = ###"""
(() => {
  const SKIP = new Set(['script','style','noscript','svg','head','template']);
  const baseUrl = location.href;

  // Resolve relative URLs to absolute
  function resolveUrl(href) {
    if (!href || href.startsWith('javascript:') || href.startsWith('#')) return href;
    try { return new URL(href, baseUrl).href; } catch { return href; }
  }

  // Escape Markdown special chars in text
  function escapeText(text) {
    return text
      .replace(/\\/g, '\\\\')
      .replace(/([*_~`\[\]|])/g, '\\$1');
  }

  // State tracking
  let listDepth = 0;
  let orderedCounters = [];
  let inPre = false;
  let inTable = false;

  function listIndent() { return '  '.repeat(listDepth); }

  function walk(el) {
    if (!el) return '';

    // Text node
    if (el.nodeType === 3) {
      const text = el.textContent || '';
      if (inPre) return text;
      // Collapse whitespace
      const collapsed = text.replace(/\s+/g, ' ');
      return collapsed === ' ' && !el.previousSibling && !el.nextSibling ? '' : collapsed;
    }

    if (el.nodeType !== 1) return '';
    const tag = el.tagName.toLowerCase();
    if (SKIP.has(tag)) return '';

    // Visibility check
    try {
      const s = getComputedStyle(el);
      if (s.display === 'none' || s.visibility === 'hidden') return '';
    } catch {}

    // Get children content
    function childContent() {
      let out = '';
      for (const c of el.childNodes) out += walk(c);
      return out;
    }

    switch (tag) {
      // ── Headings ──
      case 'h1': return '\n\n# ' + childContent().trim() + '\n\n';
      case 'h2': return '\n\n## ' + childContent().trim() + '\n\n';
      case 'h3': return '\n\n### ' + childContent().trim() + '\n\n';
      case 'h4': return '\n\n#### ' + childContent().trim() + '\n\n';
      case 'h5': return '\n\n##### ' + childContent().trim() + '\n\n';
      case 'h6': return '\n\n###### ' + childContent().trim() + '\n\n';

      // ── Block elements ──
      case 'p': return '\n\n' + childContent().trim() + '\n\n';
      case 'br': return '\n';
      case 'hr': return '\n\n---\n\n';

      // ── Inline formatting ──
      case 'strong': case 'b': {
        const inner = childContent().trim();
        return inner ? '**' + inner + '**' : '';
      }
      case 'em': case 'i': {
        const inner = childContent().trim();
        return inner ? '*' + inner + '*' : '';
      }
      case 's': case 'del': case 'strike': {
        const inner = childContent().trim();
        return inner ? '~~' + inner + '~~' : '';
      }
      case 'code': {
        if (inPre) return childContent();
        const inner = childContent();
        return inner ? '\x60' + inner + '\x60' : '';
      }

      // ── Code blocks ──
      case 'pre': {
        inPre = true;
        const inner = childContent();
        inPre = false;
        const lang = el.querySelector('code')?.className?.match(/language-(\w+)/)?.[1] || '';
        return '\n\n\x60\x60\x60' + lang + '\n' + inner.trim() + '\n\x60\x60\x60\n\n';
      }

      // ── Links ──
      case 'a': {
        const href = resolveUrl(el.getAttribute('href') || '');
        const inner = childContent().trim();
        const name = inner || el.getAttribute('aria-label') || el.getAttribute('title') || '';
        if (!name) return '';
        if (!href || href === '#' || href.startsWith('javascript:')) return name;
        return '[' + name + '](' + href + ')';
      }

      // ── Images ──
      case 'img': {
        const alt = el.getAttribute('alt') || '';
        const src = resolveUrl(el.getAttribute('src') || '');
        return src ? '![' + alt + '](' + src + ')' : '';
      }

      // ── Lists ──
      case 'ul': {
        listDepth++;
        orderedCounters.push(0);
        const inner = childContent();
        listDepth--;
        orderedCounters.pop();
        return '\n' + inner;
      }
      case 'ol': {
        listDepth++;
        orderedCounters.push(0);
        const inner = childContent();
        listDepth--;
        orderedCounters.pop();
        return '\n' + inner;
      }
      case 'li': {
        const parent = el.parentElement?.tagName?.toLowerCase();
        const isOrdered = parent === 'ol';
        const inner = childContent().trim();
        if (!inner) return '';
        if (isOrdered) {
          const counter = orderedCounters.length > 0
            ? ++orderedCounters[orderedCounters.length - 1] : 1;
          return listIndent() + counter + '. ' + inner + '\n';
        }
        return listIndent() + '- ' + inner + '\n';
      }

      // ── Blockquote ──
      case 'blockquote': {
        const inner = childContent().trim();
        if (!inner) return '';
        return '\n\n' + inner.split('\n').map(line => '> ' + line).join('\n') + '\n\n';
      }

      // ── Tables ──
      case 'table': {
        inTable = true;
        let out = '\n\n';
        const rows = el.querySelectorAll('tr');
        let headerDone = false;

        for (let i = 0; i < rows.length; i++) {
          const cells = rows[i].querySelectorAll('th, td');
          const isHeader = rows[i].querySelector('th') !== null;
          const cellTexts = [];
          for (const cell of cells) {
            let cellText = '';
            for (const c of cell.childNodes) cellText += walk(c);
            cellTexts.push(cellText.trim().replace(/\|/g, '\\|').replace(/\n/g, ' '));
          }

          out += '| ' + cellTexts.join(' | ') + ' |\n';

          if (isHeader && !headerDone) {
            out += '| ' + cellTexts.map(() => '---').join(' | ') + ' |\n';
            headerDone = true;
          }

          // First data row without headers — synthesize separator
          if (i === 0 && !isHeader && !headerDone) {
            out += '| ' + cellTexts.map(() => '---').join(' | ') + ' |\n';
            headerDone = true;
          }
        }

        inTable = false;
        return out + '\n';
      }
      case 'thead': case 'tbody': case 'tfoot':
        return childContent();
      case 'tr': case 'td': case 'th':
        // Handled by table walker above; fallback for orphaned elements
        return childContent();

      // ── Definition lists ──
      case 'dl': return '\n\n' + childContent() + '\n\n';
      case 'dt': return '\n**' + childContent().trim() + '**\n';
      case 'dd': return ': ' + childContent().trim() + '\n';

      // ── Figure ──
      case 'figure': return '\n\n' + childContent().trim() + '\n\n';
      case 'figcaption': return '\n*' + childContent().trim() + '*\n';

      // ── Details/Summary ──
      case 'details': return '\n\n' + childContent() + '\n\n';
      case 'summary': return '**' + childContent().trim() + '**\n\n';

      // ── Generic blocks ──
      case 'div': case 'section': case 'article': case 'main': case 'aside':
      case 'header': case 'footer': case 'nav':
        return '\n' + childContent() + '\n';

      case 'span': case 'small': case 'sub': case 'sup': case 'abbr':
      case 'time': case 'mark': case 'cite': case 'q':
        return childContent();

      default:
        return childContent();
    }
  }

  const raw = walk(document.body);
  // Clean up: collapse 3+ newlines to 2, trim
  return raw.replace(/\n{3,}/g, '\n\n').replace(/^\n+|\n+$/g, '').trim();
})()
"""###
    static let compact = ###"""
(() => {
  const TOKEN_BUDGET = 800;
  const CHARS_PER_TOKEN = 4;

  const INTERACTIVE_TAGS = new Set([
    'a','button','input','select','textarea','details','summary','label',
  ]);
  const INTERACTIVE_ROLES = new Set([
    'button','link','textbox','checkbox','radio','combobox','listbox',
    'menu','menuitem','tab','switch','slider','searchbox','spinbutton',
    'option','menuitemcheckbox','menuitemradio','treeitem',
  ]);
  const LANDMARK_TAGS = new Map([
    ['nav', 'Navigation'],
    ['main', 'Main Content'],
    ['header', 'Header'],
    ['footer', 'Footer'],
    ['aside', 'Sidebar'],
    ['form', 'Form'],
  ]);
  const LANDMARK_ROLES = new Map([
    ['navigation', 'Navigation'],
    ['main', 'Main Content'],
    ['banner', 'Header'],
    ['contentinfo', 'Footer'],
    ['complementary', 'Sidebar'],
    ['search', 'Search'],
    ['dialog', 'Dialog'],
  ]);

  function isVisible(el) {
    if (el.offsetWidth === 0 && el.offsetHeight === 0 && el.tagName !== 'INPUT') return false;
    const s = getComputedStyle(el);
    return s.display !== 'none' && s.visibility !== 'hidden' && s.opacity !== '0';
  }

  function isInteractive(el) {
    const tag = el.tagName.toLowerCase();
    if (INTERACTIVE_TAGS.has(tag)) {
      if (el.disabled) return false;
      if (tag === 'input' && el.type === 'hidden') return false;
      return true;
    }
    const role = el.getAttribute('role');
    if (role && INTERACTIVE_ROLES.has(role)) return true;
    if (el.contentEditable === 'true') return true;
    if (el.tabIndex >= 0 && el.getAttribute('tabindex') !== null) return true;
    return false;
  }

  function getRole(el) {
    const role = el.getAttribute('role');
    if (role) return role;
    const tag = el.tagName.toLowerCase();
    if (tag === 'a') return 'link';
    if (tag === 'button' || tag === 'summary') return 'button';
    if (tag === 'input') return el.type || 'text';
    if (tag === 'select') return 'select';
    if (tag === 'textarea') return 'textarea';
    if (tag === 'label') return 'label';
    return tag;
  }

  function getName(el) {
    return (
      el.getAttribute('aria-label') ||
      el.getAttribute('alt') ||
      el.getAttribute('title') ||
      el.getAttribute('placeholder') ||
      (el.tagName === 'INPUT' && (el.type === 'submit' || el.type === 'button') ? el.value : '') ||
      (el.id ? document.querySelector('label[for="' + el.id + '"]')?.textContent?.trim() : '') ||
      (el.children.length <= 2 ? el.textContent?.trim() : '') ||
      ''
    ).slice(0, 60);
  }

  function getValue(el) {
    const tag = el.tagName.toLowerCase();
    if (tag === 'input') {
      const type = el.type || 'text';
      if (type === 'checkbox' || type === 'radio') return el.checked ? 'checked' : 'unchecked';
      if (type === 'password') return el.value ? '****' : '';
      return el.value ? el.value.slice(0, 30) : '';
    }
    if (tag === 'textarea') return el.value ? el.value.slice(0, 30) : '';
    if (tag === 'select' && el.selectedOptions?.length) return el.selectedOptions[0].text.slice(0, 30);
    return '';
  }

  // Collect elements
  let idx = 0;
  let charsUsed = 0;
  const lines = [];
  let lastLandmark = '';

  // Page header
  const scrollY = window.scrollY;
  const scrollMax = document.documentElement.scrollHeight - window.innerHeight;
  const scrollPct = scrollMax > 0 ? Math.round((scrollY / scrollMax) * 100) : 0;
  const header = 'url: ' + location.href + ' | scroll: ' + scrollPct + '%';
  lines.push(header);
  charsUsed += header.length;

  // Walk DOM
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_ELEMENT);
  let node;
  while ((node = walker.nextNode())) {
    if (!isVisible(node)) continue;

    const tag = node.tagName.toLowerCase();
    if (['script','style','noscript','svg','path','meta','link','head','template'].includes(tag)) continue;

    // Check for landmark
    const role = node.getAttribute('role');
    const landmark = LANDMARK_TAGS.get(tag) || (role ? LANDMARK_ROLES.get(role) : null);
    if (landmark && landmark !== lastLandmark) {
      const sectionLine = '--- ' + landmark + ' ---';
      if (charsUsed + sectionLine.length > TOKEN_BUDGET * CHARS_PER_TOKEN) break;
      lines.push(sectionLine);
      charsUsed += sectionLine.length;
      lastLandmark = landmark;
    }

    // Only emit interactive elements
    if (!isInteractive(node)) continue;

    const elRole = getRole(node);
    const name = getName(node);
    const value = getValue(node);

    // Build compact line
    let line = '[' + idx + '] ' + elRole;
    if (name) line += ' "' + name.replace(/"/g, "'") + '"';
    if (value) line += ' val="' + value.replace(/"/g, "'") + '"';

    // Check token budget
    if (charsUsed + line.length > TOKEN_BUDGET * CHARS_PER_TOKEN) {
      lines.push('... (' + (document.querySelectorAll('a,button,input,select,textarea,[role]').length - idx) + ' more elements)');
      break;
    }

    // Annotate element with ref for clicking
    try { node.dataset.ref = String(idx); } catch {}

    lines.push(line);
    charsUsed += line.length;
    idx++;
  }

  return lines.join('\n');
})()
"""###
    static let semantic = ###"""
(() => {
  const __fridayInside = (el) =>
    (typeof __fridayShadow === 'function' && __fridayShadow(el)) || el.shadowRoot;
  const SKIP = new Set(['script','style','noscript','svg','head','meta','link','template']);

  const ROLE_MAP = {
    a: 'link', button: 'button', input: 'textbox', select: 'combobox',
    textarea: 'textbox', h1: 'heading', h2: 'heading', h3: 'heading',
    h4: 'heading', h5: 'heading', h6: 'heading', nav: 'navigation',
    main: 'main', header: 'banner', footer: 'contentinfo', aside: 'complementary',
    form: 'form', table: 'table', img: 'img', ul: 'list', ol: 'list', li: 'listitem',
    section: 'region', article: 'article', dialog: 'dialog', details: 'group',
    summary: 'button', progress: 'progressbar', meter: 'meter', output: 'status',
    label: 'label', legend: 'legend', fieldset: 'group', option: 'option',
    tr: 'row', td: 'cell', th: 'columnheader', caption: 'caption',
  };

  const INTERACTIVE_ROLES = new Set([
    'button','link','textbox','checkbox','radio','combobox','listbox',
    'menu','menuitem','tab','switch','slider','searchbox','spinbutton',
    'option','menuitemcheckbox','menuitemradio','treeitem',
  ]);

  // ── W3C Accessible Name Algorithm (simplified) ──
  function getAccessibleName(el) {
    // 1. aria-labelledby (highest priority)
    const labelledBy = el.getAttribute('aria-labelledby');
    if (labelledBy) {
      const ids = labelledBy.split(/\s+/);
      const parts = ids.map(id => {
        const ref = document.getElementById(id);
        return ref ? ref.textContent.trim() : '';
      }).filter(Boolean);
      if (parts.length > 0) return parts.join(' ').slice(0, 120);
    }

    // 2. aria-label
    const ariaLabel = el.getAttribute('aria-label');
    if (ariaLabel) return ariaLabel.slice(0, 120);

    // 3. alt (for images)
    const alt = el.getAttribute('alt');
    if (alt) return alt.slice(0, 120);

    // 4. title
    const title = el.getAttribute('title');
    if (title) return title.slice(0, 120);

    // 5. placeholder (for inputs)
    const placeholder = el.getAttribute('placeholder');
    if (placeholder) return placeholder.slice(0, 120);

    // 6. value (for buttons)
    if (el.tagName === 'INPUT' && (el.type === 'submit' || el.type === 'button')) {
      const val = el.getAttribute('value');
      if (val) return val.slice(0, 120);
    }

    // 7. Associated label
    if (el.id) {
      const label = document.querySelector('label[for="' + el.id + '"]');
      if (label) return label.textContent.trim().slice(0, 120);
    }

    // 8. Direct text content (only for leaf-ish elements)
    if (el.children.length <= 2) {
      const text = el.textContent.trim();
      if (text && text.length < 120) return text;
    }

    return '';
  }

  // ── XPath generation ──
  function getXPath(el) {
    const parts = [];
    let current = el;
    while (current && current.nodeType === 1) {
      let index = 1;
      let sibling = current.previousElementSibling;
      while (sibling) {
        if (sibling.tagName === current.tagName) index++;
        sibling = sibling.previousElementSibling;
      }
      const tag = current.tagName.toLowerCase();
      parts.unshift(tag + '[' + index + ']');
      current = current.parentElement;
    }
    return '/' + parts.join('/');
  }

  // ── Interactivity classification ──
  function classifyInteractivity(el) {
    const types = [];
    const tag = el.tagName.toLowerCase();

    // Native
    if (['a','button','input','select','textarea','details','summary'].includes(tag)) {
      if (tag === 'a' && !el.href) {} // anchor without href is not interactive
      else if (tag === 'input' && el.type === 'hidden') {} // hidden inputs
      else types.push('native');
    }

    // ARIA role
    const role = el.getAttribute('role');
    if (role && INTERACTIVE_ROLES.has(role)) types.push('aria');

    // Contenteditable
    if (el.contentEditable === 'true') types.push('contenteditable');

    // Focusable
    if (el.tabIndex >= 0 && el.getAttribute('tabindex') !== null) types.push('focusable');

    // Event listeners (check onclick and common inline handlers)
    if (el.onclick || el.onmousedown || el.onkeydown || el.onkeypress ||
        el.getAttribute('onclick') || el.getAttribute('onmousedown')) {
      types.push('listener');
    }

    return types;
  }

  // ── Disabled state with fieldset inheritance ──
  function isDisabled(el) {
    if (el.disabled) return true;
    // Check fieldset disabled inheritance
    let parent = el.parentElement;
    while (parent) {
      if (parent.tagName === 'FIELDSET' && parent.disabled) {
        // Exception: elements inside the first legend child are NOT disabled
        const firstLegend = parent.querySelector(':scope > legend');
        if (firstLegend && firstLegend.contains(el)) return false;
        return true;
      }
      parent = parent.parentElement;
    }
    return false;
  }

  // ── Walk the DOM ──
  function walk(el, depth, maxDepth) {
    if (!el || depth > maxDepth) return '';

    if (el.nodeType === 3) {
      const t = el.textContent.trim();
      return t ? '  '.repeat(depth) + 'text "' + t.slice(0, 100) + '"\n' : '';
    }

    if (el.nodeType !== 1) return '';
    const tag = el.tagName.toLowerCase();
    if (SKIP.has(tag)) return '';

    const style = getComputedStyle(el);
    if (style.display === 'none' || style.visibility === 'hidden') return '';

    const indent = '  '.repeat(depth);
    const role = el.getAttribute('role') || ROLE_MAP[tag] || '';
    const name = getAccessibleName(el);
    const interTypes = classifyInteractivity(el);
    const interactive = interTypes.length > 0;
    const disabled = interactive && isDisabled(el);

    let line = indent;
    line += role || tag;

    if (name) line += ' "' + name.slice(0, 80) + '"';

    if (interactive) {
      line += ' [' + interTypes.join(',') + ']';
      if (disabled) line += ' {disabled}';
      line += ' xpath=' + getXPath(el);
    }

    // Input state
    if (tag === 'input') {
      const type = el.type || 'text';
      line += ' type=' + type;
      if (type === 'checkbox' || type === 'radio') {
        line += el.checked ? ' [checked]' : ' [unchecked]';
      } else if (el.value) {
        line += ' value="' + el.value.slice(0, 50) + '"';
      }
    }
    if (tag === 'textarea' && el.value) {
      line += ' value="' + el.value.slice(0, 50) + '"';
    }
    if (tag === 'select') {
      const opts = Array.from(el.options || []).map(o => ({
        text: o.text.slice(0, 30),
        value: o.value,
        selected: o.selected,
      }));
      const selected = opts.find(o => o.selected);
      if (selected) line += ' selected="' + selected.text + '"';
      if (opts.length <= 10) {
        line += ' options=[' + opts.map(o => o.text).join('|') + ']';
      }
    }

    line += '\n';

    let out = line;
    for (const c of el.childNodes) {
      out += walk(c, depth + 1, maxDepth);
    }

    // Shadow DOM
    if (__fridayInside(el)) {
      for (const c of __fridayInside(el).childNodes) {
        out += walk(c, depth + 1, maxDepth);
      }
    }

    return out;
  }

  return walk(document.body, 0, 20);
})()
"""###
    static let forms = ###"""
(() => {
  function extractField(el) {
    const tag = el.tagName.toLowerCase();
    const type = (el.getAttribute('type') || tag).toLowerCase();

    // Skip non-user-facing inputs
    if (['hidden', 'submit', 'button', 'reset', 'image'].includes(type)) return null;

    const name = el.name || el.id || '';

    // Find label via multiple strategies
    const label =
      el.getAttribute('aria-label') ||
      (el.id ? document.querySelector('label[for="' + el.id + '"]')?.textContent?.trim() : null) ||
      el.closest('label')?.textContent?.trim() ||
      el.placeholder ||
      '';

    // Extract value based on type
    let value;
    if (tag === 'select') {
      const selected = el.options[el.selectedIndex];
      value = selected ? selected.textContent.trim() : '';
    } else if (type === 'checkbox' || type === 'radio') {
      value = el.checked;
    } else if (type === 'password') {
      value = el.value ? '••••' : '';
    } else if (el.isContentEditable) {
      value = el.textContent?.trim()?.slice(0, 200) || '';
    } else {
      value = el.value || '';
    }

    return {
      tag,
      type,
      name,
      label: label.slice(0, 80),
      value: typeof value === 'string' ? value.slice(0, 200) : value,
      required: !!el.required,
      disabled: !!el.disabled,
      ref: el.dataset?.ref || null,
    };
  }

  const result = { forms: [], orphanFields: [] };

  // Collect forms
  for (const form of document.forms) {
    const fields = [];
    for (const el of form.elements) {
      const field = extractField(el);
      if (field) fields.push(field);
    }
    result.forms.push({
      id: form.id || '',
      name: form.name || '',
      action: form.action || '',
      method: (form.method || 'get').toUpperCase(),
      fields,
    });
  }

  // Collect orphan fields (not in a <form>)
  const allInputs = document.querySelectorAll(
    'input, textarea, select, [contenteditable="true"]'
  );
  for (const el of allInputs) {
    if (!el.form) {
      const field = extractField(el);
      if (field) result.orphanFields.push(field);
    }
  }

  return result;
})()
"""###
}
