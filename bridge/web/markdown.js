/* Safe Markdown shared by transcript, thinking, and tool previews. */
(function(root) {
  const escape = value => String(value ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  function inline(text) {
    const slots = []; let sentinel = '\u0001';
    while (text.includes(sentinel)) sentinel += '\u0001';
    text = text.replace(/(`+)([\s\S]*?)\1|\\([\\`*_|<>])|\[([^\]\n]+)\]\(([^\s)]+)\)/g, (match, ticks, code, literal, label, destination) => {
      if (destination) {
        let url; try { url = new URL(destination); } catch { return match; }
        if (!['http:', 'https:'].includes(url.protocol)) return match;
        slots.push(`<a href="${escape(url.href)}" target="_blank" rel="noopener noreferrer">${escape(label)}</a>`);
      } else slots.push(literal ? escape(literal) : `<code>${escape(code)}</code>`);
      return sentinel + (slots.length - 1) + sentinel;
    });
    text = escape(text).replace(/\*\*(.+?)\*\*/g,'<strong>$1</strong>').replace(/\*([^*]+)\*/g,'<em>$1</em>').replace(/~~(.+?)~~/g,'<del>$1</del>');
    return text.replace(new RegExp(sentinel + '(\\d+)' + sentinel, 'g'), (_, id) => slots[Number(id)]);
  }
  function cells(line) {
    const parts = []; let part = '', code = 0;
    for (let i=0;i<line.length;i++) {
      if (line[i] === '\\' && line[i+1] === '|') { part += '|'; i++; continue; }
      if (line[i] === '`') { let n=1; while(line[i+n] === '`') n++; code = code === n ? 0 : (code || n); part += '`'.repeat(n); i+=n-1; }
      else if (line[i] === '|' && !code) { parts.push(part.trim()); part=''; }
      else part += line[i];
    }
    parts.push(part.trim()); if(parts[0] === '') parts.shift(); if(parts.at(-1) === '') parts.pop(); return parts;
  }
  const LANGUAGES = {
    lua: ['--\\[(?<eq>=*)\\[[\\s\\S]*?\\]\\k<eq>\\]|--[^\\n]*', 'and break continue do else elseif end export false for function goto if in local nil not or repeat return self then true type until while'],
    js: ['/\\*[\\s\\S]*?\\*/|//[^\\n]*', 'as async await break case catch class const continue default delete do else export extends false finally for from function if import in instanceof interface let new null of return static super switch this throw true try type typeof undefined var void while yield'],
    py: ['#[^\\n]*', 'and as assert async await break class continue def del elif else except False finally for from global if import in is lambda None nonlocal not or pass raise return self True try while with yield'],
    sh: ['#[^\\n]*', 'case do done elif else esac export fi for function if in local return then until while'],
    json: ['(?!)', 'true false null'],
  };
  const ALIASES = {luau:'lua',javascript:'js',jsx:'js',ts:'js',tsx:'js',typescript:'js',python:'py',bash:'sh',shell:'sh',powershell:'sh',yaml:'sh',yml:'sh',toml:'sh'};
  for (const language of Object.values(LANGUAGES)) {
    language.words = new Set(language[1].split(' '));
    language.pattern = new RegExp(`(?<note>${language[0]})|(?<text>"(?:\\\\.|[^"\\\\\\n])*"|'(?:\\\\.|[^'\\\\\\n])*'|\`(?:\\\\.|[^\`\\\\])*\`)|(?<number>\\b\\d[\\w.]*)|(?<word>[A-Za-z_$][\\w$]*)(?<call>(?=\\s*\\())?`, 'g');
  }
  // Every character is escaped here; only these fixed class names are markup.
  function highlight(code, name) {
    let id = String(name || '').toLowerCase(); id = ALIASES[id] || id;
    if (!id && /\blocal\s+\w|\bgame[:.]|\bend\s*$/.test(code)) id = 'lua';
    const language = Object.hasOwn(LANGUAGES, id) && LANGUAGES[id];
    if (!language || code.length > 60000) return escape(code);
    let html = '', last = 0;
    for (const match of code.matchAll(language.pattern)) {
      const group = match.groups;
      const kind = group.note !== undefined ? 'note' : group.text !== undefined ? 'text' : group.number !== undefined ? 'number' : language.words.has(group.word) ? 'key' : group.call !== undefined ? 'call' : '';
      if (!kind) continue;
      html += escape(code.slice(last, match.index)) + `<span class="code-${kind}">${escape(match[0])}</span>`;
      last = match.index + match[0].length;
    }
    return html + escape(code.slice(last));
  }
  const ITEM = /^(\s*)([-*+]|\d+[.)])\s+(.*)$/;
  const indentOf = match => match[1].replace(/\t/g, '    ').length;
  function list(lines, index) {
    const first = lines[index].match(ITEM), indent = indentOf(first), ordered = /\d/.test(first[2]), items = [];
    while (index < lines.length) {
      const match = lines[index].match(ITEM);
      if (!match || indentOf(match) < indent) break;
      if (indentOf(match) > indent + 1) { const child = list(lines, index); items[items.length - 1] += child.html; index = child.index; continue; }
      if (/\d/.test(match[2]) !== ordered) break;
      const task = match[3].match(/^\[([ xX])\]\s+(.*)$/);
      items.push(task ? `<span class="md-task" aria-label="${task[1] === ' ' ? 'To do' : 'Done'}">${task[1] === ' ' ? '○' : '✓'}</span> ${inline(task[2])}` : inline(match[3]));
      index++;
    }
    const tag = ordered ? 'ol' : 'ul', start = ordered ? parseInt(first[2], 10) : 1;
    return {index, html: `<${tag}${start === 1 ? '' : ` start="${start}"`}>${items.map(item => `<li>${item}</li>`).join('')}</${tag}>`};
  }
  function render(value) {
    const lines = String(value || '').replace(/\r\n/g,'\n').split('\n'), out=[];
    for(let i=0;i<lines.length;i++) {
      const line=lines[i], fence=line.match(/^\s*(`{3,}|~{3,})(\S*)/);
      if(fence) {
        const code=[]; while(++i<lines.length && !new RegExp('^\\s*'+fence[1][0]+'{'+fence[1].length+',}\\s*$').test(lines[i])) code.push(lines[i]);
        out.push(`<div class="code-block"><div class="code-head"><span>${escape(fence[2] || 'code')}</span><button type="button" class="copy-code" aria-label="Copy code">Copy</button></div><pre tabindex="0" aria-label="Code block"><code>${highlight(code.join('\n'), fence[2])}</code></pre></div>`); continue;
      }
      const delimiter=i+1<lines.length ? cells(lines[i+1]) : [];
      if(line.includes('|') && delimiter.length && delimiter.every(s=>/^:?-+:?$/.test(s)) && delimiter.length===cells(line).length) {
        const head=cells(line), rows=[]; i++;
        while(i+1<lines.length && lines[i+1].trim() && lines[i+1].includes('|')) rows.push(cells(lines[++i]));
        const align=c=>delimiter[c]?.endsWith(':')?(delimiter[c].startsWith(':')?'center':'right'):'left';
        const row=(values, tag)=>'<tr>'+values.map((v,c)=>`<${tag} class="md-${align(c)}">${inline(v)}</${tag}>`).join('')+'</tr>';
        out.push('<div class="table-scroll" tabindex="0" role="region" aria-label="Scrollable table"><table><thead>'+row(head,'th')+'</thead><tbody>'+rows.map(r=>row(r,'td')).join('')+'</tbody></table></div>'); continue;
      }
      if(!line.trim()) continue;
      const heading=line.match(/^(#{1,6})\s+(.+)/); if(heading) {out.push(`<h${heading[1].length}>${inline(heading[2])}</h${heading[1].length}>`);continue;}
      if(/^\s*([-*_])(?:\s*\1){2,}\s*$/.test(line)){out.push('<hr>');continue;}
      if(/^>\s?/.test(line)){const quote=[];do quote.push(inline(lines[i].replace(/^>\s?/,'')));while(/^>\s?/.test(lines[i+1]||'')&&++i);out.push('<blockquote>'+quote.join('<br>')+'</blockquote>');continue;}
      if(ITEM.test(line)){const result=list(lines,i);out.push(result.html);i=result.index-1;continue;}
      out.push('<p>'+inline(line)+'</p>');
    }
    return out.join('');
  }
  root.UAIMarkdown={render,escape,inline,highlight};
  if(typeof module!=='undefined') module.exports=root.UAIMarkdown;
})(typeof window!=='undefined'?window:globalThis);
