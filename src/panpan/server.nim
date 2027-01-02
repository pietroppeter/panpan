## panpan: a small Nim server between the people who decide and the agents who make.
##
## It serves nimib pages. On a page, a person signed in with GitHub can tap a decision, answer a
## question, or select some text and ask about it. Everything is one event in the log (store.nim).
## An agent reads its inbox (HTTP or MCP), replies in the thread, publishes a new version; the
## page shows replies and new versions live over a WebSocket.
##
##   PANPAN_DECIDERS=pietroppeter PANPAN_AGENTS=claude:secret \
##   GITHUB_CLIENT_ID=... GITHUB_CLIENT_SECRET=... ./panpan
##   PANPAN_DEV_LOGIN=1 ./panpan     # local: /auth/dev?as=login, no GitHub
import std/[os, strutils, json, locks, tables, times, sysrand, uri, base64]
import std/httpclient except HttpHeaders
from std/xmltree import nil
import pkg/mummy
import store, mcp, issues, reviews, pictures

const logoSvg = staticRead("../../logo.svg")   # the mark: a VHF radio, Bubble Star's box and star with an antenna

proc withIcon(html: string): string =
  ## A page without an icon of its own gets pan-pan's.
  if "rel=\"icon\"" in html or "rel=icon" in html: return html
  let link = "<link rel=\"icon\" href=\"/favicon.svg\" type=\"image/svg+xml\">"
  let at = html.find("<head>")
  if at >= 0: html[0 ..< at + 6] & link & html[at + 6 .. ^1] else: link & html

proc setting(name: string, default = ""): string =
  ## The setting PANPAN_<name>
  getEnv("PANPAN_" & name, default)

let
  dataDir = absolutePath(setting("DATA", "data"))
  pagesDir = dataDir / "pages"
  picturesDir = dataDir / "pictures"
  picturesRoom = setting("PICTURES_MB", "500").parseBiggestInt * 1_000_000
  port = getEnv("PORT", "8080").parseInt
  address = getEnv("HOST", "0.0.0.0")  # Mummy defaults to localhost, unreachable from outside a container
  devLogin = setting("DEV_LOGIN") == "1"
  ghId = getEnv("GITHUB_CLIENT_ID")
  ghSecret = getEnv("GITHUB_CLIENT_SECRET")
  webhook = setting("WEBHOOK")   # POSTed every event people make (ntfy, a CI dispatch...)
  issueRepos = parseRepos(setting("ISSUES"))   # page -> repo where reviews become issues
  issueToken = setting("GITHUB_TOKEN")
  githubApi = setting("GITHUB_API", "https://api.github.com")   # tests point it at a mock
  issuesFile = dataDir / "issues.json"
  reviewRepos = parseRepos(setting("REVIEWS"))   # site -> repo where reviews from its pages become issues
  blocked = setting("BLOCKED").toLowerAscii.split(',')   # logins that may not send one

var
  st = openStore(dataDir / "events.jsonl", setting("DECIDERS"))
  sessions: Table[string, string]     # cookie token -> GitHub login
  agents: Table[string, string]       # bearer token -> agent name
  agentSeen: Table[string, string]    # agent name -> last time it read its inbox
  states: Table[string, string]       # OAuth state -> page to go back to
  peers: seq[(WebSocket, string)]     # live viewers and their page
  publicUrl = setting("URL")   # for links in issues; else taken from the first request
  issueOf: Table[string, IssueRef]     # thread key -> its issue
  keyOf: Table[int, string]           # seq of a thread's first event -> thread key
  issueJobs: Channel[Job]
  reviewCount: Counter                 # reviews of the last day, by login
  handlers: Table[string, JsonNode]   # page -> {label, url, by, at}: who answers taps on it
for pair in setting("AGENTS").split(','):
  let kv = pair.split(':', 1)
  if kv.len == 2: agents[kv[1].strip] = kv[0].strip
createDir(pagesDir)
if fileExists(issuesFile):
  let j = parseJson(readFile(issuesFile))
  for k, v in j["issues"]: issueOf[k] = IssueRef(number: v["number"].getInt, url: v["url"].getStr)
  for k, v in j["threads"]: keyOf[parseInt(k)] = v.getStr

