require 'time'
require 'easy_elastic'

# Configure the client once per application
EasyElastic.configure do |config|
  config.hosts = ["http://localhost:9200"]
  config.username = "elastic"
  config.password = "password"
  config.log = true
end

client = EasyElastic.client
products = client.index('products')

# Ensure the demo index exists
index_settings = {
  settings: { number_of_shards: 1, number_of_replicas: 0 },
  mappings: {
    properties: {
      title: { type: 'text', analyzer: 'english' },
      description: { type: 'text', analyzer: 'english' },
      created_at: { type: 'date' },
      price: { type: 'float' },
      active: { type: 'boolean' }
    }
  }
}

products.create(index_settings) unless products.exists?

# Seed a couple of documents
products.index_document('1', {
  title: 'Phone XYZ',
  description: 'Latest smartphone with advanced features',
  created_at: Time.now.iso8601,
  price: 999.99,
  active: true
})

bulk_operations = [
  { index: { _id: '2' } },
  { title: 'Laptop ABC', description: 'High-performance laptop for gaming', created_at: Time.now.iso8601, price: 89999.99, active: true },
  { index: { _id: '3' } },
  { title: 'Tablet GHI', description: 'Versatile tablet for work and play', created_at: Time.now.iso8601, price: 29999.99, active: true }
]

products.bulk(bulk_operations)
products.update_document('1', { price: 499.99 })

# ---------------------------------------------------------------------------
# Basic search with the new Query DSL
# ---------------------------------------------------------------------------
response = products.search do
  query do
    match :title, 'phone'
    range :price, gte: 100, lte: 1000
  end

  sort :created_at, :desc
  size 5
end

puts "Found #{response.total_hits} products"
response.documents.each do |doc|
  puts "- #{doc['title']} ($#{doc['price']})"
end

# ---------------------------------------------------------------------------
# Bool queries, filters, and highlight configuration
# ---------------------------------------------------------------------------
response = products.search do
  query do
    bool do
      must   { match :title, 'phone' }
      should { match :description, 'latest' }
      filter { term :active, true }
      filter { range :price, gte: 100, lte: 1000 }
      must_not { range :price, gt: 10_000 }
    end
  end

  highlight do
    pre_tags '<strong>'
    post_tags '</strong>'
    field :title
    field :description, fragment_size: 120
  end

  size 3
end

puts "\nHighlighted hits:"
response.hits.each do |hit|
  puts "ID=#{hit['_id']} score=#{hit['_score']}"
  puts "  Title highlight: #{hit.dig('highlight', 'title')&.join(' … ')}"
end

# ---------------------------------------------------------------------------
# Aggregations with nested buckets
# ---------------------------------------------------------------------------
response = products.search do
  query { match_all }

  aggregation :avg_price do
    avg :price
  end

  aggregation :price_ranges do
    range :price, [
      { to: 500 },
      { from: 500, to: 2_000 },
      { from: 2_000 }
    ]
    aggregation :top_titles do
      terms :title, size: 3
    end
  end

  size 0
end

puts "\nAverage price: #{response.aggs.avg_price.value.round(2)}"
response.aggs.price_ranges.buckets.each do |bucket|
  puts "Range #{bucket['key']}: #{bucket['doc_count']} docs"
end

# Cleanup
products.delete_document('3')
# products.delete