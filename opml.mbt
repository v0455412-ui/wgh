// moonopml — a pure MoonBit OPML toolkit for podcast / RSS subscriptions.
//
// OPML is the interchange format every podcast app and feed reader uses to
// export and import subscription lists. This library parses an OPML document
// into a typed outline tree, flattens it into feeds, and provides the small
// operations people actually need when moving subscriptions between apps:
// deduplication, merging two exports, validation, and re-export as
// OPML, JSON, or Markdown.
//
// The implementation is deliberately dependency-free: a small hand-written
// XML scanner that understands the subset of XML OPML files use in practice
// (elements, attributes with single or double quotes, comments, processing
// instructions, CDATA-free text, and named/numeric character entities).

///|
/// One `<outline>` element. Folder outlines have children and usually no
/// `xml_url`; feed outlines have `type_ == "rss"` and an `xml_url`.
pub(all) struct Outline {
  text : String
  title : String
  type_ : String
  xml_url : String
  html_url : String
  category : String
  children : Array[Outline]
}

///|
/// A parsed OPML document: the `<head><title>` plus the top-level outlines.
pub(all) struct Document {
  title : String
  outlines : Array[Outline]
}

///|
/// A single subscription, flattened out of the outline tree.
/// `folder` is the outline path the feed lived under, joined with " / ",
/// or "" for top-level feeds.
pub(all) struct Feed {
  title : String
  xml_url : String
  html_url : String
  category : String
  folder : String
}

///|
/// Counts describing a document, for CLI summaries and sanity checks.
pub(all) struct Stats {
  outlines : Int32
  folders : Int32
  feeds : Int32
  duplicates : Int32
}

///|
fn is_space(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\n' || c == '\r'
}

///|
fn trim_str(s : String) -> String {
  s.trim().to_owned()
}

///|
/// Decode the XML entities that appear in real OPML exports:
/// `&amp; &lt; &gt; &quot; &apos;` and numeric `&#123;` / `&#x1F600;`.
/// Unknown entities are left as-is rather than failing the whole parse.
pub fn decode_entities(s : String) -> String {
  let out = StringBuilder()
  let n = s.length()
  let mut i = 0
  while i < n {
    match s.get_char(i) {
      Some('&') => {
        // Find the terminating ';' within a short window.
        let mut j = i + 1
        let mut semi = -1
        while j < n && j <= i + 12 {
          if s.get_char(j) == Some(';') {
            semi = j
            break
          }
          j = j + 1
        }
        if semi < 0 {
          out.write_char('&')
          i = i + 1
        } else {
          let ent = s[i + 1:semi].to_owned()
          let decoded : String? = match ent {
            "amp" => Some("&")
            "lt" => Some("<")
            "gt" => Some(">")
            "quot" => Some("\"")
            "apos" => Some("'")
            _ => decode_numeric_entity(ent)
          }
          match decoded {
            Some(text) => out.write_string(text)
            None => out.write_string(s[i:semi + 1].to_owned())
          }
          i = semi + 1
        }
      }
      Some(c) => {
        out.write_char(c)
        i = i + 1
      }
      None => i = i + 1
    }
  }
  out.to_string()
}

///|
fn decode_numeric_entity(ent : String) -> String? {
  if !ent.has_prefix("#") {
    return None
  }
  let body = ent[1:].to_owned()
  let mut value = 0
  let mut ok = body.length() > 0
  if body.has_prefix("x") || body.has_prefix("X") {
    let hex = body[1:].to_owned()
    if hex.length() == 0 {
      ok = false
    }
    for c in hex {
      let digit = match c {
        '0'..<='9' => c.to_int() - '0'.to_int()
        'a'..<='f' => c.to_int() - 'a'.to_int() + 10
        'A'..<='F' => c.to_int() - 'A'.to_int() + 10
        _ => -1
      }
      if digit < 0 {
        ok = false
      } else {
        value = value * 16 + digit
      }
    }
  } else {
    for c in body {
      if c >= '0' && c <= '9' {
        value = value * 10 + (c.to_int() - '0'.to_int())
      } else {
        ok = false
      }
    }
  }
  if ok && value > 0 && value < 0x110000 {
    Some(value.unsafe_to_char().to_string())
  } else {
    None
  }
}