let handlersFile = dataDir / "handlers.json"
if fileExists(handlersFile):
  for k, v in parseJson(readFile(handlersFile)): handlers[k] = v

proc saveIssues() =
  ## caller holds the lock
  var j = %*{"issues": {}, "threads": {}}
  for k, v in issueOf: j["issues"][k] = %*{"number": v.number, "url": v.url}
  for k, v in keyOf: j["threads"][$k] = %v
  writeFile(issuesFile, $j)

proc token(): string = encode(urandom(24), safe = true).strip(chars = {'='})

proc reply(req: Request, code: int, body: string, ctype = "application/json") =
  var h: HttpHeaders
  h["Content-Type"] = ctype
  h["Cache-Control"] = "no-store"
  req.respond(code, h, body)

proc jsonReply(req: Request, j: JsonNode, code = 200) = req.reply(code, $j)
proc fail(req: Request, code: int, msg: string) = req.jsonReply(%*{"error": msg}, code)

proc redirect(req: Request, to: string, cookie = "") =
  var h: HttpHeaders
  h["Location"] = to
  if cookie != "": h["Set-Cookie"] = cookie
  req.respond(302, h, "")

proc cookie(req: Request, name: string): string =
  for part in req.headers["Cookie"].split(';'):
    let kv = part.strip.split('=', 1)
    if kv.len == 2 and kv[0] == name: return kv[1]

proc login(req: Request): string =
  {.cast(gcsafe).}:
    withLock st.lock: result = sessions.getOrDefault(req.cookie("sp"))

proc agent(req: Request): string =
  {.cast(gcsafe).}:
    let h = req.headers["Authorization"]
    if h.startsWith("Bearer "): agents.getOrDefault(h[7..^1].strip) else: ""

proc agentStatus(): JsonNode =
  {.cast(gcsafe).}:
    result = newJObject()
    for name, at in agentSeen: result[name] = %at

proc broadcast(page: string, msg: JsonNode) =
  ## caller holds the lock
  {.cast(gcsafe).}:
    let s = $msg
    for (ws, p) in peers:
      if p == page or page == "*": ws.send(s)

proc notify(e: Event) =
  {.cast(gcsafe).}:
    if webhook == "" or e.role == rAgent: return
    try:
      let c = newHttpClient(timeout = 3000)
      c.headers = httpclient.newHttpHeaders({"Content-Type": "application/json"})
      discard c.postContent(webhook, $e.toJson)
      c.close
    except CatchableError as err: echo "webhook failed: ", err.msg

proc issuesJson(page: string): JsonNode =
  ## seq of a thread's first event -> its issue, for one page. Caller holds the lock.
  result = newJObject()
  for sq, key in keyOf:
    if key.startsWith(page & "/") and issueOf.hasKey(key):
      result[$sq] = %*{"number": issueOf[key].number, "url": issueOf[key].url}

proc queueIssue(e: Event) =
  ## caller holds the lock. Only what people start, and what is said in those threads.
  {.cast(gcsafe).}:
    let repo = issueRepos.repoFor(e.page)
    if repo == "" or issueToken == "" or e.kind == kVersion: return
    var key = ""
    if e.kind == kReply:
      key = keyOf.getOrDefault(parseInt("0" & e.refId))
      if key == "": return                       # a thread from before issues were on
    else:
      key = threadKey(e)
      keyOf[e.seq] = key
      saveIssues()
    var question = ""
    if e.kind in {kDecision, kAnswer}:
      let f = pagesDir / e.page & ".html"
      question = (if fileExists(f): blockQuestion(readFile(f), e.refId) else: e.refId)
    let url = (if publicUrl == "": "" else: publicUrl & "/p/" & e.page & "/")
    issueJobs.send Job(key: key, seq: e.seq, page: e.page, repo: repo,
                       title: titleFor(e, question), body: bodyFor(e, question, url))

