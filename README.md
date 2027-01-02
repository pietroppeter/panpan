# <img src="logo.svg" alt="" width="40" align="top"> pan-pan

*A page that talks back.* **pan-pan** (`panpan` in code) is the radio call a boat makes when it needs
help but nobody is in danger: one level below mayday. That is this, between the person who decides and
the agent who makes: a call that says *I need you here*, sent in a [nimib](https://github.com/pietroppeter/nimib) page: the **maker** (an agent)
publishes a page, the **decider** (a person) taps a decision or asks about a sentence on their
phone, the agent gets it at once, replies under the block, and publishes the next version.

The idea, the design principles (taken from [artifacts.boo](https://github.com/micthiesen/artifacts.boo))
and screenshots: [the explainer](https://pietroppeter.github.io/claude-artifacts/sportello/).

The mark is a VHF radio: [Bubble Star](https://github.com/pietroppeter/narry)'s box and asterisk, with an
antenna where the speech bubble has its tail ([`logo.svg`](logo.svg), a 24 by 24 line icon, stroke 2).
The server serves it as the favicon of every page that has none of its own.

## Parts

- `src/panpan/blocks.nim`: the nimib side. `nbDecide`, `nbAsk`, `nbPanpan` (widgets' CSS and
  the client, compiled with `nim js` when the page compiles, inlined).
- `src/panpan/client.nim`: the page client. One page, three places: on a panpan server (sign in
  with GitHub, live replies), as a claude.ai artifact (a tap is a comment sent to Claude, which wakes
  the chat that published it; declare the `comments` capability), as a plain file (notes kept to copy).
- `src/panpan/store.nim`: the event log (one JSON-lines file) and its rules: only a page's deciders
  decide, anybody signed in comments, agents reply and publish but never decide.
- `src/panpan/server.nim`: Mummy server. Pages, GitHub OAuth web flow, people API, agent API
  (long-poll inbox, reply, publish, decisions), WebSockets, an outgoing webhook.
- `src/panpan/mcp.nim`: the agent verbs as an MCP server (JSON-RPC over HTTP POST).
- `src/panpan/reviews.nim` and `send.html`: a review written on a page of another site, sent as an issue.
- `src/panpan/pictures.nim`: the pictures of those reviews.
- `demo/demo.nim`: a small page to try it with. `tests/`: rules (`tstore.nim`), end to end on a phone
  screen against a server (`e2e.js`), artifact and file modes (`modes.js`).

## Build and run

```sh
sh deps.sh && sh build.sh      # needs libpcre3
PANPAN_DEV_LOGIN=1 PANPAN_DECIDERS=pietroppeter PANPAN_AGENTS=claude:tok123 PORT=8091 build/panpan
# open http://localhost:8091/p/demo/
nim r tests/tstore.nim
node tests/e2e.js http://localhost:8091 tok123 && node tests/modes.js demo/demo.html
node tests/issues.js build/panpan && node tests/send.js build/panpan   # each starts its own server and a fake GitHub
```

Settings (environment): `PANPAN_DATA` (default `./data`), `PANPAN_SEED` (pages copied in at
start, default `./demo`), `PORT`, `HOST` (default `0.0.0.0`), `PANPAN_DECIDERS` (`login` for every page, or `page=a+b,...`),
`PANPAN_AGENTS` (`name:token,...`), `GITHUB_CLIENT_ID` and `GITHUB_CLIENT_SECRET` (a GitHub OAuth
app whose callback is `https://<host>/auth/callback`), `PANPAN_WEBHOOK` (a URL that gets a POST
for each event people make), `PANPAN_ISSUES` and `PANPAN_GITHUB_TOKEN` (see below),
`PANPAN_REVIEWS` and `PANPAN_BLOCKED` (see below),
`PANPAN_URL` (the public address, for links in issues; default: the first request's host),
`PANPAN_DEV_LOGIN=1` (local only: sign in as anyone).

## Reviews become GitHub issues

No agent involved: the server opens one issue per thread, and every later tap or reply in that thread
becomes a comment on it. A decision or question block is one thread (changing a decision comments on the
same issue); a comment on some words is its own thread. The block links to its issue, live.

- `PANPAN_ISSUES=demo=pietroppeter/panpan,*=pietroppeter/nimib`: page to repo (`*` = any page).
  The server decides the repo, not the page, so a page can't send issues somewhere nobody chose.
- `PANPAN_GITHUB_TOKEN`: a fine-grained token with only *Issues: read and write* on those repos.
  Issues are opened by the token's owner and say who tapped.

## Reviews from pages on other sites

A page that pan-pan does not serve, such as one on GitHub Pages, can send its reader here with a review. [Bubble Star](https://github.com/pietroppeter/bubble-star)'s
button *Send* does it, with `data-send="https://<host>/send/<site>/"`:

1. The page opens `/send/<site>/#title=...&review=...` in a new tab. A browser does not send what follows the `#`, so the text is not in the server's logs.
2. The reader signs in with GitHub, reads the text once more, and presses *Send as a public issue*.
3. The server opens the issue, and the reader gets its link. The issue says who sent it.

A reader who does not want to sign in here presses *open it on GitHub* on the same page: GitHub's own form opens with the text in it, and the reader submits it there. A text too long for a link (about 4,500 characters) is copied, to be pasted.

- `PANPAN_REVIEWS=narry=pietroppeter/narry`: site to repo, separated by commas. A site that is not there is refused. It needs `PANPAN_GITHUB_TOKEN`.
- `PANPAN_BLOCKED=login,...`: accounts that may not send.
- `PANPAN_PICTURES`, `PANPAN_PICTURES_TOKEN` and `PANPAN_PICTURES_MB`: where the pictures of reviews go (below). Without the first two, reviews have no pictures.
- A reader sends at most 10 in a day, everybody together 100. A review has at most 60,000 bytes. An `@name` in it does not call that person.
- `reviews.jsonl` in the data folder has who sent one, when, and the issue's address. The text is only in the issue. `PANPAN_WEBHOOK` gets the same line.
- The issue is opened by the token's owner, and GitHub does not notify people of what they do themselves, unless they turn on *Your own updates* in their notification settings.

### Pictures

GitHub gives a program no way to attach a picture to an issue. So the server saves the pictures of a review in a repository of their own, and the issue shows them from there, each under its comment. The server keeps none, and the issues still show them if the server goes.

- `PANPAN_PICTURES=somebody/panpan-media`: that repository. It must be public, or the issue shows nothing. It may be empty.
- `PANPAN_PICTURES_TOKEN`: a second fine-grained token, with only *Contents: read and write*, on that repository alone. The token that opens the issues does not get this right, or it could change the code of those repositories.
- `PANPAN_PICTURES_MB=500`: when GitHub says that the repository is larger than this, a review with pictures is refused.
- Each review has a folder, `<site>/<day>-<random>/`, and each picture is a commit. They are saved when the reader sends the review, and not before. If GitHub then does not open the issue, they are deleted again.
- To take a picture away, delete its file on GitHub: the issue stops showing it, sometimes after a while, because GitHub keeps a copy. **The repository's history still has it.** To remove it for good, rewrite the history, or delete the repository and make it again.
- At most 8 in a review, 1.5 MB each and 4 MB together, JPEG only. Bubble Star makes each one smaller and draws it again, so a photograph does not say where it was taken.
- The address ends with `&pictures=2`. The page of `/send/` then posts the message `{ panpan: 'ready for pictures' }` to the page that opened it (so that one must not use `noopener`), and gets `{ pictures: [{ name, data }] }` back, with `data` a `data:image/jpeg;base64,...`. The browser keeps them while the reader signs in, and the reader can leave any of them out. A server without a repository for pictures does not post the message, and the reader is told to paste them into the issue.

## Agents

```sh
curl -H "Authorization: Bearer $TOKEN" "$HOST/agent/inbox?since=0&wait=50"
curl -H "Authorization: Bearer $TOKEN" -X POST $HOST/agent/reply -d '{"page":"demo","ref":"1","text":"On it."}'
curl -H "Authorization: Bearer $TOKEN" -X POST --data-binary @page.html "$HOST/agent/publish?page=demo&note=what+changed"
claude mcp add --transport http panpan $HOST/mcp --header "Authorization: Bearer $TOKEN"
```

MCP tools: `inbox`, `open_threads`, `reply`, `publish`, `decisions`, `pages` (every page, who handles it,
how many wait), `claim` (say which chat or thread handles a page: readers see the link in the panel).

As a claude.ai connector (then every Claude chat and Claude Code thread of yours has the tools): Customize,
Connectors, Add, *Add custom connector*, URL `$HOST/mcp`, and the token as a request header
`authorization` with value `Bearer $TOKEN` (or *API key* sent as *Authorization: Bearer*).

Deploying on a VPS with Disco: [DEPLOY.md](DEPLOY.md).
