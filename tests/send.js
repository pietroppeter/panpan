// A review from a page on another site becomes an issue: a fake GitHub API records what the server sends.
// Starts its own mock and server:   node tests/send.js build/panpan [shots dir]
const { chromium, devices } = require('playwright');
const http = require('http');
const { spawn } = require('child_process');
const fs = require('fs'), os = require('os'), path = require('path');
const shots = process.argv[3];
const ok = (cond, what) => { if (!cond) throw new Error('✗ ' + what); console.log('✓ ' + what); };
const sleep = ms => new Promise(r => setTimeout(r, ms));
const calls = [], hooks = [];
let down = false, noIssues = false, size = 0;
const album = new Map(), media = '/repos/octo/media';   // the repository of the pictures: path -> { content, sha }
const mock = http.createServer((req, res) => {
  let body = '';
  req.on('data', c => body += c);
  req.on('end', () => {
    if (req.url === '/hook') { hooks.push(JSON.parse(body)); return res.end('ok'); }
    if (down) { res.writeHead(503); return res.end('{}'); }
    if (req.url.startsWith(media)) {
      const at = decodeURIComponent(req.url.slice((media + '/contents/').length)), answer = (code, j) => { res.writeHead(code, { 'Content-Type': 'application/json' }); res.end(JSON.stringify(j)); };
      if (req.headers.authorization !== 'Bearer picstest') return answer(403, {});
      if (req.method === 'GET') return answer(200, { size });
      const j = JSON.parse(body);
      if (req.method === 'PUT') { if (album.has(at)) return answer(422, {}); album.set(at, { content: j.content, sha: 'sha' + album.size });
        return answer(201, { content: { sha: album.get(at).sha, download_url: 'https://raw.githubusercontent.com/octo/media/main/' + at } }); }
      if (req.method === 'DELETE') { if (album.get(at)?.sha !== j.sha) return answer(409, {}); album.delete(at); return answer(200, {}); }
    }
    if (noIssues) { res.writeHead(503); return res.end('{}'); }
    calls.push({ url: req.url, auth: req.headers.authorization, body: JSON.parse(body) });
    res.writeHead(201, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ number: calls.length, html_url: 'https://github.com/octo/reviews/issues/' + calls.length }));
  });
});

