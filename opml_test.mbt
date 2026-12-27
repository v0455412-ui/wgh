///|
const SAMPLE_OPML : String =
  #|<?xml version="1.0" encoding="UTF-8"?>
  #|<opml version="2.0">
  #|  <head><title>My Podcasts</title></head>
  #|  <body>
  #|    <outline text="Tech" title="Tech">
  #|      <outline text="Slow Down &amp; Listen" type="rss" xmlUrl="https://example.com/slow.xml" htmlUrl="https://example.com/slow"/>
  #|      <outline text='Daily News' type='rss' xmlUrl='http://EXAMPLE.com:80/news.xml/'/>
  #|    </outline>
  #|    <outline text="Comedy" type="rss" xmlUrl="https://example.com/comedy.xml" category="fun"/>
  #|    <!-- duplicate of the first feed, exported by another app -->
  #|    <outline text="Slow Down (copy)" type="rss" xmlUrl="http://example.com/slow.xml#frag"/>
  #|  </body>
  #|</opml>
  #|

///|
test "parse extracts title, folders and feeds" {
  let doc = match @moonopml.parse(SAMPLE_OPML) {
    Ok(doc) => doc
    Err(msg) => fail(msg)
  }
  inspect(doc.title, content="My Podcasts")
  let list = @moonopml.feeds(doc)
  inspect(list.length(), content="4")
  inspect(list[0].title, content="Slow Down & Listen")
  inspect(list[0].folder, content="Tech")
  inspect(list[2].folder, content="")
  inspect(list[2].category, content="fun")
}

///|
test "dedupe treats scheme, host case, port, slash and fragment as same" {
  let doc = match @moonopml.parse(SAMPLE_OPML) {
    Ok(doc) => doc
    Err(msg) => fail(msg)
  }
  let unique = @moonopml.dedupe(@moonopml.feeds(doc))
  inspect(unique.length(), content="3")
  inspect(
    @moonopml.normalize_url_key("http://EXAMPLE.com:80/news.xml/"),
    content="https://example.com/news.xml",
  )
  inspect(
    @moonopml.normalize_url_key("https://example.com/Feed.XML"),
    content="https://example.com/Feed.XML",
  )
}

///|
test "merge keeps order and drops cross-list duplicates" {
  let a = match @moonopml.parse(SAMPLE_OPML) {
    Ok(doc) => @moonopml.feeds(doc)
    Err(msg) => fail(msg)
  }
  let other =
    #|<opml version="1.0"><body>
    #|<outline text="New Show" type="rss" xmlUrl="https://example.com/new.xml"/>
    #|<outline text="Comedy again" type="rss" xmlUrl="https://example.com/comedy.xml"/>
    #|</body></opml>
  let b = match @moonopml.parse(other) {
    Ok(doc) => @moonopml.feeds(doc)
    Err(msg) => fail(msg)
  }
  let merged = @moonopml.merge_feeds(a, b)
  inspect(merged.length(), content="4")
  inspect(merged[3].title, content="New Show")
}

///|
test "validate reports duplicates and missing xmlUrl" {
  let doc = match @moonopml.parse(SAMPLE_OPML) {
    Ok(doc) => doc
    Err(msg) => fail(msg)
  }
  let issues = @moonopml.validate(doc)
  inspect(issues.length(), content="1")
  let broken =
    #|<opml><body><outline text="No URL" type="rss"/></body></opml>
  let broken_doc = match @moonopml.parse(broken) {
    Ok(doc) => doc
    Err(msg) => fail(msg)
  }
  inspect(@moonopml.validate(broken_doc).length(), content="1")
}

///|
test "stats counts outlines, folders, feeds, duplicates" {
  let doc = match @moonopml.parse(SAMPLE_OPML) {
    Ok(doc) => doc
    Err(msg) => fail(msg)
  }
  let s = @moonopml.stats(doc)
  inspect(s.outlines, content="5")
  inspect(s.folders, content="1")
  inspect(s.feeds, content="4")
  inspect(s.duplicates, content="1")
}

///|
test "exports round-trip through the parser" {
  let doc = match @moonopml.parse(SAMPLE_OPML) {
    Ok(doc) => doc
    Err(msg) => fail(msg)
  }
  let unique = @moonopml.dedupe(@moonopml.feeds(doc))
  let exported = @moonopml.to_opml("Merged", unique)
  let reparsed = match @moonopml.parse(exported) {
    Ok(doc) => doc
    Err(msg) => fail(msg)
  }
  inspect(reparsed.title, content="Merged")
  inspect(@moonopml.feeds(reparsed).length(), content="3")
  inspect(@moonopml.feeds(reparsed)[0].folder, content="Tech")
  inspect(@moonopml.to_json(unique).contains("\"xmlUrl\""), content="true")
  inspect(
    @moonopml.to_markdown("Merged", unique).contains("## Tech"),
    content="true",
  )
}

///|
test "entities decode, including numeric references" {
  inspect(@moonopml.decode_entities("A &amp; B &lt;x&gt;"), content="A & B <x>")
  inspect(@moonopml.decode_entities("&#8212;"), content="—")
  inspect(@moonopml.decode_entities("&#x1F399;"), content="🎙")
  inspect(@moonopml.decode_entities("&unknown;"), content="&unknown;")
  inspect(@moonopml.escape_attr("a\"b&c"), content="a&quot;b&amp;c")
}

///|
test "invalid input is rejected with a reason" {
  match @moonopml.parse("hello, not xml") {
    Ok(_) => fail("should not parse")
    Err(msg) => inspect(msg.contains("missing <opml>"), content="true")
  }
  match @moonopml.parse("<opml><body><outline text=\"x\"></body></opml>") {
    Ok(_) => fail("should not parse")
    Err(msg) => inspect(msg.contains("unclosed"), content="true")
  }
}

///|
test "url normalization unifies scheme, host case, port, slash, fragment" {
  inspect(
    @moonopml.normalize_url_key("HTTP://Example.COM:80/feed/#top"),
    content=@moonopml.normalize_url_key("https://example.com/feed"),
  )
  inspect(
    @moonopml.normalize_url_key("https://example.com:443/Feed"),
    content="https://example.com/Feed",
  )
}

///|
test "validate flags duplicates and bad urls, stats counts them" {
  let xml =
    #|<opml version="2.0"><head><title>t</title></head><body>
    #|<outline text="A" type="rss" xmlUrl="https://a.example/feed"/>
    #|<outline text="A again" type="rss" xmlUrl="http://A.example/feed/"/>
    #|<outline text="B" type="rss" xmlUrl="ftp://b.example/feed"/>
    #|</body></opml>
  let doc = match @moonopml.parse(xml) {
    Ok(doc) => doc
    Err(msg) => fail(msg)
  }
  let issues = @moonopml.validate(doc)
  inspect(issues.length(), content="2")
  let s = @moonopml.stats(doc)
  inspect(s.feeds, content="3")
  inspect(s.duplicates, content="1")
}
