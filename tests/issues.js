// Reviews become GitHub issues, with no agent: a fake GitHub API records what the server sends.
// Starts its own mock and server:   node tests/issues.js build/pantelegrafo
const { chromium, devices } = require('playwright');
const http = require('http');
const { spawn } = require('child_process');
const fs = require('fs'), os = require('os'), path = require('path');
const ok = (cond, what) => { if (!cond) { console.log('✗ ' + what); process.exit(1); } console.log('✓ ' + what); };
const sleep = ms => new Promise(r => setTimeout(r, ms));

const calls = [];
const mock = http.createServer((req, res) => {
  let body = '';
  req.on('data', c => body += c);
  req.on('end', () => {
    calls.push({ method: req.method, url: req.url, auth: req.headers.authorization, body: JSON.parse(body || '{}') });
    const m = req.url.match(/^\/repos\/([^/]+\/[^/]+)\/issues(\/(\d+)\/comments)?$/);
    if (!m) { res.writeHead(404); return res.end('{}'); }
    res.writeHead(201, { 'Content-Type': 'application/json' });
    const n = m[3] ? +m[3] : calls.filter(c => !c.url.includes('/comments')).length;
    res.end(JSON.stringify({ number: n, html_url: `https://github.com/${m[1]}/issues/${n}` }));
  });
});

(async () => {
  await new Promise(r => mock.listen(8095, r));
  const data = fs.mkdtempSync(path.join(os.tmpdir(), 'pt-issues-'));
  const server = spawn(process.argv[2], [], { stdio: 'inherit', env: { ...process.env, PORT: '8094',
    PANTELEGRAFO_DATA: data, PANTELEGRAFO_DEV_LOGIN: '1', PANTELEGRAFO_DECIDERS: 'pietroppeter',
    PANTELEGRAFO_AGENTS: 'claude:tok123', PANTELEGRAFO_ISSUES: 'demo=octo/reviews',
    PANTELEGRAFO_GITHUB_TOKEN: 'ghtest', PANTELEGRAFO_GITHUB_API: 'http://localhost:8095' } });
  try {
    await sleep(1500);
    const base = 'http://localhost:8094';
    const browser = await chromium.launch();
    const page = await (await browser.newContext({ ...devices['iPhone 13'] })).newPage();
    page.on('pageerror', e => console.log('page error:', e.message));
    await page.goto(base + '/auth/dev?as=pietroppeter&back=/p/demo/');
    await page.waitForSelector('.sp-dock-btn:text("@pietroppeter")');

    const card = page.locator('.sp-decide[data-sp-id="version"]');
    await card.locator('textarea').fill('Feedback first.');
    await card.locator('.sp-opt[data-choice="0.9.0"]').click();
    await page.waitForSelector('.sp-decide[data-sp-id="version"] a.sp-issue');
    const first = calls[0];
    ok(first && first.method === 'POST' && first.url === '/repos/octo/reviews/issues', 'a decision opens an issue in the page\'s repo');
    ok(first.auth === 'Bearer ghtest', 'with the server\'s token');
    ok(first.body.title.startsWith('[demo] Which version'), 'titled with the block\'s question: ' + first.body.title);
    ok(first.body.body.includes('@pietroppeter chose **0.9.0**') && first.body.body.includes('> Feedback first.'), 'body says who chose what, and why');
    ok(first.body.body.includes('/p/demo/'), 'and links back to the page');
    ok((await card.locator('a.sp-issue').getAttribute('href')) === 'https://github.com/octo/reviews/issues/1', 'the card links to its issue, live');

    // same block again: a comment on the same issue, not a new one
    await card.locator('.sp-opt[data-choice="1.0.0"]').click();
    await sleep(800);
    ok(calls[1] && calls[1].url === '/repos/octo/reviews/issues/1/comments' && calls[1].body.body.includes('**1.0.0**'),
       'changing the decision comments on the same issue');

    // an agent reply in that thread is mirrored too
    const last = (await (await fetch(base + '/api/p/demo/events')).json()).pop();
    await fetch(base + '/agent/reply', { method: 'POST', headers: { Authorization: 'Bearer tok123' },
      body: JSON.stringify({ page: 'demo', ref: String(last.seq), text: 'Noted, 1.0.0 then.' }) });
    await sleep(800);
    ok(calls[2] && calls[2].url.endsWith('/issues/1/comments') && calls[2].body.body.includes('🤖 claude replied'),
       'the agent\'s reply lands on the issue as a comment');

    // after a restart, the server still knows which issue is which
    ok(fs.existsSync(path.join(data, 'issues.json')), 'issue numbers are kept in issues.json');
    const kept = await (await fetch(base + '/api/p/demo/issues')).json();
    ok(Object.values(kept).every(i => i.number === 1), 'both taps map to issue #1');
    await browser.close();
  } finally { server.kill(); mock.close(); }
})();