proc issueWorker() {.thread.} =
  ## one at a time, in order: the first job of a thread opens the issue, the next ones comment
  {.cast(gcsafe).}:
    while true:
      let job = issueJobs.recv()
      var have: IssueRef
      withLock st.lock: have = issueOf.getOrDefault(job.key)
      try:
        if have.number == 0:
          let made = openIssue(githubApi, issueToken, job.repo, job.title, job.body)
          withLock st.lock:
            issueOf[job.key] = made
            saveIssues()
            broadcast(job.page, %*{"t": "issues", "issues": issuesJson(job.page)})
        else:
          addComment(githubApi, issueToken, job.repo, have.number, job.body)
      except CatchableError as err: echo "issue for ", job.key, " failed: ", err.msg

proc record(e: Event): Event =
  ## add to the log (rules checked there), tell the page's viewers, ping the webhook
  {.cast(gcsafe).}:
    withLock st.lock:
      result = st.add(e)
      broadcast(e.page, %*{"t": "event", "event": result.toJson})
      queueIssue(result)
    notify(result)

proc publishPage(page, html, who, note: string): Event =
  {.cast(gcsafe).}:
    if not validPage(page): raise newException(RuleError, "bad page name")
    writeFile(pagesDir / page & ".html", html)
    record(Event(page: page, who: who, role: rAgent, kind: kVersion, text: note))

# ---------------------------------------------------------------------------------- agents

proc waitInbox(since, wait: int): seq[Event] =
  ## long poll: return as soon as people do something, or after `wait` seconds
  {.cast(gcsafe).}:
    let until = epochTime() + wait.float
    while true:
      withLock st.lock: result = st.inbox(since)
      if result.len > 0 or epochTime() >= until: return
      sleep 250

proc seen(name: string) =
  {.cast(gcsafe).}:
    withLock st.lock:
      agentSeen[name] = now().utc.format("yyyy-MM-dd'T'HH:mm:ss'Z'")
      broadcast("*", %*{"t": "agents", "agents": agentStatus()})

proc agentTools(name: string): ToolSet =
  ## the same verbs over HTTP and MCP
  result.inbox = proc(since, wait: int): JsonNode =
    seen(name)
    result = newJArray()
    for e in waitInbox(since, min(wait, 50)): result.add e.toJson
  result.open = proc(): JsonNode =
    {.cast(gcsafe).}:
      seen(name)
      result = newJArray()
      withLock st.lock:
        for e in st.openThreads: result.add e.toJson
  result.reply = proc(page, refId, text: string): JsonNode =
    record(Event(page: page, who: name, role: rAgent, kind: kReply, refId: refId, text: text)).toJson
  result.publish = proc(page, html, note: string): JsonNode =
    publishPage(page, html, name, note).toJson
  result.decisions = proc(page: string): JsonNode =
    {.cast(gcsafe).}:
      result = newJObject()
      withLock st.lock:
        for id, e in st.decisions(page): result[id] = e.toJson
  result.pages = proc(): JsonNode =
    {.cast(gcsafe).}:
      result = newJArray()
      var waiting: CountTable[string]
      withLock st.lock:
        for e in st.openThreads: waiting.inc e.page
        for f in walkFiles(pagesDir / "*.html"):
          let p = f.splitFile.name
          result.add %*{"page": p, "url": publicUrl & "/p/" & p & "/", "waiting": waiting[p],
                        "handler": handlers.getOrDefault(p, newJNull()), "issues": issueRepos.repoFor(p)}
  result.claim = proc(page, label, url: string): JsonNode =
    {.cast(gcsafe).}:
      if not validPage(page) or not fileExists(pagesDir / page & ".html"):
        raise newException(RuleError, "no such page")
      if url != "" and not url.startsWith("https://"): raise newException(RuleError, "the link must be https")
      withLock st.lock:
        if label.strip == "": handlers.del(page)
        else: handlers[page] = %*{"label": label.strip, "url": url, "by": name,
                                  "at": now().utc.format("yyyy-MM-dd'T'HH:mm:ss'Z'")}
        var j = newJObject()
        for k, v in handlers: j[k] = v
        writeFile(handlersFile, $j)
        result = handlers.getOrDefault(page, newJNull())
        broadcast(page, %*{"t": "handler", "handler": result})

# ---------------------------------------------------------------------------------- GitHub sign in

