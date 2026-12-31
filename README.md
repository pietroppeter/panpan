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
- `demo/demo.nim`: a small page to try it with. `tests/`: rules (`tstore.nim`), end to end on a phone
  screen against a server (`e2e.js`), artifact and file modes (`modes.js`).

## Build and run

```sh
sh deps.sh && sh build.sh      # needs libpcre3
PANPAN_DEV_LOGIN=1 PANPAN_DECIDERS=pietroppeter PANPAN_AGENTS=claude:tok123 PORT=8091 build/panpan
# open http://localhost:8091/p/demo/
nim r tests/tstore.nim
node tests/e2e.js http://localhost:8091 tok123 && node tests/modes.js demo/demo.html
node tests/issues.js build/panpan   # starts its own server and a fake GitHub
```

Settings (environment; each `PANPAN_*` is also read as `PANTELEGRAFO_*`, its name before the rename): `PANPAN_DATA` (default `./data`), `PANPAN_SEED` (pages copied in at
start, default `./demo`), `PORT`, `HOST` (default `0.0.0.0`), `PANPAN_DECIDERS` (`login` for every page, or `page=a+b,...`),
`PANPAN_AGENTS` (`name:token,...`), `GITHUB_CLIENT_ID` and `GITHUB_CLIENT_SECRET` (a GitHub OAuth
app whose callback is `https://<host>/auth/callback`), `PANPAN_WEBHOOK` (a URL that gets a POST
for each event people make), `PANPAN_ISSUES` and `PANPAN_GITHUB_TOKEN` (see below),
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
