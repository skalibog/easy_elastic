# frozen_string_literal: true

require 'spec_helper'

RSpec.describe EasyElastic::Client do
  describe '#search' do
    it 'issues a POST request and wraps the response' do
      stub_request(:post, 'http://localhost:9200/products/_search')
        .with(body: { query: { match_all: {} } }.to_json)
        .to_return(status: 200, body: {
          hits: {
            hits: [
              { '_id' => '1', '_source' => { 'title' => 'Phone' } }
            ]
          }
        }.to_json, headers: { 'Content-Type' => 'application/json' })

      response = EasyElastic.client.search('products', { query: { match_all: {} } })

      expect(response).to be_a(EasyElastic::Response)
      expect(response.documents.first['title']).to eq('Phone')
    end
  end

  describe '#bulk' do
    it 'sends NDJSON payload without double encoding' do
      body_lines = [
        { index: { _id: '1', _index: 'products' } }.to_json,
        { title: 'Phone' }.to_json,
        { delete: { _id: '2', _index: 'products' } }.to_json
      ]

      stub_request(:post, 'http://localhost:9200/_bulk')
        .with(headers: { 'Content-Type' => 'application/x-ndjson' })
        .with(body: body_lines.join("\n") + "\n")
        .to_return(status: 200, body: { took: 5, errors: false }.to_json,
                   headers: { 'Content-Type' => 'application/json' })

      EasyElastic.client.bulk([
        { index: { _id: '1', _index: 'products' } },
        { title: 'Phone' },
        { delete: { _id: '2', _index: 'products' } }
      ])
    end
  end
end
