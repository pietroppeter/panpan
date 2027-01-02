## The pictures of a review. GitHub gives a program no way to attach a picture to an issue, so they are saved in a repository of their own,
## a commit each, and the issue shows them from there. They are public, as the issue is. They are saved only when the reader sends the
## review, and deleted again when the issue could not be opened. The server itself keeps none.
##
##   PANPAN_PICTURES=somebody/panpan-media      the repository. It has to be public, or the issue shows nothing
##   PANPAN_PICTURES_TOKEN=github_pat_...       a fine-grained token with Contents: read and write on that repository, and nothing else
##   PANPAN_PICTURES_MB=500                     when GitHub says that the repository is larger, reviews with pictures are refused
##
## Only JPEG is taken: it is what Bubble Star makes. It draws each picture again, smaller, so the file no longer says where a photograph
## was taken. The server chooses the path, and nothing the reader wrote is in it.
import std/[strutils, json, base64, sequtils, times]
import store, issues

const
  perReview* = 8                     ## pictures in one review
  maxPicture* = 1_500_000            ## bytes
  maxPictures* = 4_000_000           ## bytes, the ones of a review together
  maxRequest* = 6 * 1024 * 1024      ## bytes of a request: base64 makes a picture a third larger

type Picture* = object
  name*: string      ## as the review calls it: review-r4-1-1.jpg
  bytes*: string
  path*: string      ## where it is in the repository, once it is saved
  url*: string       ## where the issue shows it from
  sha: string        ## what GitHub wants to know to delete it

type Album* = object
  api*, token*, repo*: string
  limit*: int        ## MB

proc isOpen*(a: Album): bool = a.repo != "" and a.token != ""

proc readPictures*(j: JsonNode): seq[Picture] =
  ## From [{"name": ..., "data": "data:image/jpeg;base64,..."}]; raises RuleError for what the server does not take.
  if j == nil or j.kind != JArray: return
  if j.len > perReview: raise newException(RuleError, "too many pictures (" & $perReview & " at most)")
  const start = "data:image/jpeg;base64,"
  var all = 0
  for p in j:
    let data = p{"data"}.getStr
    if not data.startsWith(start): raise newException(RuleError, "a picture is not a JPEG")
    var one = Picture()
    try: one.bytes = decode(data[start.len .. ^1])
    except ValueError: raise newException(RuleError, "a picture can't be read")
    if not (one.bytes.startsWith("\xFF\xD8\xFF") and one.bytes.endsWith("\xFF\xD9")): raise newException(RuleError, "a picture is not a JPEG")
    all += one.bytes.len
    if one.bytes.len > maxPicture or all > maxPictures: raise newException(RuleError, "the pictures are too large")
    for c in p{"name"}.getStr:       # it goes into the issue's text
      if c in Letters + Digits + {'-', '.'} and one.name.len < 60: one.name.add c
    if one.name == "": one.name = "picture-" & $(result.len + 1) & ".jpg"
    result.add one

proc drop*(a: Album, pictures: seq[Picture]) =
  ## Deletes what was saved. The repository's history still has it.
  for p in pictures:
    if p.sha == "": continue
    try: discard github(a.api, a.token, "DELETE", "/repos/" & a.repo & "/contents/" & p.path, %*{"message": "Delete a picture: its review was not sent", "sha": p.sha})
    except CatchableError as e: echo "a picture stays in ", a.repo, ", ", p.path, ": ", e.msg

proc keep*(a: Album, site, name: string, pictures: var seq[Picture]) =
  ## Saves them in a folder for this review, `<site>/<day>-<name>/`. One call at a time: GitHub refuses two commits at once on a branch.
  if pictures.len == 0: return
  if not a.isOpen: raise newException(RuleError, "pictures can't be sent from here; paste them into the issue")
  if github(a.api, a.token, "GET", "/repos/" & a.repo, nil){"size"}.getInt > a.limit * 1000:     # in KB
    raise newException(RuleError, "there is no room for pictures any more; the text can go without them")
  let folder = site & "/" & now().utc.format("yyyy-MM-dd") & "-" & name & "/"
  for i, p in pictures.mpairs:
    p.path = folder & $(i + 1) & ".jpg"
    let made = github(a.api, a.token, "PUT", "/repos/" & a.repo & "/contents/" & p.path,
      %*{"message": "Picture " & $(i + 1) & " of " & $pictures.len & " of a review of " & site, "content": encode(p.bytes)})
    p.sha = made["content"]["sha"].getStr
    p.url = made["content"]["download_url"].getStr

proc withPictures*(text: string, pictures: seq[Picture]): string =
  ## Each picture under the line of the review that names it ("Screenshots: a.jpg, b.jpg"), or at the end when the reader took the line out.
  var shown = newSeq[bool](pictures.len)
  proc show(i: int): string =
    shown[i] = true
    "\n\n![" & pictures[i].name & "](" & pictures[i].url & ")"
  for n, line in text.splitLines.toSeq:
    if n > 0: result.add "\n"
    result.add line
    if line.startsWith("Screenshots: "):
      let names = line["Screenshots: ".len .. ^1].split(", ")
      for i, p in pictures:
        if not shown[i] and p.name in names: result.add show(i)
  for i in 0 ..< pictures.len:
    if not shown[i]: result.add show(i)
