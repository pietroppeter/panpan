## Reviews from other sites. A page anywhere (GitHub Pages, a blog) sends its reader to /send/<site>/ with a review after the #, as
## Bubble Star's button Send does: `#title=...&review=...`. The reader signs in with GitHub, reads the text once more and sends it, and
## the server opens a public issue. The page that sends never talks to this server, so it needs no cookie and no permission.
##
##   PANPAN_REVIEWS=narry=pietroppeter/narry,bubble-star=pietroppeter/bubble-star   site -> repo; no "*": an unknown site is refused
##   PANPAN_BLOCKED=somebody,somebody-else                                          GitHub logins that may not send
##
## The issue is opened with PANPAN_GITHUB_TOKEN, as the ones in issues.nim, and says who sent it.
import std/[strutils, tables, unicode]

const
  sendPage = staticRead("send.html")
  maxReview* = 60_000    ## bytes; an issue on GitHub holds 65,536 characters
  maxTitle* = 200        ## letters
  perReader* = 10        ## reviews in a day from one login
  perServer* = 100       ## and from everybody: the issues are opened in one person's name

proc sendHtml*(site, repo: string, pictures: bool): string =
  ## All three come from the server's settings, never from the request.
  sendPage.multiReplace(("{{site}}", site), ("{{repo}}", repo), ("{{pictures}}", if pictures: "1" else: ""))

proc quietMentions*(text: string): string =
  ## "@name" in a review must not call that person from the token owner's account: an invisible space after the @ stops it.
  for i, c in text:
    result.add c
    if c == '@' and i < text.high and text[i + 1] in Letters + Digits and (i == 0 or text[i - 1] notin Letters + Digits):
      result.add "\u200B"

proc firstLetters*(text: string, most: int): string =
  ## Cut between two letters, never inside one.
  var n = 0
  for letter in text.runes:
    if n == most: break
    result.add $letter
    inc n

proc reviewBody*(who, text: string): string =
  "@" & who & " sent this review through [pan-pan](https://github.com/pietroppeter/panpan).\n\n---\n\n" & quietMentions(text.strip) & "\n"

type Counter* = object
  ## How many reviews in the last day, by login. Kept in memory: a restart forgets it.
  times: Table[string, seq[float]]

proc mayTake*(c: var Counter, who: string, now: float): bool =
  ## Whether `who` may send one more, and counts it if so.
  var all = 0
  for login, times in c.times.mpairs:
    var fresh: seq[float]
    for t in times:
      if now - t < 86_400: fresh.add t
    times = fresh
    all += fresh.len
  if all >= perServer or c.times.getOrDefault(who).len >= perReader: return false
  c.times.mgetOrPut(who, @[]).add now
  true

proc giveBack*(c: var Counter, who: string) =
  ## GitHub did not take it: it does not count.
  if c.times.getOrDefault(who).len > 0: discard c.times[who].pop
