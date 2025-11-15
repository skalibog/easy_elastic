# frozen_string_literal: true

require 'spec_helper'

RSpec.describe EasyElastic::Index do
  let(:client) { EasyElastic.client }
  let(:index)  { client.index('products') }

  describe '#search' do
    it 'builds a query using the block-based DSL' do
      stub_request(:post, 'http://localhost:9200/products/_search')
        .with do |request|
          body = MultiJson.load(request.body)
          expect(body.dig('query', 'bool', 'must').first['match']).to eq('title' => 'phone')
          expect(body['size']).to eq(5)
        end
        .to_return(status: 200, body: { hits: { hits: [] } }.to_json,
                   headers: { 'Content-Type' => 'application/json' })

      index.search do
        query do
          bool do
            must { match :title, 'phone' }
          end
        end
        size 5
      end
    end

    it 'returns the search executor when no args/block given' do
      search_service = index.search

      expect(search_service).to be_a(EasyElastic::Search::Executor)
    end
  end
end
