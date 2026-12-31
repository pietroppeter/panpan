## pantelegrafo for nimib: blocks that ask the reader to decide, and talk to the agent that made the page.
##
## ```nim
## import nimib, pantelegrafo/blocks
## nbInit
## nbDecide("version", "Which version should this release get?", [
##   ("1.0.0", "1.0.0", "The API is stable from now on."),
##   ("0.9.0", "0.9.0", "One more round of feedback first.")], trecommended = "0.9.0")
## nbAsk("notes", "Anything the release notes should say?")
## nbPantelegrafo("release-plan", "Release plan")
## nbSave
## ```
##
## The client (`client.nim`) is compiled with `nim js` when the page compiles, and inlined: the
## page loads nothing from elsewhere. Widgets read the page's CSS variables (`--sign`, `--ink`,
## ...) and fall back to the defaults below.
import std/[strformat, strutils, os]
import nimib

func esc(s: string): string = s.multiReplace(("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;"))
proc inlineMd(md: string): string = markdownToHtml(md).strip.replace("<p>", "").replace("</p>", "")

const
  clientSrc = currentSourcePath().parentDir / "client.nim"
  clientOut = getTempDir() / "pantelegrafo-client.js"
  clientBuild = staticExec("nim js --hints:off -d:release -o:" & quoteShell(clientOut) & " " & quoteShell(clientSrc))
  clientJs = staticRead(clientOut)
  widgetCss = """
:where(html){--paper:#f7f3ea;--form:#fffdf7;--ink:#1c1d21;--muted:#5f5c55;--line:#d8d0bf;--sign:#1d3f8f;
  --sign-soft:#e2e8f6;--ticket:#c8372d;--ticket-soft:#f8e1dd;--light:#f2c230;--light-soft:#fbf0c8;--ok:#2d6b45;
  --ok-soft:#dcefe2;--agent:#5b3c9a;--agent-soft:#ebe4f6;--signfont:"Arial Narrow",system-ui,sans-serif;
  --font:system-ui,sans-serif;--mono:ui-monospace,Menlo,Consolas,monospace}
/* pantelegrafo: decision cards, ask boxes, the dock (client.nim fills them) */
.sp-decide,.sp-ask{margin:1.3rem 0;padding:.8rem .9rem 1rem;background:var(--form);border:2px solid var(--sign);border-radius:8px;
  box-shadow:4px 4px 0 var(--sign-soft)}
.sp-tag{display:inline-block;font:700 .78rem/1 var(--signfont);text-transform:uppercase;letter-spacing:.08em;color:#fff;
  background:var(--sign);padding:.25rem .45rem;border-radius:3px}
.sp-ask .sp-tag{background:var(--agent)}
.sp-q{font:700 1.3rem/1.2 var(--signfont);margin:.45rem 0 .6rem}
.sp-opts{display:grid;gap:.45rem}
.sp-opt{display:block;width:100%;text-align:left;font:inherit;color:var(--ink);background:var(--paper);border:1px solid var(--line);
  border-radius:6px;padding:.55rem .7rem;min-height:44px;cursor:pointer}
.sp-opt b{display:block;font:700 1.08rem/1.2 var(--signfont)}
.sp-opt span{display:block;font-size:.92rem;color:var(--muted);line-height:1.35}
.sp-opt.sp-rec b::after{content:"recommended";margin-left:.5rem;font:600 .7rem var(--mono);color:var(--ok);background:var(--ok-soft);
  padding:.05rem .3rem;border-radius:3px;vertical-align:middle}
.sp-opt.sp-chosen{border:2px solid var(--ticket);background:var(--ticket-soft)}
.sp-opt.sp-chosen b::before{content:"✓ ";color:var(--ticket)}
.sp-why,.sp-ask textarea,.sp-input{display:block;width:100%;margin:.5rem 0 0;font:16px/1.4 var(--font);color:var(--ink);
  background:#fff;border:1px solid var(--line);border-radius:6px;padding:.45rem .55rem}
.sp-why-label{display:block;margin-top:.6rem;font-size:.9rem;color:var(--muted)}
.sp-ask button,.sp-btn{display:inline-flex;align-items:center;font:600 1rem var(--signfont);letter-spacing:.03em;color:#fff;background:var(--sign);
  border:0;border-radius:6px;min-height:44px;padding:0 1rem;margin:.5rem .4rem 0 0;cursor:pointer;text-decoration:none}
.sp-status{margin-top:.5rem;font-size:.92rem}
.sp-status:empty{display:none}
.sp-who{font:500 .9rem var(--signfont);color:var(--muted)}
.sp-issue{display:inline-block;margin-top:.3rem;font:500 .85rem var(--signfont);color:var(--sign)}
.sp-handler{font:500 .9rem var(--signfont);margin:.2rem 0 .5rem}.sp-handler a{color:var(--sign)}
.sp-text{white-space:pre-wrap}
.sp-reply{margin:.45rem 0 0;padding:.45rem .65rem;border-radius:6px;background:var(--paper);border:1px solid var(--line)}
.sp-reply.sp-agent{background:var(--agent-soft);border-color:var(--agent)}
.sp-reply.sp-agent .sp-who{color:var(--agent)}
.sp-wait{font-style:italic;color:var(--muted);margin-top:.3rem}
.sp-wait::before{content:"";display:inline-block;width:.6rem;height:.6rem;border-radius:50%;background:var(--light);margin-right:.4rem;
  animation:sp-blink 1.2s infinite}
@keyframes sp-blink{50%{opacity:.25}}
mark.sp-mark{background:var(--light-soft);box-shadow:0 2px 0 var(--light);color:inherit}
.sp-dock{position:fixed;right:max(.7rem,env(safe-area-inset-right));bottom:calc(.7rem + env(safe-area-inset-bottom));z-index:47;
  display:flex;gap:.4rem;align-items:center}
body.rv-on .sp-dock{bottom:calc(4.8rem + env(safe-area-inset-bottom))}
.sp-dock-btn,.sp-ask-sel{font:700 1rem var(--signfont);letter-spacing:.03em;min-height:44px;padding:0 1rem;border-radius:22px;border:2px solid var(--sign);
  background:var(--form);color:var(--sign);box-shadow:0 2px 8px rgba(0,0,0,.18);cursor:pointer}
.sp-ask-sel{background:var(--light);border-color:var(--ink);color:var(--ink)}
.sp-panel{position:fixed;left:0;right:0;bottom:0;z-index:45;max-width:40rem;margin:0 auto;max-height:70vh;overflow-y:auto;
  background:var(--form);border-top:4px solid var(--sign);box-shadow:0 -4px 16px rgba(0,0,0,.15);
  padding:.8rem max(1rem,env(safe-area-inset-right)) calc(4.5rem + env(safe-area-inset-bottom)) max(1rem,env(safe-area-inset-left))}
.sp-panel-head{display:flex;flex-wrap:wrap;justify-content:space-between;gap:.3rem;margin-bottom:.4rem;font-family:var(--signfont);font-size:1.1rem}
.sp-agents{color:var(--agent);font-size:.95rem}
.sp-thread{padding:.5rem 0;border-top:1px dashed var(--line)}
.sp-muted{color:var(--muted);font-size:.92rem}
.sp-signin{display:flex;flex-wrap:wrap}
.sp-banner{position:fixed;top:0;left:0;right:0;z-index:50;display:flex;gap:.6rem;align-items:center;justify-content:center;flex-wrap:wrap;
  background:var(--light);padding:.3rem 1rem;font:600 1rem var(--signfont)}
.sp-banner .sp-btn{margin:0;min-height:36px}
"""
static: doAssert clientJs.len > 1000, "the pantelegrafo client did not compile: " & clientBuild

