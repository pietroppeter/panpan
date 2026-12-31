# Deploy on the VPS with Disco

For `pantelegrafo.pietroppeter.xyz` (any host works: replace it below). Every step works from a phone.

1. **DNS.** At Porkbun, add an `A` record `pantelegrafo` pointing at the VPS (the same address as `counter`).
2. **GitHub OAuth app.** https://github.com/settings/applications/new
   - Application name: `pantelegrafo`
   - Homepage URL: `https://pantelegrafo.pietroppeter.xyz`
   - Redirect URI (older forms call it "Authorization callback URL"; leave wildcard matching off): `https://pantelegrafo.pietroppeter.xyz/auth/callback`
   - Register, then *Generate a new client secret*. Keep the client ID and the secret for step 3.
   It needs no scopes: pantelegrafo only asks GitHub who you are.
3. **Disco project.** In Disco, add a project from this repository (`pietroppeter/pantelegrafo`; give
   Disco's GitHub app access to it, since the repo is private), domain `pantelegrafo.pietroppeter.xyz`.
   Disco builds the `Dockerfile` and keeps `/data` (the event log and the pages) in the
   `pantelegrafo-data` volume from `disco.json`. Set these variables:
   - `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`: from step 2
   - `PANTELEGRAFO_DECIDERS=pietroppeter`
   - `PANTELEGRAFO_AGENTS=claude:<a long random token>` (for example the output of `openssl rand -hex 24`)
4. **Check.** Open `https://pantelegrafo.pietroppeter.xyz/p/demo/`, tap *Sign in*, *Sign in with GitHub*,
   then tap a choice. `curl -H "Authorization: Bearer <token>" https://pantelegrafo.pietroppeter.xyz/agent/open`
   should list it.
5. **Agents.** Give an agent the token, and add `pantelegrafo.pietroppeter.xyz` to its environment's
   allowed hosts (for Claude threads: Project settings, environment, Allowed domains).
