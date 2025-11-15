require 'easy_elastic'

EasyElastic.configure do |config|
  config.hosts = ["http://localhost:9200"]
  config.log = true
end

client = EasyElastic.client
products = client.index('products')

puts "\n=== Complex bool + function score ==="
response = products.search do
  query do
    function_score boost_mode: 'multiply', score_mode: 'sum' do
      query do
        bool do
          must   { match :title, 'смартфон' }
          filter { range :price, gte: 10_000, lte: 50_000 }
        end
      end

      functions [
        {
          exp: {
            created_at: {
              scale: '30d',
              offset: '7d',
              decay: 0.5
            }
          },
          weight: 2
        }
      ]
    end
  end

  sort :price, :asc
  size 5
end

puts "Docs boosted by freshness: #{response.total_hits}"

puts "\n=== Highlight + source shaping ==="
response = products.search do
  query { match :description, 'камера' }

  highlight do
    pre_tags '<mark>'
    post_tags '</mark>'
    field :title
    field :description, fragment_size: 80
  end

  source do
    includes %w[title description price]
    excludes %w[debug_*]
  end

  size 3
end

response.hits.each do |hit|
  puts "ID=#{hit['_id']} -> #{hit.dig('highlight', 'description')&.join(' … ')}"
end

puts "\n=== Analytics with nested aggregations ==="
response = products.search do
  query { match_all }

  aggregation :brands do
    terms :brand, size: 5 do
      aggregation :avg_price do
        avg :price
      end
    end
  end

  aggregation :price_tiers do
    range :price, [
      { to: 20_000, key: 'budget' },
      { from: 20_000, to: 60_000, key: 'mid' },
      { from: 60_000, key: 'pro' }
    ]
  end

  size 0
end

response.aggs.brands.buckets.each do |bucket|
  puts "#{bucket['key']}: #{bucket['doc_count']} items, avg=#{bucket.dig('avg_price', 'value')}
"
end

puts "\n=== Geo distance filtering ==="
response = products.search do
  query do
    bool do
      must { match :category, 'магазин электроники' }
      filter do
        geo_distance :location, 55.7522, 37.6156, '10km'
      end
    end
  end

  sort do
    { _geo_distance: {
        location: { lat: 55.7522, lon: 37.6156 },
        order: 'asc',
        unit: 'km'
      } }
  end

  size 10
end

puts "Магазинов рядом: #{response.total_hits}"

puts "\nAdvanced demo complete"
