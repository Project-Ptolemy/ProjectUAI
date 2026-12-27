'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const markdown = require('../web/markdown');

test('assistant and tool Markdown render explicit HTTP links with escaped labels and destinations', () => {
  const html = markdown.render('Read [Roblox documentation](https://create.roblox.com/docs?q=one&lang=en) and [local docs](http://127.0.0.1:8790/).');
  assert.match(html, /href="https:\/\/create\.roblox\.com\/docs\?q=one&amp;lang=en"/);
  assert.match(html, /target="_blank" rel="noopener noreferrer">Roblox documentation<\/a>/);
  assert.match(html, /href="http:\/\/127\.0\.0\.1:8790\/"/);
  const escaped = markdown.render('[<img src=x onerror=alert>](https://example.com/"attack)');
  assert.doesNotMatch(escaped, /<img|"attack"/);
  assert.match(escaped, /&lt;img/);
});

test('Markdown never turns executable, relative or malformed destinations into links', () => {
  for (const destination of ['javascript:alert', 'data:text/html,attack', 'file:///private', '/api/command', 'https://', '//example.com']) {
    assert.doesNotMatch(markdown.render('[unsafe](' + destination + ')'), /<a\b/);
  }
  assert.doesNotMatch(markdown.render('`[literal](https://example.com)`'), /<a\b/);
  assert.doesNotMatch(markdown.render('```lua\n[code](https://example.com)\n```'), /<a\b/);
  assert.match(markdown.render('`[literal](https://example.com)`'), /<code>\[literal\]/);
});

test('code highlighting escapes everything it did not generate', () => {
  const hostile = 'local a = "<img src=x onerror=alert(1)>" -- </span><script>\n--[==[ <b>\n]] ]==] f(<i>1)';
  for (const language of ['lua', 'js', 'python', 'bash', 'json', 'constructor', '']) {
    const html = markdown.highlight(hostile, language);
    assert.doesNotMatch(html.replace(/<\/?span(?: class="code-(?:note|text|number|key|call)")?>/g, ''), /[<>]/, language);
    const text = html.replace(/<[^>]+>/g, '').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, '&');
    assert.equal(text, hostile, 'copying keeps the exact source: ' + language);
  }
  assert.match(markdown.highlight('local x', 'luau'), /<span class="code-key">local<\/span> x/);
});

test('nested lists, tasks, rules and quotes keep their structure', () => {
  assert.equal(markdown.render('- a\n  - b\n- c'), '<ul><li>a<ul><li>b</li></ul></li><li>c</li></ul>');
  assert.equal(markdown.render('3. a\n4. b'), '<ol start="3"><li>a</li><li>b</li></ol>');
  assert.equal(markdown.render('> a\n> b\n\n---'), '<blockquote>a<br>b</blockquote><hr>');
  assert.match(markdown.render('- [x] done'), /aria-label="Done">✓<\/span> done/);
});