(async () => {
  await new Promise(r => mock.listen(8097, r));
  const data = fs.mkdtempSync(path.join(os.tmpdir(), 'pp-send-')), base = 'http://localhost:8096';
  const server = spawn(process.argv[2], [], { stdio: 'inherit', env: { ...process.env, PORT: '8096', PANPAN_DATA: data, PANPAN_DEV_LOGIN: '1',
    PANPAN_REVIEWS: 'pages=octo/reviews', PANPAN_BLOCKED: 'Noisy', PANPAN_PICTURES: 'octo/media', PANPAN_PICTURES_TOKEN: 'picstest', PANPAN_PICTURES_MB: '1', PANPAN_GITHUB_TOKEN: 'ghtest', PANPAN_GITHUB_API: 'http://localhost:8097', PANPAN_WEBHOOK: 'http://localhost:8097/hook' } });
  const browser = await chromium.launch();
  try {
    await sleep(1500);
    const text = '# Review of “A page”\n\n100% & "more" #2 è così, @somebody and me@home.org\n' + 'a long line '.repeat(1500) + 'the end';
    const context = await browser.newContext({ ...devices['iPhone 13'] }), page = await context.newPage(), asked = [], errors = [];
    page.on('request', r => asked.push(r.url())); page.on('pageerror', e => errors.push(e.message)); page.on('console', m => m.type() === 'error' && errors.push(m.text()));
    const shot = async n => { if (shots) await page.screenshot({ path: path.join(shots, 'send-' + n + '.png') }); };
    await page.goto(base + '/send/pages/'); ok(await page.isVisible('#empty') && !await page.isVisible('#form'), 'without a review, the page says where one comes from');
    // as Bubble Star opens it, without the last slash too
    await page.goto('about:blank'); await page.goto(base + '/send/pages#title=' + encodeURIComponent('Review of “A page”') + '&review=' + encodeURIComponent(text));
    await page.waitForSelector('#go:text("Sign in with GitHub")');
    ok(await page.inputValue('#text') === text && await page.inputValue('#title') === 'Review of “A page”', 'the review is there, whole');
    ok(page.url() === base + '/send/pages/', 'and no longer in the address'); await shot('1-sign-in');
    // without signing in to pan-pan: GitHub's own form. This text is too long for a link, so it is copied
    await context.grantPermissions(['clipboard-read', 'clipboard-write']);
    await context.route('https://github.com/**', r => r.fulfill({ contentType: 'text/html', body: 'GitHub' }));
    const direct = async () => { const [tab] = await Promise.all([context.waitForEvent('page'), page.click('#direct')]); await tab.waitForLoadState(); const u = new URL(tab.url()); await tab.close(); return u; };
    const longer = await direct();
    ok(longer.pathname === '/octo/reviews/issues/new' && /^\(Paste/.test(longer.searchParams.get('body')), 'a long text is not put in the address of GitHub\'s form');
    await page.waitForSelector('#said:text("Copied")'); ok(await page.evaluate(() => navigator.clipboard.readText()) === text, 'it is copied, whole');
    const words = '100% & "more" #2 è così\nA last line.'; await page.fill('#text', words); await shot('1-short');
    const shorter = await direct();
    ok(shorter.searchParams.get('body') === words && shorter.searchParams.get('title') === 'Review of “A page”', 'a short one is in GitHub\'s form already');
    await page.fill('#text', text);
    ok((await fetch(base + '/api/send/pages', { method: 'POST', body: '{"text":"x"}' })).status === 401, 'nobody sends without signing in');

    await page.goto(base + '/auth/dev?as=reader&back=/send/pages/');
    await page.waitForSelector('#go:text("Send as a public issue")');
    ok(await page.inputValue('#text') === text, 'after signing in, the text is still there'); await shot('2-send');
    down = true; await page.click('#go'); await page.waitForSelector('#said.bad'); down = false;
    ok(await page.inputValue('#text') === text && /still here/.test(await page.textContent('#said')), 'GitHub does not answer: the reader is told, and keeps the text');
    await page.click('#go'); await page.waitForSelector('#said a'); await shot('3-sent');
    ok(await page.getAttribute('#said a', 'href') === 'https://github.com/octo/reviews/issues/1', 'the reader gets the issue\'s address');
    const issue = calls[0];
    ok(issue.url === '/repos/octo/reviews/issues' && issue.auth === 'Bearer ghtest' && issue.body.title === 'Review of “A page”', 'the issue is in the repository of the settings');
    ok(issue.body.body.startsWith('@reader sent this review') && issue.body.body.includes('the end') && issue.body.body.includes('me@home.org'), 'it says who sent it, and has the whole text');
    ok(issue.body.body.includes('@\u200bsomebody'), 'a name in the text calls nobody');
    ok(hooks.length === 1 && hooks[0].who === 'reader' && !('text' in hooks[0]), 'the webhook is told');
    ok(!fs.readFileSync(path.join(data, 'reviews.jsonl'), 'utf8').includes('a long line'), 'the server keeps who and when, not the text');
    await page.reload(); ok(await page.isVisible('#empty'), 'what was sent is not offered again');
    ok(asked.every(u => !u.includes('review=') || u.includes('#')), 'the text was never in an address the server saw');

    // pictures: another site's page opens this one and holds them, as Bubble Star does; this page asks, and keeps them while the reader signs in
    await context.route('https://a.page/**', r => r.fulfill({ contentType: 'text/html', body: '<button>Send</button>' }));
    const home = await context.newPage(); await home.goto('https://a.page/');
    const jpeg = await home.evaluate(() => { const c = document.createElement('canvas'); c.width = 300; c.height = 200; const g = c.getContext('2d'); g.fillStyle = '#88a'; g.fillRect(0, 0, 300, 200); return c.toDataURL('image/jpeg', .7); });
    const review = '# Review\n\n## 1. On the whole page\n\nLook.\n\nScreenshots: review-1-1.jpg, review-1-2.jpg\n\n## 2. On the whole page\n\nMore.\n\nScreenshots: review-2-1.jpg';
    const open = async () => {
      const [tab] = await Promise.all([context.waitForEvent('page'), home.evaluate(([url, jpeg]) => {
        document.querySelector('button').onclick = () => { const w = window.open(url, '_blank'); addEventListener('message', e => { if (e.source === w && e.data.panpan === 'ready for pictures')
          w.postMessage({ pictures: ['review-1-1.jpg', 'review-1-2.jpg', 'review-2-1.jpg'].map(name => ({ name, data: jpeg })).concat({ name: 'x', data: 'https://elsewhere/x.jpg' }) }, new URL(url).origin); }); };
        document.querySelector('button').click();
      }, [base + '/send/pages/#title=Pictures&review=' + encodeURIComponent(review) + '&pictures=3', jpeg])]);
      tab.on('pageerror', e => errors.push(e.message)); await tab.waitForFunction(() => document.querySelectorAll('#pics img').length === 3); return tab;
    };
    const tab = await open(); ok(await tab.evaluate(() => window.opener === null), 'the pictures arrive, and the other tab is let go');
    await tab.goto(base + '/auth/dev?as=painter&back=/send/pages/'); await tab.waitForFunction(() => document.querySelectorAll('#pics img').length === 3);
    ok(true, 'after signing in, they are still there'); if (shots) await tab.screenshot({ path: path.join(shots, 'send-4-pictures.png'), fullPage: true });
    await tab.click('#pics li:nth-child(2) button'); ok(await tab.locator('#pics img').count() === 2, 'one is left out');
    noIssues = true; await tab.click('#go'); await tab.waitForSelector('#said.bad'); noIssues = false;
    ok(album.size === 0 && await tab.locator('#pics img').count() === 2, 'GitHub does not open the issue: the pictures are deleted again, and the reader has them all');
    await tab.click('#go'); await tab.waitForSelector('#said a');
    const shown = calls.at(-1).body.body, at = [...shown.matchAll(/!\[([^\]]*)\]\(https:\/\/raw\.githubusercontent\.com\/octo\/media\/main\/(pages\/\d{4}-\d\d-\d\d-[\w-]{12}\/[12]\.jpg)\)/g)];
    ok(at.length === 2 && album.size === 2 && /review-1-2\.jpg\n\n!\[review-1-1\.jpg\]\([^)]*\)\n\n## 2\.[\s\S]*Screenshots: review-2-1\.jpg\n\n!\[review-2-1\.jpg\]/.test(shown), 'the issue shows each under its own comment');
    ok(at.every(m => album.get(m[2]).content === jpeg.split(',')[1]), 'the repository has them, byte for byte'); ok(!fs.existsSync(path.join(data, 'pictures')), 'the server keeps none');
    const post = (url, body) => tab.evaluate(([u, b]) => fetch(u, { method: 'POST', body: JSON.stringify(b) }).then(r => r.status), [url, body]);
    const gif = 'data:image/jpeg;base64,' + Buffer.from('GIF89a').toString('base64'), big = 'data:image/jpeg;base64,' + Buffer.concat([Buffer.from([255, 216, 255]), Buffer.alloc(1.6e6), Buffer.from([255, 217])]).toString('base64');
    const before = calls.length;
    ok(await post('/api/send/pages', { text: 'x', pictures: [{ name: 'a.jpg', data: gif }] }) === 403 && await post('/api/send/pages', { text: 'x', pictures: [{ name: 'a.jpg', data: 'data:image/svg+xml;base64,AAAA' }] }) === 403, 'what is not a JPEG is refused');
    ok(await post('/api/send/pages', { text: 'x', pictures: [{ name: 'a.jpg', data: big }] }) === 403 && await post('/api/send/pages', { text: 'x', pictures: Array(9).fill({ name: 'a.jpg', data: jpeg }) }) === 403, 'so are one too large and nine');
    size = 1001; ok(await post('/api/send/pages', { text: 'x', pictures: [{ name: 'a.jpg', data: jpeg }] }) === 403 && calls.length === before && album.size === 2, 'when the repository is full, no more'); size = 0;
    await tab.close();
    // a server with no repository for pictures does not ask for them
    const plain = spawn(process.argv[2], [], { stdio: 'inherit', env: { ...process.env, PORT: '8095', PANPAN_DATA: data + '-plain', PANPAN_DEV_LOGIN: '1', PANPAN_REVIEWS: 'pages=octo/reviews', PANPAN_GITHUB_TOKEN: 'ghtest', PANPAN_GITHUB_API: 'http://localhost:8097' } });
    try {
      await sleep(1500);
      const [other] = await Promise.all([context.waitForEvent('page'), home.evaluate(([url]) => { window.asked = 0; addEventListener('message', () => window.asked++); document.querySelector('button').onclick = () => window.open(url, '_blank'); document.querySelector('button').click(); },
        ['http://localhost:8095/send/pages/#title=x&review=Look&pictures=2'])]);
      await other.waitForSelector('#picsaid:text("Paste yours into the issue")'); await sleep(300);
      ok(await home.evaluate(() => window.asked) === 0, 'without a repository for pictures, the reader is told to paste them'); if (shots) await other.screenshot({ path: path.join(shots, 'send-5-none.png') });
      await other.goto('http://localhost:8095/auth/dev?as=painter&back=/send/pages/');
      ok(await other.evaluate(j => fetch('/api/send/pages', { method: 'POST', body: JSON.stringify({ text: 'x', pictures: [{ name: 'a.jpg', data: j }] }) }).then(r => r.status), jpeg) === 403, 'and sending one anyway is refused'); await other.close();
    } finally { plain.kill(); }
    await home.close();

    await page.goto(base + '/auth/dev?as=reader&back=/send/pages/');
    const send = (body, site = 'pages') => page.evaluate(([b, s]) => fetch('/api/send/' + s, { method: 'POST', body: JSON.stringify(b) }).then(r => r.status), [body, site]);
    ok(await send({ text: ' ' }) === 403 && await send({ text: 'x'.repeat(60001) }) === 403, 'an empty review and one too long are refused');
    ok(await send({ text: 'x' }, 'elsewhere') === 404 && (await fetch(base + '/send/elsewhere/')).status === 404, 'a site that is not in the settings is refused');
    const codes = []; for (let i = 0; i < 10; i++) codes.push(await send({ title: 'è'.repeat(300), text: 'again' }));
    ok(codes.join() === [...Array(9).fill(200), 403].join(), 'ten in a day from one reader, no more: ' + codes);
    ok(calls.at(-1).body.title === 'è'.repeat(200), 'a long title is cut between letters');
    await page.goto(base + '/auth/dev?as=noisy&back=/send/pages/'); ok(await send({ text: 'x' }) === 403, 'a blocked account sends nothing');
    ok((await fetch(base + '/send/pages/')).headers.get('content-security-policy').includes("frame-ancestors 'none'"), 'no other site can show the page inside its own');
    ok(errors.filter(e => !/status of (401|403|404|502)/.test(e)).length === 0, 'no error in the page ' + errors);
  } catch (e) { console.log(e.message); process.exitCode = 1; } finally { await browser.close(); server.kill(); mock.close(); }
})();
