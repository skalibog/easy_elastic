# frozen_string_literal: true

if ENV.fetch('SIMPLECOV') { '1' } != '0'
  require 'simplecov'
  SimpleCov.start do
    enable_coverage :branch
    add_filter '/spec/'
  end
end

require 'bundler/setup'
require 'webmock/rspec'
require 'easy_elastic'

WebMock.disable_net_connect!(allow_localhost: true)

RSpec.configure do |config|
  config.expect_with :rspec do |c|
    c.syntax = :expect
  end

  config.before do
    EasyElastic.reset_client
    EasyElastic.configure do |c|
      c.hosts = ['http://localhost:9200']
      c.username = nil
      c.password = nil
      c.log = false
      c.trace = false
    end
  end
end
