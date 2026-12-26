# Deploy on the VPS with Disco

For `review.pietroppeter.xyz` (any host works: replace it below). Every step works from a phone.

1. **DNS.** At Porkbun, add an `A` record `review` pointing at the VPS (the same address as `counter`).
2. **GitHub OAuth app.** https://github.com/settings/applications/new
   - Application name: `sportello`
   - Homepage URL: `https://review.pietroppeter.xyz`
   - Authorization callback URL: `https://review.pietroppeter.xyz/auth/callback`
   - Register, then *Generate a new client secret*. Keep the client ID and the secret for step 3.
   It needs no scopes: sportello only asks GitHub who you are.
3. **Disco project.** In Disco, add a project from this repository (`pietroppeter/sportello`; give
   Disco's GitHub app access to it, since the repo is private), domain `review.pietroppeter.xyz`.
   Disco builds the `Dockerfile` and keeps `/data` (the event log and the pages) in the
   `sportello-data` volume from `disco.json`. Set these variables:
   - `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`: from step 2
   - `SPORTELLO_DECIDERS=pietroppeter`
   - `SPORTELLO_AGENTS=claude:<a long random token>` (for example the output of `openssl rand -hex 24`)
4. **Check.** Open `https://review.pietroppeter.xyz/p/demo/`, tap *Sign in*, *Sign in with GitHub*,
   then tap a choice. `curl -H "Authorization: Bearer <token>" https://review.pietroppeter.xyz/agent/open`
   should list it.
5. **Agents.** Give an agent the token, and add `review.pietroppeter.xyz` to its environment's
   allowed hosts (for Claude threads: Project settings, environment, Allowed domains).
