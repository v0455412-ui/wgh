# Changelog

## 0.1.0 — 2026-12-27

- Initial release for the MoonBit Online Open Source Hackathon 2026–2027
  (December season).
- OPML parser tolerant of real-world exporter variations (attribute casing
  and order, quote styles, comments, nested folders, XML entities).
- Feed flattening with folder paths, URL-normalized deduplication,
  two-list merge, validation, and document stats.
- OPML 2.0 / JSON / Markdown exporters with round-trip tests.
- Demo CLI (`moon run cmd/main`) merging two sample exports.
