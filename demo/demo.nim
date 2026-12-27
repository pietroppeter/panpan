## A small page to try pantelegrafo with: two decisions, one question, some text to select.
## nim r demo/demo.nim   (writes demo/demo.html, which the server serves at /p/demo/)
import std/[os, json]
import nimib
import pantelegrafo/blocks

nbInit
nb.doc.filename = currentSourcePath().parentDir / "demo.html"
nb.title = "Release plan for yamly 1.0"
nb.doc.context["stylesheet"] = %"""<style>
body{margin:0;background:var(--paper);color:var(--ink);font:17px/1.6 Georgia,serif;padding:0 1rem 5rem}
main{max-width:44rem;margin:0 auto}h1,h2{font-family:var(--signfont);color:var(--sign)}
code{font-family:var(--mono);font-size:.86em}</style>"""
nb.doc.context["highlight"] = %""
nb.doc.context["highlightJs"] = %""
nb.doc.context["disableHighlightJs"] = %true

nbText: """
# Release plan for yamly 1.0

The agent finished the last two features. The test suite passes on Nim 2.2 and 2.4, and the
benchmarks show yamly parses a 10 MB file in 0.4 s, about as fast as NimYAML. What is left is
the release itself, and that is a decision for a person.
"""
nbDecide("version", "Which version number should this release get?", [
  ("1.0.0", "1.0.0", "Say the API is stable from now on: breaking changes need a 2.0."),
  ("0.9.0", "0.9.0", "One more round of feedback before promising anything."),
  ("1.0.0-rc1", "1.0.0-rc1", "A release candidate: real users, but no promise yet.")], "0.9.0")
nbText: """
## Changelog

- Anchors and aliases round trip, with a limit on alias expansion (no billion laughs).
- Error messages show the line and a caret under the column.
- `toYaml` writes block style by default, flow style for short sequences.
"""
nbDecide("announce", "Where should the agent announce it?", [
  ("forum", "Nim forum", "A post in the Announcements category, with the changelog."),
  ("both", "Forum and Discord", "The post, plus a two-line message with the link in #main."),
  ("none", "Nowhere yet", "Tag the release only; announce it after a week of use.")], "forum")
nbAsk("notes", "Anything the release notes should say that the changelog does not?",
      "e.g. thank the person who reported the alias bug")
nbPantelegrafo("demo", "Release plan for yamly 1.0")
nbSave
