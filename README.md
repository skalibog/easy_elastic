# EasyElastic

> Build expressive Elasticsearch queries in Ruby without touching JSON.

[![CI](https://github.com/skalibog/easy_elastic/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/skalibog/easy_elastic/actions/workflows/ci.yml)
[![Coverage](https://img.shields.io/badge/coverage-SimpleCov%20via%20CI-4c1)](#quality)
[![Gem version](https://img.shields.io/badge/gem-alpha-blueviolet)](#status)
[![Docs](https://img.shields.io/badge/docs-README-success)](#table-of-contents)

EasyElastic is a batteries-included Ruby client for Elasticsearch. Configure the connection once, then model complex searches through chainable Ruby blocks that map 1:1 to Elasticsearch's Query DSL. No more manual JSON, string interpolation, or opaque responses—just a clean API that keeps Ruby developers in flow.

> **Status:** alpha. The API is stabilizing quickly, but expect sharp edges while we finish the remaining tasks in `TODO.md`.

---

## Table of contents

1. [Highlights](#highlights)
2. [Installation](#installation)
3. [Quick start](#quick-start)
4. [DSL cheat sheet](#dsl-cheat-sheet)
5. [Working with responses](#working-with-responses)
6. [Examples](#examples)
7. [Roadmap](#roadmap)
8. [Development](#development)
9. [Quality](#quality)
10. [Support & contributing](#support--contributing)

---

## Highlights

| Feature | Why it matters |
| --- | --- |
| **Modern DSL** | Compose bool queries, aggregations, highlights, and script fields with nested Ruby blocks that read like English. |
| **Chainable search builders** | Stage a query, add pagination or `_source` shaping later, and hand the builder to other objects before executing. |
| **Friendly responses** | Access hits, totals, aggregations, and highlights through light wrappers (`response.aggs.avg_price.value`). |
| **Drop-in compatibility** | Keep legacy JSON payloads around—`products.search(body: {...})` still works alongside the DSL. |
| **WebMock-friendly client** | Every HTTP request funnels through `EasyElastic.client.http`, making it trivial to stub in specs (see `spec/`). |
| **Examples + tests** | Two runnable example scripts plus a growing RSpec suite ensure the DSL stays honest. |
| **Automated CI** | GitHub Actions runs RuboCop, RSpec, and uploads SimpleCov coverage artefacts on every push and PR. |

---

## Installation

Add the gem to your bundle (Git source for now):

```ruby
gem 'easy_elastic', github: 'skalibog/easy_elastic'
```

Then install dependencies:

```bash
bundle install
```

Configure the client anywhere during boot:

```ruby
EasyElastic.configure do |config|
  config.hosts = ["http://localhost:9200"]
  config.username = ENV['ES_USER']
  config.password = ENV['ES_PASSWORD']
  config.log = !ENV['CI']
end
```

---

## Quick start

```ruby
require 'easy_elastic'
require 'time'

products = EasyElastic.client.index('products')

products.create(
  settings: { number_of_shards: 1 },
  mappings: {
    properties: {
      title: { type: 'text' },
      description: { type: 'text' },
      price: { type: 'float' },
      created_at: { type: 'date' }
    }
  }
) unless products.exists?

products.index_document('1', {
  title: 'Phone XYZ',
  description: 'Lightweight flagship smartphone',
  price: 699.0,
  created_at: Time.now.iso8601
})

response = products.search do
  query do
    bool do
      must   { match :title, 'phone' }
      filter { range :price, gte: 400, lte: 1_000 }
    end
  end

  aggregation :avg_price do
    avg :price
  end

  highlight do
    pre_tags '<mark>'
    post_tags '</mark>'
    field :title
  end

  size 5
end

puts "Hits: #{response.total_hits}"
puts "Average price: #{response.aggs.avg_price.value}"
response.hits.each do |hit|
  puts "- #{hit['_source']['title']} (#{hit['_score']})"
end
```

Prefer raw JSON? You can always pass a `body:` hash to `search` or `client.post` directly. The DSL simply saves you from stringifying those hashes yourself.

---

## DSL cheat sheet

All searches are initiated via `index.search do ... end`. Inside the block you have access to these building blocks:

| Helper | Description |
| --- | --- |
| `query { match :field, 'value' }` | Top-level query; supports `match`, `term`, `multi_match`, `range`, `exists`, etc. |
| `bool { must { ... }; filter { ... }; should(count: 1) { ... } }` | Compose bool logic with nested DSL blocks. |
| `aggregation :name do ... end` | Define metric/bucket aggregations; nest arbitrarily. |
| `highlight { field :title; pre_tags '<mark>' }` | Configure Elasticsearch highlights with friendly helpers. |
| `sort :price, :desc` | Append sort clauses; accepts hashes/arrays for geo and script sorts. |
| `size 25`, `from 50`, `page(page, per_page)` | Pagination controls. |
| `source { includes %w[title price]; excludes %w[description] }` | Shape `_source` to reduce payload size. |
| `script_fields { field(:score_boost) { source "doc['price'].value * 1.1" } }` | Inline painless scripts (see `EasyElastic::Search::DSL::ScriptFields`). |
| `geo_distance(field: :location, distance: '10km', lat: 51.5, lon: -0.1)` | Geo helpers for distance/bounding boxes. |

Every DSL object responds to `to_hash`, so you can drop into regular Ruby hashes for one-off clauses while retaining fluent builders.

---

## Working with responses

`EasyElastic::Response` wraps the raw Elasticsearch payload and exposes handy helpers:

- `response.hits` and `response.documents` (alias for `_source` maps)
- `response.total_hits` and `response.took`
- `response.aggs.avg_price.value` with graceful handling of missing keys
- `response.highlight_for(hit)` to grab highlight fragments per document

These helpers are chainable, so you can call `response.aggs.category.buckets.first.aggs.top_hit` without fear of `NoMethodError`—missing branches simply return `EasyElastic::Response::Null`.

---

## Examples

Two runnable scripts live under `examples/`:

- `examples/usage.rb` — seeds a demo index, performs bool queries, highlights, aggregations.
- `examples/advanced_search.rb` — showcases function-score queries, nested aggregations, `_source` shaping, and geo filters.

Run them with Elasticsearch running at `http://localhost:9200`:

```bash
ruby examples/usage.rb
ruby examples/advanced_search.rb
```

---

## Roadmap

The tactical backlog lives in [`TODO.md`](./TODO.md), while higher-level bets and experiments are outlined in [`IDEAS.md`](./IDEAS.md). Next up:

- ✅ Foundational RSpec/WebMock test suite.
- 🚧 GitHub Actions CI with coverage badge.
- 🚧 Scroll + bulk helper ergonomics.
- 🗺️ Transport abstraction (retries, connection pools, async adapters).
- 🤝 Rails / ActiveRecord integrations and CLI tooling.

If something on your wishlist is missing, please open an issue—we're shaping the API with early adopters.

---

## Development

1. Clone the repo and install dependencies.
2. Run the specs: `bundle exec rspec` (fast, no Elasticsearch required thanks to WebMock + SimpleCov).
3. Play with the example scripts against a local Elasticsearch node.
4. When contributing, include doc/example updates for any public API changes.

We use standard Ruby tooling plus RSpec. Formatters, linters, and CI configuration live under `.rubocop.yml` and `.github/workflows/ci.yml`.

---

## Quality

- `bundle exec rubocop` for linting and style consistency.
- `bundle exec reek` surfaces higher-level code smells (tuned via `.reek.yml`).
- `bundle exec fasterer` flags slow Ruby constructs with quicker drop-in replacements.
- `bundle exec rubycritic --no-browser --format console` generates maintainability scores (see `.rubycritic.yml`).
- `bundle exec bundler-audit --update` scans dependencies for known CVEs.
- `bundle exec rspec` generates coverage via SimpleCov; CI uploads the HTML report as an artifact so you can download it from each Actions run.

---

## Support & contributing

Issues and pull requests are welcome! If you're using EasyElastic in production (or planning to), we'd love to hear about your use case—drop a note in the issues list so we can prioritize the roadmap accordingly.

---

## License

MIT © Edward Skalibog