type Choice* = tuple[key, label, consequence: string]

newNbBlock(NbDecide):
  id: string
  question: string
  choices: seq[Choice]
  recommended: string
  why: bool
  toHtml:
    var opts = ""
    for c in blk.choices:
      let rec = if c.key == blk.recommended: " sp-rec" else: ""
      opts.add &"""<button type="button" class="sp-opt{rec}" data-choice="{esc(c.key)}"><b>{esc(c.label)}</b><span>{inlineMd(c.consequence)}</span></button>"""
    let why = if blk.why: &"""<label class="sp-why-label">Why (optional, sent with your choice)<textarea class="sp-why" rows="2"></textarea></label>""" else: ""
    &"""<section class="sp-decide" data-sp-id="{esc(blk.id)}" data-sp-question="{esc(blk.question)}"><span class="sp-tag">Decision for you</span><div class="sp-q">{esc(blk.question)}</div><div class="sp-opts">{opts}</div>{why}<div class="sp-status"></div></section>"""

template nbDecide*(tid, tquestion: string, tchoices: openArray[Choice], trecommended = "", twhy = true) =
  ## A decision for the reader: a question, two to four choices, one recommended. A tap is the
  ## decision (on a pantelegrafo server, only from a decider); the agent reads it and replies here.
  nb.add newNbDecide(id = tid, question = tquestion, choices = @tchoices,
                     recommended = trecommended, why = twhy)

newNbBlock(NbAsk):
  id: string
  question: string
  placeholder: string
  toHtml:
    &"""<section class="sp-ask" data-sp-id="{esc(blk.id)}" data-sp-question="{esc(blk.question)}"><span class="sp-tag">Question for you</span><div class="sp-q">{esc(blk.question)}</div><textarea rows="3" placeholder="{esc(blk.placeholder)}"></textarea><button type="button">Send</button><div class="sp-status"></div></section>"""

template nbAsk*(tid, tquestion: string, tplaceholder = "") =
  ## An open question for the reader; the answer goes to the agent like a decision does.
  nb.add newNbAsk(id = tid, question = tquestion, placeholder = tplaceholder)

newNbBlock(NbPantelegrafo):
  page: string
  title: string
  toHtml:
    &"""<div id="pantelegrafo" data-page="{esc(blk.page)}" data-title="{esc(blk.title)}" hidden></div><style>{widgetCss}</style><script>{clientJs}</script>"""

template nbPantelegrafo*(tpage, ttitle: string) =
  ## Call once, at the end of the page: the page's name on the server, its title, the widgets'
  ## CSS and the client. The page then works on a pantelegrafo server, as a claude.ai artifact
  ## (declare the `comments` capability) and as a plain file.
  nb.add newNbPantelegrafo(page = tpage, title = ttitle)

