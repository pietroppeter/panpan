## The smallest MCP server that works: JSON-RPC over one HTTP POST (the "Streamable HTTP"
## transport, answering with plain JSON, never a stream). Enough for `claude mcp add --transport
## http pantelegrafo https://.../mcp --header "Authorization: Bearer ..."`.
import std/json

type ToolSet* = object
  inbox*: proc(since, wait: int): JsonNode {.gcsafe.}
  open*: proc(): JsonNode {.gcsafe.}
  reply*: proc(page, refId, text: string): JsonNode {.gcsafe.}
  publish*: proc(page, html, note: string): JsonNode {.gcsafe.}
  decisions*: proc(page: string): JsonNode {.gcsafe.}
  pages*: proc(): JsonNode {.gcsafe.}
  claim*: proc(page, label, url: string): JsonNode {.gcsafe.}

proc schema(props: openArray[(string, string, string)], required: openArray[string]): JsonNode =
  result = %*{"type": "object", "properties": {}, "required": required}
  for (name, typ, desc) in props: result["properties"][name] = %*{"type": typ, "description": desc}

let tools = %*[
  {"name": "inbox", "description": "What people did on the pages after `since` (a seq number): comments, decisions, answers, replies. Waits up to `wait` seconds (max 50) for something new.",
   "inputSchema": schema([("since", "integer", "last seq you have seen, 0 for all"), ("wait", "integer", "seconds to wait for news")], [])},
  {"name": "open_threads", "description": "Comments, decisions and answers no agent has replied to yet: your to-do list.",
   "inputSchema": schema([], [])},
  {"name": "reply", "description": "Reply in a thread on a page. `ref` is the seq of the event that started the thread. The page shows it live.",
   "inputSchema": schema([("page", "string", "page name"), ("ref", "string", "seq of the thread's first event"), ("text", "string", "your reply, plain text")], ["page", "ref", "text"])},
  {"name": "publish", "description": "Publish a new version of a page (the whole built HTML). Viewers get a 'new version' banner.",
   "inputSchema": schema([("page", "string", "page name"), ("html", "string", "the complete HTML document"), ("note", "string", "what changed, one line")], ["page", "html"])},
  {"name": "decisions", "description": "The latest decision on each decision block of a page. Agents read decisions; only people take them.",
   "inputSchema": schema([("page", "string", "page name")], ["page"])},
  {"name": "pages", "description": "Every page on this server: its link, who handles it, how many threads wait for an agent, where its reviews become GitHub issues.",
   "inputSchema": schema([], [])},
  {"name": "claim", "description": "Say that you handle a page: its readers see `label` linking to `url` (for example your chat or thread), so they know where their taps go. Empty label to let go.",
   "inputSchema": schema([("page", "string", "page name"), ("label", "string", "who handles it, e.g. 'Claude, thread: Release yamly'"), ("url", "string", "a link to that chat or thread")], ["page", "label"])}]

proc rpc(id: JsonNode, res: JsonNode): JsonNode = %*{"jsonrpc": "2.0", "id": id, "result": res}
proc rpcError(id: JsonNode, code: int, msg: string): JsonNode =
  %*{"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": msg}}

proc call(t: ToolSet, name: string, a: JsonNode): JsonNode =
  case name
  of "inbox": t.inbox(a{"since"}.getInt, a{"wait"}.getInt)
  of "open_threads": t.open()
  of "reply": t.reply(a["page"].getStr, a["ref"].getStr, a["text"].getStr)
  of "publish": t.publish(a["page"].getStr, a["html"].getStr, a{"note"}.getStr)
  of "decisions": t.decisions(a["page"].getStr)
  of "pages": t.pages()
  of "claim": t.claim(a["page"].getStr, a["label"].getStr, a{"url"}.getStr)
  else: raise newException(KeyError, "no tool " & name)

proc handleMcp*(body: string, t: ToolSet): (int, string) =
  let msg = try: parseJson(body) except JsonParsingError: return (400, $rpcError(newJNull(), -32700, "parse error"))
  let id = msg{"id"}
  let meth = msg{"method"}.getStr
  if id == nil: return (202, "")   # a notification (notifications/initialized...): nothing to answer
  case meth
  of "initialize":
    (200, $rpc(id, %*{"protocolVersion": msg{"params"}{"protocolVersion"}.getStr("2025-06-18"),
      "capabilities": {"tools": {}},
      "serverInfo": {"name": "pantelegrafo", "version": "0.1.0"},
      "instructions": "People review pages here and take decisions. Read inbox or open_threads, reply in threads, publish new versions. Never decide for them."}))
  of "ping": (200, $rpc(id, newJObject()))
  of "tools/list": (200, $rpc(id, %*{"tools": tools}))
  of "tools/call":
    let p = msg{"params"}
    try:
      let args = (if p{"arguments"}.isNil: newJObject() else: p["arguments"])
      let res = call(t, p["name"].getStr, args)
      (200, $rpc(id, %*{"content": [{"type": "text", "text": res.pretty}]}))
    except CatchableError as e:
      (200, $rpc(id, %*{"content": [{"type": "text", "text": e.msg}], "isError": true}))
  else: (200, $rpcError(id, -32601, "no method " & meth))