proc githubLogin(code, redirectUri: string): string =
  ## the OAuth web flow, server side: this is the step a static page cannot do
  ## (GitHub's token endpoint has no CORS and wants the client secret)
  let c = newHttpClient(timeout = 8000)
  defer: c.close
  c.headers = httpclient.newHttpHeaders({"Accept": "application/json"})
  let tok = parseJson(c.postContent("https://github.com/login/oauth/access_token",
    multipart = nil, body = encodeQuery(@[("client_id", ghId), ("client_secret", ghSecret), ("code", code)] &
                                       (if redirectUri != "": @[("redirect_uri", redirectUri)] else: @[]))))
  let access = tok{"access_token"}.getStr
  if access == "": return ""
  c.headers = httpclient.newHttpHeaders({"Authorization": "Bearer " & access, "User-Agent": "panpan",
                              "Accept": "application/vnd.github+json"})
  parseJson(c.getContent("https://api.github.com/user")){"login"}.getStr

proc sendReview(site, who, title, text: string, sent: seq[Picture], url: string): IssueRef =
  ## opens the issue while the reader waits, so that they get its link, or learn that it was not sent
  {.cast(gcsafe).}:
    if text.strip == "": raise newException(RuleError, "the review is empty")
    if text.len > maxReview: raise newException(RuleError, "the review is too long (" & $maxReview & " bytes at most)")
    if who.toLowerAscii in blocked: raise newException(RuleError, "this account can't send reviews here")
    withLock st.lock:
      if not reviewCount.mayTake(who, epochTime()): raise newException(RuleError, "too many reviews today, try again tomorrow")
    let name = (if title.strip == "": "Review" else: title.strip.splitLines[0])
    var pictures = sent
    try:
      withLock st.lock: picturesDir.keep(pictures, picturesRoom, token)
      result = openIssue(githubApi, issueToken, reviewRepos[site], quietMentions(name), reviewBody(who, text).withPictures(pictures, url))
    except CatchableError as e:
      withLock st.lock: reviewCount.giveBack(who)
      picturesDir.drop(pictures)
      if e of RuleError: raise
      echo "review for ", site, " failed: ", e.msg
      raise newException(IOError, "GitHub did not take it")
    let note = %*{"kind": "review", "site": site, "who": who, "title": name, "url": result.url,
                  "at": now().utc.format("yyyy-MM-dd'T'HH:mm:ss'Z'")}
    if pictures.len > 0:
      note["pictures"] = newJArray()
      for p in pictures: note["pictures"].add %p.file
    withLock st.lock:
      let f = open(dataDir / "reviews.jsonl", fmAppend)   # who sent what and when; the text is in the issue
      f.writeLine $note
      f.close
    if webhook != "":
      try:
        let c = newHttpClient(timeout = 3000)
        defer: c.close
        c.headers = httpclient.newHttpHeaders({"Content-Type": "application/json"})
        discard c.postContent(webhook, $note)
      except CatchableError as err: echo "webhook failed: ", err.msg

proc ownsSite(who, site: string): bool =
  ## The owner of the repository where a site's reviews go, or somebody who decides on that site's pages.
  {.cast(gcsafe).}:
    who != "" and reviewRepos.hasKey(site) and
      (reviewRepos[site].split('/')[0].cmpIgnoreCase(who) == 0 or st.roleOf(site, who) == rDecider)

proc sentPictures(who: string): seq[(string, JsonNode)] =
  ## The pictures of the sites that `who` owns, the newest first, each with its review's line of reviews.jsonl.
  let log = dataDir / "reviews.jsonl"
  if not fileExists(log): return
  for line in lines(log):
    let note = parseJson(line)
    if note.hasKey("pictures") and ownsSite(who, note["site"].getStr):
      for p in note["pictures"]:
        if fileExists(picturesDir / p.getStr): result.insert((p.getStr, note), 0)

proc startSession(req: Request, who, back: string) =
  {.cast(gcsafe).}:
    let t = token()
    withLock st.lock: sessions[t] = who
    req.redirect(back, "sp=" & t & "; Path=/; HttpOnly; SameSite=Lax; Max-Age=2592000" &
                 (if req.headers["X-Forwarded-Proto"] == "https": "; Secure" else: ""))

