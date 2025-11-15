module EasyElastic
  class SearchBuilder
    attr_reader :index, :query_builder

    def initialize(index)
      @index = index
      @query_builder = QueryBuilder.new(index)
      @request_options = {}
    end

    # Делегирование основных методов запроса QueryBuilder
    def query
      @query_builder
    end

    # Подсветка результатов
    def highlight(*fields, options: {})
      @highlight ||= {}

      fields.each do |field|
        @highlight[field.to_s] = options
      end

      self
    end

    # Поиск с подсказками (suggest)
    def suggest(name, options = {})
      @suggest ||= {}
      @suggest[name] = options
      self
    end

    # Поиск по скриптам
    def script_query(script, options = {})
      query.bool unless query.instance_variable_get(:@current_bool)
      query_context = query.instance_variable_get(:@query_context) || :must

      bool_context = query.instance_variable_get(:@current_bool)
      bool_context[query_context] << { script: { script: script }.merge(options) }

      self
    end

    # Опции для скролла (пагинация больших результатов)
    def scroll(time = '1m')
      @request_options['scroll'] = time
      self
    end

    # Поиск по геоданным
    def geo_distance(field, lat, lon, distance, options = {})
      query.bool unless query.instance_variable_get(:@current_bool)
      query_context = query.instance_variable_get(:@query_context) || :filter

      bool_context = query.instance_variable_get(:@current_bool)
      bool_context[query_context] << {
        geo_distance: {
          distance: distance,
          field => { lat: lat, lon: lon }
        }.merge(options)
      }

      self
    end

    # Поиск с использованием нечёткого сравнения (fuzzy)
    def fuzzy(field, value, options = {})
      query.bool unless query.instance_variable_get(:@current_bool)
      query_context = query.instance_variable_get(:@query_context) || :must

      bool_context = query.instance_variable_get(:@current_bool)
      bool_context[query_context] << {
        fuzzy: {
          field => { value: value }.merge(options)
        }
      }

      self
    end

    # Prefixed search
    def prefix(field, value, options = {})
      query.bool unless query.instance_variable_get(:@current_bool)
      query_context = query.instance_variable_get(:@query_context) || :must

      bool_context = query.instance_variable_get(:@current_bool)
      bool_context[query_context] << {
        prefix: {
          field => { value: value }.merge(options)
        }
      }

      self
    end

    # Wildcard search
    def wildcard(field, value, options = {})
      query.bool unless query.instance_variable_get(:@current_bool)
      query_context = query.instance_variable_get(:@query_context) || :must

      bool_context = query.instance_variable_get(:@current_bool)
      bool_context[query_context] << {
        wildcard: {
          field => { value: value }.merge(options)
        }
      }

      self
    end

    # Траекторный поиск (track_total_hits)
    def track_total_hits(value = true)
      @track_total_hits = value
      self
    end

    # Collapse results by field
    def collapse(field, options = {})
      @collapse = { field: field }.merge(options)
      self
    end

    # Выполнение поискового запроса
    def execute
      search_body = query.build

      # Добавляем дополнительные опции поиска
      search_body[:highlight] = @highlight if @highlight
      search_body[:suggest] = @suggest if @suggest
      search_body[:track_total_hits] = @track_total_hits unless @track_total_hits.nil?
      search_body[:collapse] = @collapse if @collapse

      # Выполняем запрос к Elasticsearch
      response = if @request_options.empty?
                   @index.search(search_body)
                 else
                   path = "#{@index.name}/_search"
                   path += "?#{URI.encode_www_form(@request_options)}" unless @request_options.empty?

                   response_data = @index.client.perform_request(:post, path, search_body)
                   Response.new(response_data)
                 end

      response
    end
  end
end
