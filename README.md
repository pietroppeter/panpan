# pantelegrafo

*A page that talks back.* The name comes from Giovanni Caselli's *pantelegrafo* (1856), which sent
handwriting and drawings down a telegraph wire, years before the fax. This sends a page's questions
both ways in a [nimib](https://github.com/pietroppeter/nimib) page: the **maker** (an agent)
publishes a page, the **decider** (a person) taps a decision or asks about a sentence on their
phone, the agent gets it at once, replies under the block, and publishes the next version.

The idea, the design principles (taken from [artifacts.boo](https://github.com/micthiesen/artifacts.boo))
and screenshots: [the explainer](https://pietroppeter.github.io/claude-artifacts/sportello/).

## Parts

- `src/pantelegrafo/blocks.nim`: the nimib side. `nbDecide`, `nbAsk`, `nbPantelegrafo` (widgets' CSS and
  the client, compiled with `nim js` when the page compiles, inlined).
- `src/pantelegrafo/client.nim`: the page client. One page, three places: on a pantelegrafo server (sign in
  with GitHub, live replies), as a claude.ai artifact (a tap is a comment sent to Claude, which wakes
  the chat that published it; declare the `comments` capability), as a plain file (notes kept to copy).
- `src/pantelegrafo/store.nim`: the event log (one JSON-lines file) and its rules: only a page's deciders
  decide, anybody signed in comments, agents reply and publish but never decide.
- `src/pantelegrafo/server.nim`: Mummy server. Pages, GitHub OAuth web flow, people API, agent API
  (long-poll inbox, reply, publish, decisions), WebSockets, an outgoing webhook.
- `src/pantelegrafo/mcp.nim`: the agent verbs as an MCP server (JSON-RPC over HTTP POST).
- `demo/demo.nim`: a small page to try it with. `tests/`: rules (`tstore.nim`), end to end on a phone
  screen against a server (`e2e.js`), artifact and file modes (`modes.js`).

## Build and run

```sh
sh deps.sh && sh build.sh      # needs libpcre3
PANTELEGRAFO_DEV_LOGIN=1 PANTELEGRAFO_DECIDERS=pietroppeter PANTELEGRAFO_AGENTS=claude:tok123 PORT=8091 build/pantelegrafo
# open http://localhost:8091/p/demo/
nim r tests/tstore.nim
node tests/e2e.js http://localhost:8091 tok123 && node tests/modes.js demo/demo.html
node tests/issues.js build/pantelegrafo   # starts its own server and a fake GitHub
```

Settings (environment): `PANTELEGRAFO_DATA` (default `./data`), `PANTELEGRAFO_SEED` (pages copied in at
start, default `./demo`), `PORT`, `HOST` (default `0.0.0.0`), `PANTELEGRAFO_DECIDERS` (`login` for every page, or `page=a+b,...`),
`PANTELEGRAFO_AGENTS` (`name:token,...`), `GITHUB_CLIENT_ID` and `GITHUB_CLIENT_SECRET` (a GitHub OAuth
app whose callback is `https://<host>/auth/callback`), `PANTELEGRAFO_WEBHOOK` (a URL that gets a POST
for each event people make), `PANTELEGRAFO_ISSUES` and `PANTELEGRAFO_GITHUB_TOKEN` (see below),
`PANTELEGRAFO_URL` (the public address, for links in issues; default: the first request's host),
`PANTELEGRAFO_DEV_LOGIN=1` (local only: sign in as anyone).

## Reviews become GitHub issues

No agent involved: the server opens one issue per thread, and every later tap or reply in that thread
becomes a comment on it. A decision or question block is one thread (changing a decision comments on the
same issue); a comment on some words is its own thread. The block links to its issue, live.

- `PANTELEGRAFO_ISSUES=demo=pietroppeter/pantelegrafo,*=pietroppeter/nimib`: page to repo (`*` = any page).
  The server decides the repo, not the page, so a page can't send issues somewhere nobody chose.
- `PANTELEGRAFO_GITHUB_TOKEN`: a fine-grained token with only *Issues: read and write* on those repos.
  Issues are opened by the token's owner and say who tapped.

## Agents

```sh
curl -H "Authorization: Bearer $TOKEN" "$HOST/agent/inbox?since=0&wait=50"
curl -H "Authorization: Bearer $TOKEN" -X POST $HOST/agent/reply -d '{"page":"demo","ref":"1","text":"On it."}'
curl -H "Authorization: Bearer $TOKEN" -X POST --data-binary @page.html "$HOST/agent/publish?page=demo&note=what+changed"
claude mcp add --transport http pantelegrafo $HOST/mcp --header "Authorization: Bearer $TOKEN"
```

MCP tools: `inbox`, `open_threads`, `reply`, `publish`, `decisions`, `pages` (every page, who handles it,
how many wait), `claim` (say which chat or thread handles a page: readers see the link in the panel).

As a claude.ai connector (then every Claude chat and Claude Code thread of yours has the tools): Customize,
Connectors, Add, *Add custom connector*, URL `$HOST/mcp`, and the token as a request header
`authorization` with value `Bearer $TOKEN` (or *API key* sent as *Authorization: Bearer*).

Deploying on a VPS with Disco: [DEPLOY.md](DEPLOY.md).