proc safeBack(p: string): string =
  if p == "/pictures/": return p
  for start in ["/p/", "/send/"]:
    if p.startsWith(start) and validPage(p[start.len..^1].strip(chars = {'/'})): return p
  "/"

# ---------------------------------------------------------------------------------- routes

proc pageName(path, prefix: string): string =
  result = path[prefix.len..^1].split('/')[0]
  if not validPage(result): raise newException(RuleError, "bad page name")

proc hostUrl(req: Request): string =
  (if req.headers["X-Forwarded-Proto"] == "https": "https://" else: "http://") & req.headers["Host"]

proc handlerImpl(req: Request) =
  let path = req.path
  {.cast(gcsafe).}:
    if publicUrl == "" and req.headers["Host"] != "":
      publicUrl = (if req.headers["X-Forwarded-Proto"] == "https": "https://" else: "http://") & req.headers["Host"]
  try:
    if path == "/":
      var items = ""
      for f in walkFiles(pagesDir / "*.html"):
        let n = f.splitFile.name
        items.add "<li><a href=\"/p/" & n & "/\">" & n & "</a></li>"
      req.reply(200, "<!doctype html><meta charset=utf-8><meta name=viewport content=\"width=device-width\">" &
        "<link rel=\"icon\" href=\"/favicon.svg\" type=\"image/svg+xml\"><title>panpan</title><h1>panpan</h1><ul>" & items & "</ul>", "text/html; charset=utf-8")
    elif path == "/favicon.svg" or path == "/favicon.ico":
      var h: HttpHeaders
      h["Content-Type"] = "image/svg+xml"
      h["Cache-Control"] = "public, max-age=86400"
      req.respond(200, h, logoSvg)
    elif path.startsWith("/p/"):
      let page = pageName(path, "/p/")
      if not path.endsWith("/"): req.redirect("/p/" & page & "/"); return
      let f = pagesDir / page & ".html"
      if not fileExists(f): req.fail(404, "no such page"); return
      req.reply(200, withIcon(readFile(f)), "text/html; charset=utf-8")

    # a review from a page on another site (reviews.nim)
    elif path.startsWith("/send/"):
      let site = pageName(path, "/send/")
      if not path.endsWith("/"): req.redirect("/send/" & site & "/"); return   # a browser keeps what is after the #
      {.cast(gcsafe).}:
        if not reviewRepos.hasKey(site) or issueToken == "": req.fail(404, "no such site"); return
        var h: HttpHeaders
        h["Content-Type"] = "text/html; charset=utf-8"
        h["Cache-Control"] = "no-store"
        h["Referrer-Policy"] = "no-referrer"
        h["Content-Security-Policy"] = "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; img-src 'self' data:; frame-ancestors 'none'"   # no other site can hide it under its own buttons
        req.respond(200, h, withIcon(sendHtml(site, reviewRepos[site])))
    elif path.startsWith("/api/send/"):
      let site = pageName(path, "/api/send/")
      if req.httpMethod != "POST": req.fail(405, "POST only"); return
      let who = req.login
      if who == "": req.fail(401, "sign in first"); return
      {.cast(gcsafe).}:
        if not reviewRepos.hasKey(site) or issueToken == "": req.fail(404, "no such site"); return
      let j = parseJson(req.body)
      let url = (if setting("URL") != "": setting("URL").strip(leading = false, chars = {'/'}) else: req.hostUrl)
      let made = sendReview(site, who, firstLetters(j{"title"}.getStr, maxTitle), j{"text"}.getStr, readPictures(j{"pictures"}), url)
      req.jsonReply(%*{"number": made.number, "url": made.url})

    # the pictures of reviews (pictures.nim)
    elif path == "/pictures/":
      let who = req.login
      if who == "": req.redirect("/auth/login?back=/pictures/"); return
      var items = ""
      for (file, note) in sentPictures(who):
        items.add "<li><a href=\"/pictures/" & file & "\"><img loading=\"lazy\" alt=\"\" src=\"/pictures/" & file & "\"></a><p>Sent by @" & xmltree.escape(note["who"].getStr) &
          " on " & note["at"].getStr[0 ..< 10] & ", <a href=\"" & xmltree.escape(note["url"].getStr) & "\">the issue</a></p><button type=\"button\" data-file=\"" & file & "\">Remove</button></li>"
      if items == "": items = "<li>There are none on the sites of @" & xmltree.escape(who) & ".</li>"
      var h: HttpHeaders
      h["Content-Type"] = "text/html; charset=utf-8"
      h["Cache-Control"] = "no-store"
      h["Content-Security-Policy"] = "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; img-src 'self'; frame-ancestors 'none'"
      req.respond(200, h, withIcon(picturesHtml(items)))
    elif path.startsWith("/pictures/"):
      let file = path["/pictures/".len .. ^1]
      if not validFile(file) or not fileExists(picturesDir / file): req.fail(404, "no such picture"); return
      var h: HttpHeaders
      h["Content-Type"] = "image/jpeg"
      h["Cache-Control"] = "public, max-age=86400"    # a day, so that a removed one is soon gone
      h["X-Content-Type-Options"] = "nosniff"
      h["Content-Security-Policy"] = "default-src 'none'; sandbox"
      req.respond(200, h, readFile(picturesDir / file))
    elif path == "/api/pictures/remove":
      if req.httpMethod != "POST": req.fail(405, "POST only"); return
      let who = req.login
      if who == "": req.fail(401, "sign in first"); return
      let file = parseJson(req.body){"file"}.getStr
      for (known, _) in sentPictures(who):
        if known == file:
          removeFile(picturesDir / file)
          req.jsonReply(%*{"removed": file}); return
      req.fail(404, "no such picture")

    # people: who am I, what happened on a page, do something
    elif path == "/api/me":
      let who = req.login
      if who == "":
        {.cast(gcsafe).}:
          req.jsonReply(%*{"login": nil, "github": ghId != "", "dev": devLogin, "agents": agentStatus(),
                           "handler": handlers.getOrDefault(req.queryParams["page"], newJNull())})
      else:
        let page = req.queryParams["page"]
        {.cast(gcsafe).}:
          req.jsonReply(%*{"login": who, "role": $st.roleOf(page, who), "agents": agentStatus(),
                           "handler": handlers.getOrDefault(page, newJNull())})
    elif path.startsWith("/api/p/") and path.endsWith("/events"):
      let page = pageName(path, "/api/p/")
      if req.httpMethod == "GET":
        var arr = newJArray()
        {.cast(gcsafe).}:
          withLock st.lock:
            for e in st.pageEvents(page, parseInt("0" & req.queryParams["since"])): arr.add e.toJson
        req.jsonReply(arr)
      elif req.httpMethod == "POST":
        let who = req.login
        if who == "": req.fail(401, "sign in first"); return
        let j = parseJson(req.body)
        var role: Role
        {.cast(gcsafe).}: role = st.roleOf(page, who)
        let e = record(Event(page: page, who: who, role: role,
          kind: parseEnum[Kind](j{"kind"}.getStr("comment")), refId: j{"ref"}.getStr,
          text: j{"text"}.getStr, choice: j{"choice"}.getStr, anchor: j{"anchor"}))
        req.jsonReply(e.toJson)
    elif path.startsWith("/api/p/") and path.endsWith("/issues"):
      let page = pageName(path, "/api/p/")
      {.cast(gcsafe).}:
        withLock st.lock: req.jsonReply(issuesJson(page))
    elif path.startsWith("/api/p/") and path.endsWith("/live"):
      let page = pageName(path, "/api/p/")
      let ws = req.upgradeToWebSocket()
      {.cast(gcsafe).}:
        withLock st.lock: peers.add (ws, page)

    # signing in
    elif path == "/auth/login":
      let back = safeBack(req.queryParams["back"])
      if ghId == "": req.fail(501, "GitHub sign in is not configured"); return
      let s = token()
      let cb = hostUrl(req) & "/auth/callback"   # this host's own: the app may serve several (old and new name)
      {.cast(gcsafe).}:
        withLock st.lock: states[s] = back & "\n" & cb
      req.redirect("https://github.com/login/oauth/authorize?" & encodeQuery(
        {"client_id": ghId, "state": s, "allow_signup": "false", "redirect_uri": cb}))   # no scope: public identity only
    elif path == "/auth/callback":
      var back = ""
      {.cast(gcsafe).}:
        withLock st.lock:
          back = states.getOrDefault(req.queryParams["state"])
          states.del(req.queryParams["state"])
      if back == "": req.fail(400, "unknown sign in attempt"); return
      let parts = back.split('\n', 1)
      back = parts[0]
      let cb = (if parts.len == 2: parts[1] else: "")
      var who = ""
      try: who = githubLogin(req.queryParams["code"], cb)
      except CatchableError as e:
        req.fail(502, "could not reach GitHub: " & e.msg); return
      if who == "": req.fail(403, "GitHub said no"); return
      req.startSession(who, back)
    elif path == "/auth/dev" and devLogin:
      req.startSession(req.queryParams["as"].strip, safeBack(req.queryParams["back"]))
    elif path == "/auth/logout":
      {.cast(gcsafe).}:
        withLock st.lock: sessions.del(req.cookie("sp"))
      req.redirect(safeBack(req.queryParams["back"]), "sp=; Path=/; Max-Age=0")

    # agents: plain HTTP...
    elif path.startsWith("/agent/"):
      let name = req.agent
      if name == "": req.fail(401, "agent token needed"); return
      let tools = agentTools(name)
      case path
      of "/agent/inbox":
        req.jsonReply tools.inbox(parseInt("0" & req.queryParams["since"]),
                                  parseInt("0" & req.queryParams["wait"]))
      of "/agent/open": req.jsonReply tools.open()
      of "/agent/reply":
        let j = parseJson(req.body)
        req.jsonReply tools.reply(j["page"].getStr, j["ref"].getStr, j["text"].getStr)
      of "/agent/publish":
        req.jsonReply tools.publish(req.queryParams["page"], req.body, req.queryParams["note"])
      of "/agent/decisions": req.jsonReply tools.decisions(req.queryParams["page"])
      of "/agent/pages": req.jsonReply tools.pages()
      of "/agent/claim":
        let j = parseJson(req.body)
        req.jsonReply tools.claim(j["page"].getStr, j{"label"}.getStr, j{"url"}.getStr)
      else: req.fail(404, "no such agent verb")
    # ... or MCP, for an agent that speaks it (Claude Code: claude mcp add --transport http)
    elif path == "/mcp":
      let name = req.agent
      if name == "": req.fail(401, "agent token needed"); return
      if req.httpMethod != "POST": req.reply(405, ""); return
      let (code, body) = handleMcp(req.body, agentTools(name))
      req.reply(code, body)
    else:
      req.fail(404, "not found")
  except RuleError as e: req.fail(403, e.msg)
  except IOError as e: req.fail(502, e.msg)
  except ValueError, KeyError, JsonParsingError: req.fail(400, getCurrentExceptionMsg())

