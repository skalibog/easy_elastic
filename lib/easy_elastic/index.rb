module EasyElastic
  class Index
    attr_reader :client, :name

    def initialize(client, name)
      @client = client
      @name = name
    end

    def exists?
      response = @client.perform_request(:head, @name)
      true
    rescue Errors::ClientError => e
      return false if e.status == 404
      raise e
    end

    def create(body = {})
      @client.create_index(@name, body)
    end

    def delete
      @client.delete_index(@name)
    end

    def refresh
      @client.perform_request(:post, "#{@name}/_refresh")
    end

    def search(query = nil, &block)
      search_service = Search::Executor.new(@client, @name)

      if block_given?
        return search_service.execute(nil, &block)
      elsif query.is_a?(EasyElastic::Search::QueryDSL)
        return search_service.execute(query)
      elsif query.nil?
        return search_service
      end

      @client.search(@name, query)
    end

    def get(id)
      @client.perform_request(:get, "#{@name}/_doc/#{id}")
    end

    def index_document(id, document, options = {})
      path = "#{@name}/_doc/#{id}"
      path += "?#{URI.encode_www_form(options)}" unless options.empty?
      @client.perform_request(:put, path, document)
    end

    def update_document(id, document, options = {})
      path = "#{@name}/_update/#{id}"
      path += "?#{URI.encode_www_form(options)}" unless options.empty?
      @client.perform_request(:post, path, {doc: document})
    end

    def delete_document(id, options = {})
      path = "#{@name}/_doc/#{id}"
      path += "?#{URI.encode_www_form(options)}" unless options.empty?
      @client.perform_request(:delete, path)
    end

    def bulk(operations)
      formatted_operations = operations.map do |op|
        next op unless op.is_a?(Hash)

        action = op.keys.first
        payload = op[action]

        next op unless payload.is_a?(Hash)

        metadata = payload.dup
        metadata[:_index] ||= @name

        { action => metadata }
      end

      @client.bulk(formatted_operations)
    end

    def query
      QueryBuilder.new(self)
    end

    # Расширенный билдер для поисковых запросов
    def search_builder
      SearchBuilder.new(self)
    end

    # Алиас для удобства использования
    def advanced_search
      search_builder
    end
  end
end
