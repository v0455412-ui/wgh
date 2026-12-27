# moonopml

A pure MoonBit OPML toolkit for podcast and RSS subscriptions:
parse, flatten, dedupe, merge, validate, and export OPML / JSON / Markdown.

OPML is the interchange format every podcast app and feed reader uses to
export and import subscription lists. When you move between apps you end up
with two exports that overlap in slightly different spellings of the same
feed URL (`http` vs `https`, host casing, default ports, trailing slashes,
fragments). moonopml is the small library that cleans that up.

一个纯 MoonBit 的 OPML 工具库，处理播客/RSS 订阅文件的解析、去重、合并、
校验与导出。换播客 App 时把两份订阅导出合并成一份干净的清单，就是它解决的问题。

## Features

- **Parse** OPML 1.0/2.0 exports as real apps produce them: any attribute
  order or casing (`xmlUrl` / `xmlurl`), single or double quotes,
  self-closing or paired `<outline>` tags, comments, processing
  instructions, nested folders, named and numeric XML entities
  (`&amp;`, `&#8212;`, `&#x1F399;`).
- **Flatten** the outline tree into feeds, keeping the folder path
  (`Tech / Podcasts`) each feed was filed under.
- **Dedupe** by a normalized URL key: scheme, host casing, default port,
  trailing slash, and fragment differences collapse to one subscription;
  the path stays case-sensitive.
- **Merge** two subscription lists with stable order and no duplicates.
- **Validate**: duplicate subscriptions, rss outlines missing `xmlUrl`,
  non-http(s) URLs, missing titles — as human-readable issue strings.
- **Export** back to importable OPML 2.0 (folders preserved), JSON for
  scripts, or Markdown for show notes and READMEs.
- **Zero dependencies.** One library file, hand-written XML scanner,
  runs anywhere MoonBit runs.

## Quick start

```bash
moon add v0455412-ui/moonopml
```

```moonbit
let doc = match @moonopml.parse(opml_text) {
  Ok(doc) => doc
  Err(msg) => abort(msg)
}
let unique = @moonopml.dedupe(@moonopml.feeds(doc))
println(@moonopml.to_markdown(doc.title, unique))
```

Merging two exports:

```moonbit
let merged = @moonopml.merge_feeds(
  @moonopml.feeds(doc_a),
  @moonopml.feeds(doc_b),
)
let importable = @moonopml.to_opml("My subscriptions", merged)
```

## Demo CLI

```bash
moon run cmd/main
```

Merges two sample exports (see `examples/`), deduplicates them, prints the
result as Markdown, JSON, and OPML, then re-parses and validates the export.

## Tests

```bash
moon test
```

Eight black-box tests cover parsing, entity decoding, URL normalization,
dedupe, merge, validation, stats, export round-tripping, and error cases.

## API

| Function | What it does |
| --- | --- |
| `parse(String) -> Result[Document, String]` | Parse an OPML document |
| `feeds(Document) -> Array[Feed]` | Flatten outlines into subscriptions |
| `normalize_url_key(String) -> String` | Deduplication key for a feed URL |
| `dedupe(Array[Feed]) -> Array[Feed]` | Drop duplicates, keep first |
| `merge_feeds(Array[Feed], Array[Feed]) -> Array[Feed]` | Merge + dedupe |
| `validate(Document) -> Array[String]` | Human-readable problems |
| `stats(Document) -> Stats` | Outline / folder / feed / duplicate counts |
| `to_opml(String, Array[Feed]) -> String` | OPML 2.0 export |
| `to_json(Array[Feed]) -> String` | JSON export |
| `to_markdown(String, Array[Feed]) -> String` | Markdown export |
| `decode_entities` / `escape_attr` / `escape_text` | XML entity helpers |

## Design notes

- The parser is a small scanner for the XML subset OPML uses in practice,
  not a general XML parser: no namespaces, no DTD, no CDATA sections.
  Unknown entities are preserved instead of failing the parse.
- Deduplication treats `http://` and `https://` spellings of the same feed
  as one subscription, because that is how the same list comes back from
  two different apps. The first occurrence wins, so folder and title come
  from the earliest export.
- Errors are values (`Result[Document, String]`) with reasons a person can
  act on, e.g. `unclosed <outline> element(s): 1 still open`.

## License

MIT
