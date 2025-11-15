require 'faraday'
require 'multi_json'
require 'logger'

module EasyElastic
  class Client
    attr_reader :config, :logger

    def initialize(config = nil)
      @config = config || EasyElastic.configuration || Configuration.new
      setup_logger if @config.log
    end

    def index(index_name)
      Index.new(self, index_name)
    end

    def indices
      perform_request(:get, "_cat/indices?format=json")
    end

    def health
      perform_request(:get, "_cluster/health")
    end

    def create_index(index_name, body = {})
      perform_request(:put, index_name, body)
    end

    def delete_index(index_name)
      perform_request(:delete, index_name)
    end

    def search(index_name, query = {})
      path = "#{index_name}/_search"
      response = perform_request(:post, path, query)
      Response.new(response)
    end

    def bulk(operations)
      lines = operations.map do |op|
        op.is_a?(String) ? op.strip : MultiJson.dump(op)
      end
      body = lines.join("\n") + "\n"
      perform_request(:post, "_bulk", body, {"Content-Type" => "application/x-ndjson"})
    end

    def perform_request(method, path, body = nil, headers = {})
      url = build_url(path)
      headers = default_headers.merge(headers)

      log_request(method, url, body, headers) if @config.log

      begin
  payload = serialize_body(body, headers)
  response = connection.run_request(method, url, payload, headers)
        log_response(response) if @config.log

        if response.status >= 400
          handle_error(response)
        else
          parse_response(response)
        end
      rescue Faraday::Error => e
        raise Errors::TransportError.new(e.message)
      end
    end

    private

    def connection
      @connection ||= Faraday.new do |faraday|
        faraday.options.timeout = @config.request_timeout

        # Применяем transport_options если они указаны
        @config.transport_options.each do |key, value|
          faraday.options[key] = value
        end

        # Аутентификация
        if @config.username && @config.password
          faraday.request :authorization, :basic, @config.username, @config.password
        elsif @config.api_key
          faraday.request :authorization, 'ApiKey', @config.api_key
        end

        faraday.adapter Faraday.default_adapter
      end
    end

    def build_url(path)
      host = @config.hosts.first # В простой реализации используем первый хост
      "#{host}/#{path.gsub(/^\//, '')}"
    end

    def default_headers
      {
        "Content-Type" => "application/json",
        "Accept" => "application/json",
        "User-Agent" => "EasyElastic/#{EasyElastic::VERSION} (Ruby #{RUBY_VERSION})"
      }
    end

    def setup_logger
      @logger = Logger.new(STDOUT)
      @logger.level = @config.trace ? Logger::DEBUG : Logger::INFO
    end

    def log_request(method, url, body, headers)
      @logger.info("=> #{method.upcase} #{url}")
      @logger.debug("=> HEADERS: #{headers.inspect}") if @config.trace
      @logger.debug("=> BODY: #{body.inspect}") if @config.trace && body
    end

    def log_response(response)
      @logger.info("<= #{response.status}")
      @logger.debug("<= HEADERS: #{response.headers.inspect}") if @config.trace
      @logger.debug("<= BODY: #{response.body}") if @config.trace
    end

    def parse_response(response)
      return {} if response.body.nil? || response.body.empty?

      begin
        MultiJson.load(response.body)
      rescue MultiJson::ParseError => e
        raise Errors::ParserError.new(e.message, response.body)
      end
    end

    def handle_error(response)
      error = parse_response(response) rescue {}

      error_type = error.dig('error', 'type') || 'unknown'
      error_reason = error.dig('error', 'reason') || response.body || 'Unknown error'

      case response.status
      when 400..499
        raise Errors::ClientError.new(error_reason, response.status, error)
      when 500..599
        raise Errors::ServerError.new(error_reason, response.status, error)
      else
        raise Errors::ResponseError.new(error_reason, response.status, error)
      end
    end

    def serialize_body(body, headers)
      return nil if body.nil?
      return body if body.is_a?(String)

      MultiJson.dump(body)
    end
  end
end
