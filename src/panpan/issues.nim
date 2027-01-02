## GitHub issues from reviews, without an agent: the server opens one issue per thread and adds
## every reply in it as an issue comment. Deterministic: the same event gives the same issue text.
##
##   PANPAN_ISSUES=demo=pietroppeter/panpan,*=pietroppeter/nimib   page -> repo ("*" = any page)
##   PANPAN_GITHUB_TOKEN=github_pat_...   a fine-grained token with Issues: read and write
##                                               on those repos, and nothing else
##
## A thread is a decision or question block (every tap on it lands in the same issue) or a
## comment on some words (one issue each). The page only names its blocks; the repo comes from
## the server's settings, so a page can't make the token write to a repo nobody chose.
import std/[json, strutils, tables]
import std/httpclient
import store

type
  IssueRef* = object
    number*: int
    url*: string
  Job* = object
    ## one call to GitHub, built where the event happened, run by the issues thread
    key*: string        # the thread: "page/block-id" or "page/#seq"
    seq*: int           # the event that asked for it
    page*: string
    repo*: string
    title*, body*: string

proc parseRepos*(spec: string): Table[string, string] =
  for part in spec.split(','):
    let kv = part.strip.split('=', 1)
    if kv.len == 2 and kv[1].strip.count('/') == 1: result[kv[0].strip] = kv[1].strip

proc repoFor*(repos: Table[string, string], page: string): string =
  repos.getOrDefault(page, repos.getOrDefault("*"))

proc threadKey*(e: Event): string =
  ## decisions and answers group by block; a comment is its own thread
  case e.kind
  of kDecision, kAnswer: e.page & "/" & e.refId
  else: e.page & "/#" & $e.seq

proc blockQuestion*(html, id: string): string =
  ## the question of block `id`, read from the page as nimib built it
  let tag = "data-sp-id=\"" & id & "\" data-sp-question=\""   # no regex: the runtime image has no libpcre
  let at = html.find(tag)
  if at < 0: return id
  let stop = html.find('"', at + tag.len)
  html[at + tag.len ..< stop].multiReplace(("&quot;", "\""), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&"))

proc quoteMd(s: string): string =
  for line in s.strip.splitLines: result.add "> " & line & "\n"

proc short(s: string, n = 60): string =
  let one = s.strip.multiReplace(("\r", ""), ("\n", " "))   # GitHub's answers end their lines with both, and a log line would be written over
  if one.len <= n: one else: one[0 ..< n].strip & "…"

proc titleFor*(e: Event, question: string): string =
  case e.kind
  of kDecision, kAnswer: "[" & e.page & "] " & question.short(80)
  else:
    let q = (if e.anchor != nil: e.anchor{"quote"}.getStr else: "")
    "[" & e.page & "] " & (if q != "": "On \"" & q.short(40) & "\": " else: "") & e.text.short(50)

proc bodyFor*(e: Event, question, pageUrl: string): string =
  ## the text of the issue (first event) or of a comment (every later one)
  let who = (if e.role == rAgent: "🤖 " & e.who else: "@" & e.who)
  case e.kind
  of kDecision:
    result = who & " chose **" & e.choice & "** on *" & question & "*\n"
    if e.text.strip != "": result.add "\n" & quoteMd(e.text)
  of kAnswer:
    result = who & " answered *" & question & "*:\n\n" & quoteMd(e.text)
  of kComment:
    let q = (if e.anchor != nil: e.anchor{"quote"}.getStr else: "")
    result = (if q != "": quoteMd(q) & "\n" else: "") & who & ": " & e.text & "\n"
  of kReply:
    result = who & " replied:\n\n" & quoteMd(e.text)
  of kVersion:
    result = who & " published a new version: " & e.text & "\n"
  if pageUrl != "": result.add "\n[On the page](" & pageUrl & ")"
  result.add "\n\n<sub>Sent by panpan: replies on the page show up here, and the other way round is not wired yet.</sub>"

proc github*(api, token, meth, path: string, body: JsonNode): JsonNode =
  let c = newHttpClient(timeout = 10_000)
  defer: c.close
  c.headers = newHttpHeaders({"Authorization": "Bearer " & token, "User-Agent": "panpan",
                              "Accept": "application/vnd.github+json", "Content-Type": "application/json"})
  let r = c.request(api & path, httpMethod = meth, body = (if body == nil: "" else: $body))
  if not r.code.is2xx: raise newException(IOError, "GitHub " & $r.code & ": " & r.body.short(200))
  parseJson(r.body)

proc openIssue*(api, token, repo, title, body: string): IssueRef =
  let j = github(api, token, "POST", "/repos/" & repo & "/issues", %*{"title": title, "body": body})
  IssueRef(number: j["number"].getInt, url: j["html_url"].getStr)

proc addComment*(api, token, repo: string, number: int, body: string) =
  discard github(api, token, "POST", "/repos/" & repo & "/issues/" & $number & "/comments", %*{"body": body})