///|
/// Escape a string for use inside a double-quoted XML attribute.
pub fn escape_attr(s : String) -> String {
  s
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
  .replace_all(old="\"", new="&quot;")
}

///|
/// Escape a string for use as XML element text.
pub fn escape_text(s : String) -> String {
  s
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
}

///|
/// Parse the attribute list of a tag body such as
/// `outline text="A &amp; B" xmlUrl='https://example.com/feed'`.
/// Returns (element name, attributes). Attribute names are lower-cased so
/// `xmlUrl`, `xmlurl`, and `XMLURL` from different exporters all match.
fn parse_tag(content : String) -> (String, Array[(String, String)]) {
  let attrs : Array[(String, String)] = []
  let n = content.length()
  let mut i = 0
  while i < n && is_space(content.get_char(i).unwrap_or(' ')) {
    i = i + 1
  }
  let name_start = i
  while i < n &&
        !is_space(content.get_char(i).unwrap_or(' ')) &&
        content.get_char(i) != Some('/') {
    i = i + 1
  }
  let name = content[name_start:i].to_owned().to_lower()
  while i < n {
    while i < n &&
          (
            is_space(content.get_char(i).unwrap_or(' ')) ||
            content.get_char(i) == Some('/')
          ) {
      i = i + 1
    }
    if i >= n {
      break
    }
    let attr_start = i
    while i < n &&
          content.get_char(i) != Some('=') &&
          !is_space(content.get_char(i).unwrap_or(' ')) {
      i = i + 1
    }
    let attr_name = content[attr_start:i].to_owned().to_lower()
    while i < n && is_space(content.get_char(i).unwrap_or(' ')) {
      i = i + 1
    }
    let mut attr_value = ""
    if i < n && content.get_char(i) == Some('=') {
      i = i + 1
      while i < n && is_space(content.get_char(i).unwrap_or(' ')) {
        i = i + 1
      }
      if i < n &&
        (content.get_char(i) == Some('"') || content.get_char(i) == Some('\'')) {
        let quote = content.get_char(i).unwrap_or('"')
        i = i + 1
        let value_start = i
        while i < n && content.get_char(i) != Some(quote) {
          i = i + 1
        }
        attr_value = content[value_start:i].to_owned()
        if i < n {
          i = i + 1
        }
      }
    }
    if attr_name.length() > 0 {
      attrs.push((attr_name, decode_entities(attr_value)))
    }
  }
  (name, attrs)
}

///|
fn attr_value(attrs : Array[(String, String)], key : String) -> String {
  for (name, value) in attrs {
    if name == key {
      return value
    }
  }
  ""
}

