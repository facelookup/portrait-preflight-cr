# visual_source_audit (`portrait-preflight-cr`)

A zero-dependency Crystal shard for normalizing visual-search result states, validating public source URLs, deduplicating hostnames, and separating verifiable source links from thumbnail-only or unavailable entries.

Maintained by the [Face Lookup](https://facelookup.net/) team to share our state-classification conventions for reviewing public web matches from authorized portrait searches. High similarity scores indicate visual resemblance only and do not verify identity.

## Installation

Add this shard to your `shard.yml`:

```yaml
dependencies:
  visual_source_audit:
    github: facelookup/portrait-preflight-cr
    version: ~> 0.1.0
```

## Quick Start

```crystal
require "visual_source_audit"

entries = [
  VisualSourceAudit::Candidate.new(
    similarity: 0.91,
    source_url: "https://example.org/gallery/photo-12?utm_source=demo",
    thumbnail_ok: true,
    http_status: 200
  ),
  VisualSourceAudit::Candidate.new(
    similarity: 0.84,
    source_url: "https://example.org/archive/item-9",
    thumbnail_ok: false,
    http_status: 200
  ),
  VisualSourceAudit::Candidate.new(
    similarity: 0.78,
    source_url: nil,
    thumbnail_ok: true,
    http_status: nil
  ),
]

summary = VisualSourceAudit.summarize(entries)
puts "verifiable=#{summary.verifiable_count} broken_thumb=#{summary.source_only_count} thumb_only=#{summary.thumbnail_only_count}"
```

### Example Output

```text
verifiable=1 broken_thumb=1 thumb_only=1
```

## Error Handling

Invalid inputs raise `ArgumentError` instead of silently producing misleading states:

- Similarity scores outside `0.0..1.0` or `NaN`
- Non-HTTP(S) schemes such as `javascript:` or `file:`
- Localhost or private-network hosts (e.g., `127.0.0.1`, `localhost`)

## Running Tests

```sh
crystal spec
```

## License

MIT — see [LICENSE](LICENSE).
