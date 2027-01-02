## The pictures of a review. GitHub gives a program no way to attach a picture to an issue, so the server keeps them, and the issue shows
## them by their address, /pictures/<name>.jpg. They are public, as the issue is. They are written only when the issue is opened, and taken
## away again when GitHub did not take it.
##
##   PANPAN_PICTURES_MB=500    how much all of them together may take; after that a review with pictures is refused
##
## Only JPEG is taken: it is what Bubble Star makes. It draws each picture again, smaller, so the file no longer says where a photograph
## was taken. The name is random, and nothing the reader wrote is in it.
import std/[os, strutils, json, base64, sequtils]
import store

const
  perReview* = 8                     ## pictures in one review
  maxPicture* = 1_500_000            ## bytes
  maxPictures* = 4_000_000           ## bytes, the ones of a review together
  maxRequest* = 6 * 1024 * 1024      ## bytes of a request: base64 makes a picture a third larger
  picturesPage = staticRead("pictures.html")

type Picture* = object
  name*: string      ## as the review calls it: review-r4-1-1.jpg
  bytes*: string
  file*: string      ## as the server calls it, once it is kept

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

proc validFile*(name: string): bool =
  ## A name this server gave: nothing else is read from the folder, or removed from it.
  name.len == 36 and name.endsWith(".jpg") and name[0 ..< 32].allCharsInSet(Letters + Digits + {'-', '_'})

proc taken*(dir: string): BiggestInt =
  for f in walkFiles(dir / "*.jpg"): result += getFileSize(f)

proc keep*(dir: string, pictures: var seq[Picture], limit: BiggestInt, newName: proc(): string) =
  if pictures.len == 0: return
  createDir(dir)
  var size = taken(dir)
  for p in pictures: size += p.bytes.len
  if size > limit: raise newException(RuleError, "there is no room for pictures here any more; the text can go without them")
  for p in pictures.mitems:
    p.file = newName() & ".jpg"
    doAssert validFile(p.file)
    writeFile(dir / p.file, p.bytes)

proc drop*(dir: string, pictures: seq[Picture]) =
  for p in pictures:
    if p.file != "": removeFile(dir / p.file)

proc withPictures*(text: string, pictures: seq[Picture], url: string): string =
  ## Each picture under the line of the review that names it ("Screenshots: a.jpg, b.jpg"), or at the end when the reader took the line out.
  var shown = newSeq[bool](pictures.len)
  proc show(i: int): string =
    shown[i] = true
    "\n\n![" & pictures[i].name & "](" & url & "/pictures/" & pictures[i].file & ")"
  for n, line in text.splitLines.toSeq:
    if n > 0: result.add "\n"
    result.add line
    if line.startsWith("Screenshots: "):
      let names = line["Screenshots: ".len .. ^1].split(", ")
      for i, p in pictures:
        if not shown[i] and p.name in names: result.add show(i)
  for i in 0 ..< pictures.len:
    if not shown[i]: result.add show(i)

proc picturesHtml*(items: string): string = picturesPage.replace("{{items}}", items)