///|
/// Parse an OPML document.
///
/// Tolerates the variations real exporters produce: attribute order and
/// casing, single or double quotes, self-closing or paired outline tags,
/// comments, processing instructions, and nested folder outlines.
/// Returns `Err` with a human-readable reason when the input is not OPML
/// or the outline nesting is unbalanced.
pub fn parse(input : String) -> Result[Document, String] {
  if !input.to_lower().contains("<opml") {
    return Err("not an OPML document: missing <opml> root element")
  }
  let roots : Array[Outline] = []
  let stack : Array[Outline] = []
  let mut doc_title = ""
  let mut capturing_title = false
  let n = input.length()
  let mut i = 0
  while i < n {
    if input.get_char(i) != Some('<') {
      // Text run up to the next tag.
      let start = i
      while i < n && input.get_char(i) != Some('<') {
        i = i + 1
      }
      if capturing_title {
        let text = trim_str(decode_entities(input[start:i].to_owned()))
        if text.length() > 0 {
          doc_title = text
        }
      }
      continue
    }
    // Comments may contain '>', so handle them before the generic scan.
    if input[i:Int32::min(n, i + 4)].to_owned() == "<!--" {
      match input[i:].to_owned().find("-->") {
        Some(offset) => i = i + offset + 3
        None => return Err("unterminated XML comment")
      }
      continue
    }
    // Find the closing '>' respecting quoted attribute values.
    let mut j = i + 1
    let mut quote : Char? = None
    let mut closed = false
    while j < n {
      let c = input.get_char(j).unwrap_or(' ')
      match quote {
        Some(q) => if c == q { quote = None }
        None =>
          if c == '"' || c == '\'' {
            quote = Some(c)
          } else if c == '>' {
            closed = true
            break
          }
      }
      j = j + 1
    }
    if !closed {
      return Err("unterminated tag at offset \{i}")
    }
    let content = input[i + 1:j].to_owned()
    i = j + 1
    let trimmed = trim_str(content)
    if trimmed.has_prefix("?") || trimmed.has_prefix("!") {
      continue
    }
    if trimmed.has_prefix("/") {
      let name = trim_str(trimmed[1:].to_owned()).to_lower()
      if name == "outline" {
        if stack.length() == 0 {
          return Err("unbalanced </outline> with no matching <outline>")
        }
        ignore(stack.pop())
      } else if name == "title" {
        capturing_title = false
      }
      continue
    }
    let self_closing = trimmed.has_suffix("/")
    let (name, attrs) = parse_tag(content)
    if name == "title" && !self_closing {
      capturing_title = true
    } else if name == "outline" {
      let text = attr_value(attrs, "text")
      let title = attr_value(attrs, "title")
      let outline : Outline = {
        text: if text.length() > 0 {
          text
        } else {
          title
        },
        title,
        type_: attr_value(attrs, "type"),
        xml_url: attr_value(attrs, "xmlurl"),
        html_url: attr_value(attrs, "htmlurl"),
        category: attr_value(attrs, "category"),
        children: [],
      }
      if stack.length() > 0 {
        stack[stack.length() - 1].children.push(outline)
      } else {
        roots.push(outline)
      }
      if !self_closing {
        stack.push(outline)
      }
    }
  }
  if stack.length() > 0 {
    return Err("unclosed <outline> element(s): \{stack.length()} still open")
  }
  Ok({ title: doc_title, outlines: roots, })
}

///|
fn collect_feeds(
  outlines : Array[Outline],
  folder : String,
  out : Array[Feed],
) -> Unit {
  for outline in outlines {
    if outline.xml_url.length() > 0 {
      out.push({
        title: outline.text,
        xml_url: outline.xml_url,
        html_url: outline.html_url,
        category: outline.category,
        folder,
      })
    }
    if outline.children.length() > 0 {
      let child_folder = if folder.length() == 0 {
        outline.text
      } else {
        "\{folder} / \{outline.text}"
      }
      collect_feeds(outline.children, child_folder, out)
    }
  }
}

///|
/// Flatten a document into its subscriptions, in document order,
/// remembering the folder path each feed was filed under.
pub fn feeds(doc : Document) -> Array[Feed] {
  let out : Array[Feed] = []
  collect_feeds(doc.outlines, "", out)
  out
}

///|
/// The comparison key used for deduplication. Two feed URLs are treated as
/// the same subscription when they differ only by scheme (http vs https),
/// host casing, a default port, a trailing slash, or a fragment — the
/// differences that appear when the same list is exported by two apps.
/// The path itself stays case-sensitive.
pub fn normalize_url_key(url : String) -> String {
  let mut s = trim_str(url)
  match s.find("#") {
    Some(hash) => s = s[0:hash].to_owned()
    None => ()
  }
  match s.find("://") {
    Some(sep) => {
      let rest = s[sep + 3:].to_owned()
      let (host, path) = match rest.find("/") {
        Some(slash) => (rest[0:slash].to_owned(), rest[slash:].to_owned())
        None => (rest, "")
      }
      let mut clean_host = host.to_lower()
      if clean_host.has_suffix(":80") {
        clean_host = clean_host[0:clean_host.length() - 3].to_owned()
      } else if clean_host.has_suffix(":443") {
        clean_host = clean_host[0:clean_host.length() - 4].to_owned()
      }
      let mut clean_path = path
      while clean_path.length() > 1 && clean_path.has_suffix("/") {
        clean_path = clean_path[0:clean_path.length() - 1].to_owned()
      }
      "https://\{clean_host}\{clean_path}"
    }
    None => s.to_lower()
  }
}

