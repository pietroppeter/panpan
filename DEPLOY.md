# Deploy on the VPS with Disco

For `panpan.pietroppeter.xyz` (any host works: replace it below). Every step works from a phone.

1. **DNS.** At Porkbun, add an `A` record `panpan` pointing at the VPS (the same address as `counter`).
2. **GitHub OAuth app.** https://github.com/settings/applications/new
   - Application name: `panpan`
   - Homepage URL: `https://panpan.pietroppeter.xyz`
   - Redirect URI (older forms call it "Authorization callback URL"; leave wildcard matching off): `https://panpan.pietroppeter.xyz/auth/callback`
   - Register, then *Generate a new client secret*. Keep the client ID and the secret for step 3.
   It needs no scopes: panpan only asks GitHub who you are.
3. **Disco project.** In Disco, add a project from this repository (`pietroppeter/panpan`; give
   Disco's GitHub app access to it, since the repo is private), domain `panpan.pietroppeter.xyz`.
   Disco builds the `Dockerfile` and keeps `/data` (the event log and the pages) in the
   `pantelegrafo-data` volume (its name from before the rename: keep it, it holds the log) from `disco.json`. Set these variables:
   - `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`: from step 2
   - `PANPAN_DECIDERS=pietroppeter`
   - `PANPAN_AGENTS=claude:<a long random token>` (for example the output of `openssl rand -hex 24`)
4. **Check.** Open `https://panpan.pietroppeter.xyz/p/demo/`, tap *Sign in*, *Sign in with GitHub*,
   then tap a choice. `curl -H "Authorization: Bearer <token>" https://panpan.pietroppeter.xyz/agent/open`
   should list it.
5. **Agents.** Give an agent the token, and add `panpan.pietroppeter.xyz` to its environment's
   allowed hosts (for Claude threads: Project settings, environment, Allowed domains).
6. **Issues (optional).** Make a [fine-grained token](https://github.com/settings/personal-access-tokens/new)
   with *Repository access* set to the repos reviews should land in and *Issues: read and write*, nothing
   else. In Disco add `PANPAN_GITHUB_TOKEN=<it>` and `PANPAN_ISSUES=*=pietroppeter/<repo>`.
   For [reviews from pages on other sites](README.md#reviews-from-pages-on-other-sites) add `PANPAN_REVIEWS=<site>=pietroppeter/<repo>`, and check that
   `https://<host>/send/<site>/` opens.
7. **Connector (optional).** In claude.ai: Customize, Connectors, Add, *Add custom connector*. URL
   `https://panpan.pietroppeter.xyz/mcp`; request header `authorization` = `Bearer <agent token>`.
