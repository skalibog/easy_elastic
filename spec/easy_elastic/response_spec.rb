# frozen_string_literal: true

require 'spec_helper'

RSpec.describe EasyElastic::Response do
  let(:raw) do
    {
      'aggregations' => {
        'avg_price' => { 'value' => 42.5 },
        'price_ranges' => {
          'buckets' => [
            { 'key' => 'cheap', 'doc_count' => 2 }
          ]
        }
      },
      'hits' => {
        'hits' => [
          { '_id' => '1', '_source' => { 'title' => 'Phone' } }
        ]
      }
    }
  end

  subject(:response) { described_class.new(raw) }

  it 'exposes documents helper' do
    expect(response.documents.first['title']).to eq('Phone')
  end

  it 'allows hash or method access for aggregations' do
    expect(response.aggs['avg_price']['value']).to eq(42.5)
    expect(response.aggs.avg_price.value).to eq(42.5)
    expect(response.aggs.price_ranges.buckets.first['doc_count']).to eq(2)
  end
end