///|
/// Remove duplicate subscriptions, keeping the first occurrence
/// (and therefore the folder and title from the earliest export).
pub fn dedupe(list : Array[Feed]) -> Array[Feed] {
  let seen : Array[String] = []
  let out : Array[Feed] = []
  for feed in list {
    let key = normalize_url_key(feed.xml_url)
    if key.length() == 0 || !seen.contains(key) {
      seen.push(key)
      out.push(feed)
    }
  }
  out
}

///|
/// Merge two subscription lists into one deduplicated list.
/// Order is stable: everything from `a` first, then new feeds from `b`.
pub fn merge_feeds(a : Array[Feed], b : Array[Feed]) -> Array[Feed] {
  let combined : Array[Feed] = []
  for feed in a {
    combined.push(feed)
  }
  for feed in b {
    combined.push(feed)
  }
  dedupe(combined)
}

///|
/// Human-readable problems with a document: feeds without a URL,
/// non-http(s) URLs, missing titles, and duplicate subscriptions.
/// An empty result means the document is clean.
pub fn validate(doc : Document) -> Array[String] {
  let issues : Array[String] = []
  let list = feeds(doc)
  let seen : Array[String] = []
  for feed in list {
    let label = if feed.title.length() > 0 { feed.title } else { feed.xml_url }
    if feed.title.length() == 0 {
      issues.push("feed with no title: \{feed.xml_url}")
    }
    let lower = feed.xml_url.to_lower()
    if !lower.has_prefix("http://") && !lower.has_prefix("https://") {
      issues.push("feed '\{label}' has a non-http(s) xmlUrl: \{feed.xml_url}")
    }
    let key = normalize_url_key(feed.xml_url)
    if seen.contains(key) {
      issues.push("duplicate subscription: \{label} (\{feed.xml_url})")
    } else {
      seen.push(key)
    }
  }
  fn walk(outlines : Array[Outline]) -> Unit {
    for outline in outlines {
      if outline.type_.to_lower() == "rss" && outline.xml_url.length() == 0 {
        issues.push("rss outline '\{outline.text}' is missing xmlUrl")
      }
      walk(outline.children)
    }
  }
  walk(doc.outlines)
  issues
}

///|
fn count_outlines(outlines : Array[Outline]) -> (Int32, Int32) {
  let mut total = 0
  let mut folders = 0
  for outline in outlines {
    total = total + 1
    if outline.children.length() > 0 {
      folders = folders + 1
      let (child_total, child_folders) = count_outlines(outline.children)
      total = total + child_total
      folders = folders + child_folders
    }
  }
  (total, folders)
}

///|
/// Outline / folder / feed / duplicate counts for a document.
pub fn stats(doc : Document) -> Stats {
  let (total, folders) = count_outlines(doc.outlines)
  let list = feeds(doc)
  {
    outlines: total,
    folders,
    feeds: list.length(),
    duplicates: list.length() - dedupe(list).length(),
  }
}

///|
fn feed_outline_line(feed : Feed, indent : String) -> String {
  let mut line = "\{indent}<outline text=\"\{escape_attr(feed.title)}\" title=\"\{escape_attr(feed.title)}\" type=\"rss\" xmlUrl=\"\{escape_attr(feed.xml_url)}\""
  if feed.html_url.length() > 0 {
    line = line + " htmlUrl=\"\{escape_attr(feed.html_url)}\""
  }
  if feed.category.length() > 0 {
    line = line + " category=\"\{escape_attr(feed.category)}\""
  }
  line + "/>"
}

