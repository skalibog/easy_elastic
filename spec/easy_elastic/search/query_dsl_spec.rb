# frozen_string_literal: true

require 'spec_helper'

RSpec.describe EasyElastic::Search::QueryDSL do
  subject(:dsl) { described_class.new }

  it 'builds a bool query with aggregations and highlights' do
    dsl.query do
      bool do
        must { match :title, 'phone' }
        filter { range :price, gte: 100, lte: 1000 }
      end
    end

    dsl.highlight do
      pre_tags '<mark>'
      post_tags '</mark>'
      field :title
    end

    dsl.aggregation :avg_price do
      avg :price
    end

    payload = dsl.to_hash

    expect(payload.dig(:query, :bool, :must).first[:match]).to eq(title: 'phone')
    expect(payload.dig(:query, :bool, :filter).first[:range]).to eq(price: { gte: 100, lte: 1000 })
    expect(payload[:highlight][:fields].key?(:title)).to be(true)
    expect(payload.dig(:aggs, :avg_price, :avg)).to eq(field: :price)
  end
end