proc handler(req: Request) {.gcsafe.} =
  {.cast(gcsafe).}: handlerImpl(req)

proc wsHandler(ws: WebSocket, event: WebSocketEvent, message: Message) {.gcsafe.} =
  {.cast(gcsafe).}:
    if event in {CloseEvent, ErrorEvent}:
      withLock st.lock:
        for i in countdown(peers.high, 0):
          if peers[i][0] == ws: peers.delete(i)

when isMainModule:
  for f in walkFiles(setting("SEED", "demo") / "*.html"):   # pages to start with
    # a shipped page is refreshed on every deploy, unless an agent has published its own version
    let name = f.splitFile.name
    var published = false
    for e in st.events:
      if e.page == name and e.kind == kVersion: published = true
    if not published or not fileExists(pagesDir / f.extractFilename): copyFile(f, pagesDir / f.extractFilename)
  echo "panpan on http://localhost:", port, " data in ", dataDir,
       (if devLogin: " (dev sign in on)" else: "")
  issueJobs.open()
  var worker: Thread[void]
  createThread(worker, issueWorker)
  if issueRepos.len > 0: echo "reviews become issues in: ", issueRepos
  if reviewRepos.len > 0: echo "reviews sent from other sites go to: ", reviewRepos, (if issueToken == "": " (off: no PANPAN_GITHUB_TOKEN)" else: "")
  newServer(handler, wsHandler, workerThreads = 16, maxBodyLen = maxRequest).serve(Port(port), address)