///|
/// Serialize feeds back to an OPML 2.0 document that podcast apps and
/// feed readers can import. Feeds sharing a folder are grouped under a
/// folder outline; folder order follows first appearance.
pub fn to_opml(title : String, list : Array[Feed]) -> String {
  let out = StringBuilder()
  out.write_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  out.write_string("<opml version=\"2.0\">\n  <head>\n    <title>")
  out.write_string(escape_text(title))
  out.write_string("</title>\n  </head>\n  <body>\n")
  let folder_names : Array[String] = []
  for feed in list {
    if !folder_names.contains(feed.folder) {
      folder_names.push(feed.folder)
    }
  }
  for folder in folder_names {
    if folder.length() == 0 {
      for feed in list {
        if feed.folder.length() == 0 {
          out.write_string(feed_outline_line(feed, "    "))
          out.write_string("\n")
        }
      }
    } else {
      out.write_string(
        "    <outline text=\"\{escape_attr(folder)}\" title=\"\{escape_attr(folder)}\">\n",
      )
      for feed in list {
        if feed.folder == folder {
          out.write_string(feed_outline_line(feed, "      "))
          out.write_string("\n")
        }
      }
      out.write_string("    </outline>\n")
    }
  }
  out.write_string("  </body>\n</opml>\n")
  out.to_string()
}

///|
fn escape_json(s : String) -> String {
  let out = StringBuilder()
  for c in s {
    match c {
      '"' => out.write_string("\\\"")
      '\\' => out.write_string("\\\\")
      '\n' => out.write_string("\\n")
      '\r' => out.write_string("\\r")
      '\t' => out.write_string("\\t")
      _ =>
        if c.to_int() < 0x20 {
          out.write_string("\\u00")
          let hex = "0123456789abcdef"
          out.write_char(hex.get_char(c.to_int() / 16).unwrap_or('0'))
          out.write_char(hex.get_char(c.to_int() % 16).unwrap_or('0'))
        } else {
          out.write_char(c)
        }
    }
  }
  out.to_string()
}

///|
/// Serialize feeds as a JSON array, for scripts and other tools.
pub fn to_json(list : Array[Feed]) -> String {
  let out = StringBuilder()
  out.write_string("[\n")
  for i, feed in list {
    out.write_string("  {\"title\": \"\{escape_json(feed.title)}\", ")
    out.write_string("\"xmlUrl\": \"\{escape_json(feed.xml_url)}\", ")
    out.write_string("\"htmlUrl\": \"\{escape_json(feed.html_url)}\", ")
    out.write_string("\"category\": \"\{escape_json(feed.category)}\", ")
    out.write_string("\"folder\": \"\{escape_json(feed.folder)}\"}")
    if i + 1 < list.length() {
      out.write_string(",")
    }
    out.write_string("\n")
  }
  out.write_string("]\n")
  out.to_string()
}

///|
/// Serialize feeds as a Markdown list grouped by folder,
/// handy for show notes, READMEs, and sharing a subscription list.
pub fn to_markdown(title : String, list : Array[Feed]) -> String {
  let out = StringBuilder()
  out.write_string("# \{title}\n\n")
  let folder_names : Array[String] = []
  for feed in list {
    if !folder_names.contains(feed.folder) {
      folder_names.push(feed.folder)
    }
  }
  for folder in folder_names {
    if folder.length() > 0 {
      out.write_string("## \{folder}\n\n")
    }
    for feed in list {
      if feed.folder == folder {
        let link = if feed.html_url.length() > 0 {
          feed.html_url
        } else {
          feed.xml_url
        }
        out.write_string("- [\{feed.title}](\{link}) — \{feed.xml_url}\n")
      }
    }
    out.write_string("\n")
  }
  out.to_string()
}
