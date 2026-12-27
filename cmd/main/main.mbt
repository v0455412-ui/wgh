// Demo CLI: merges two OPML exports (the classic "moved podcast apps"
// situation), deduplicates them, validates the result, and prints the
// merged subscription list as Markdown, JSON, and OPML.
//
// Run from the project root:  moon run cmd/main

///|
const EXPORT_A : String =
  #|<?xml version="1.0" encoding="UTF-8"?>
  #|<opml version="2.0">
  #|  <head><title>Podcast App A</title></head>
  #|  <body>
  #|    <outline text="故事" title="故事">
  #|      <outline text="减速慢行∞" type="rss" xmlUrl="https://example.com/slow-down.xml" htmlUrl="https://example.com/slow-down"/>
  #|      <outline text="Daily Tech" type="rss" xmlUrl="https://example.com/daily-tech.xml"/>
  #|    </outline>
  #|    <outline text="Comedy Hour" type="rss" xmlUrl="https://example.com/comedy.xml"/>
  #|  </body>
  #|</opml>
  #|

///|
const EXPORT_B : String =
  #|<?xml version="1.0" encoding="UTF-8"?>
  #|<opml version="1.0">
  #|  <head><title>Feed Reader B</title></head>
  #|  <body>
  #|    <outline text="减速慢行∞" type="rss" xmlUrl="http://example.com/slow-down.xml/"/>
  #|    <outline text="Science Weekly" type="rss" xmlUrl="https://example.com/science.xml"/>
  #|  </body>
  #|</opml>
  #|

///|
fn must_parse(name : String, text : String) -> @opml.Document {
  match @opml.parse(text) {
    Ok(doc) => doc
    Err(msg) => {
      println("failed to parse \{name}: \{msg}")
      abort("unreachable")
    }
  }
}

///|
fn main {
  let doc_a = must_parse("export A", EXPORT_A)
  let doc_b = must_parse("export B", EXPORT_B)
  let stats_a = @opml.stats(doc_a)
  println(
    "A '\{doc_a.title}': \{stats_a.feeds} feeds in \{stats_a.folders} folder(s)",
  )
  let merged = @opml.merge_feeds(@opml.feeds(doc_a), @opml.feeds(doc_b))
  println("Merged and deduplicated: \{merged.length()} subscriptions\n")
  println(@opml.to_markdown("My subscriptions", merged))
  println("JSON export:")
  println(@opml.to_json(merged))
  println("OPML export (import this into your podcast app):")
  println(@opml.to_opml("My subscriptions", merged))
  let reparsed = must_parse(
    "merged export",
    @opml.to_opml("My subscriptions", merged),
  )
  let issues = @opml.validate(reparsed)
  if issues.length() == 0 {
    println("Validation: clean, no issues.")
  } else {
    for issue in issues {
      println("Validation issue: \{issue}")
    }
  }
}
