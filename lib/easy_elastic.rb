require 'easy_elastic/version'
require 'easy_elastic/client'
require 'easy_elastic/index'
require 'easy_elastic/query_builder'
require 'easy_elastic/response'
require 'easy_elastic/errors'
require 'easy_elastic/search/query_dsl'
require 'easy_elastic/search'
require 'easy_elastic/search_builder'

module EasyElastic
  class << self
    attr_accessor :configuration

    def configure
      self.configuration ||= Configuration.new
      yield(configuration) if block_given?
    end

    def client
      @client ||= Client.new(configuration)
    end

    def reset_client
      @client = nil
    end
  end

  class Configuration
    attr_accessor :hosts, :username, :password, :api_key, :retry_on_failure,
                  :request_timeout, :log, :trace, :transport_options

    def initialize
      @hosts = ['http://localhost:9200']
      @retry_on_failure = 3
      @request_timeout = 30
      @log = false
      @trace = false
      @transport_options = {}
    end
  end
end
