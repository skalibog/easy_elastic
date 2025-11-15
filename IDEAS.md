# Ideas & Future Directions

This document captures the higher-altitude concepts we want EasyElastic to grow into. Think of it as the product backlog's "north star" companion to `TODO.md`.

---

## North Star

- **Delight-first Ruby experience**: Elasticsearch power without JSON fatigue; ergonomics rival Rails ActiveRecord scopes.
- **Confidence at scale**: Resilient transport, smart retries, insightful logging, and observability hooks built in.
- **Ecosystem-first**: Rails, Hanami, Sidekiq, and data pipelines should feel native when powered by EasyElastic.

---

## 0–3 Month Experiments (Foundational polish)

1. **Transport revamp**
   - Pluggable adapters (Faraday, Async, HTTP.rb) with retry, backoff, timeout budgets.
   - First-class instrumentation hooks (ActiveSupport::Notifications, OpenTelemetry).
2. **Search UX boosters**
   - Pagination helpers (`page`, `per`, `scroll`) that mirror popular ORMs.
   - Query builder snippets for top Elasticsearch recipes (autocomplete, fuzzy, vector search).
3. **Developer experience**
   - Inline YARD docs for the DSL and response helpers.
   - Interactive `bin/console` playground seeded with fixtures, plus IRB snippets in the README.

---

## 3–6 Month Initiatives (Platform features)

1. **Bulk & ingest excellence**
   - Smart batching with back-pressure awareness.
   - Automatic retry of partial failures with exponential backoff.
   - Optional telemetry on throughput/error rates.
2. **Index lifecycle tooling**
   - Schema migration helpers + diffs.
   - Snapshot orchestration + restore CLI.
3. **Rails / ActiveRecord bridge**
   - Railtie for config, log tagging, and rake tasks.
   - Simple mapper for syncing ActiveRecord models to Elasticsearch with callbacks.

---

## Stretch Bets (6–12 months)

- **Vector & hybrid search**: Native builders for kNN, ANN, and hybrid scoring (BM25 + vectors).
- **Query insights**: Profiling utilities to surface slow clauses, highlight cardinality pains, and recommend index tweaks.
- **Hosted console**: Lightweight web UI bundled via Rack to visualize indices, mappings, and search traces.
- **Graph & ML tie-ins**: Bridges to Elasticsearch ML, pipeline aggregations, and Graph exploration.

---

## Ecosystem & Community

- **CLI tooling**: `easy_elastic` command for scaffolding indices, running smoke checks, and tailing logs.
- **Starter kits**: Templates for Rails, Hanami, and dry-rb projects that wire EasyElastic end-to-end.
- **Content pipeline**: Recipe-style docs ("build autocomplete", "semantic search", "geo heatmap") with runnable examples.
- **Community office hours**: Monthly call or Discord session to triage feature requests and share adoption stories.

---

## KPIs to Watch

1. **Time-to-first-query**: How quickly can someone go from bundle install to a useful search result?
2. **Error clarity**: Percentage of issues resolved via actionable error messages vs. repo issues.
3. **Example fidelity**: Ensure every README/example snippet is exercised by CI or an integration test.
4. **Adoption signals**: Gem downloads, star growth, and number of production teams sharing feedback.

If you have a bold idea that doesn't fit neatly above, open an issue and tag it `idea`. This document should evolve frequently—treat it as living strategy notes rather than a contract.
