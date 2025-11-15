module EasyElastic
  class QueryBuilder
    def initialize(index)
      @index = index
      @query = {}
      @size = nil
      @from = nil
      @sort = nil
      @source = nil
      @aggs = nil
    end

    def match(field, value, options = {})
      add_query(:match, field, value, options)
    end

    def match_phrase(field, value, options = {})
      add_query(:match_phrase, field, value, options)
    end

    def term(field, value, options = {})
      add_query(:term, field, value, options)
    end

    def terms(field, values, options = {})
      add_query(:terms, field, values, options)
    end

    def range(field, options = {})
      if !@query[:query]
        @query[:query] = {range: {}}
      elsif !@query[:query][:range]
        @query[:query][:range] = {}
      end

      @query[:query][:range][field] = options
      self
    end

    def exists(field)
      add_query(:exists, :field, field)
    end

    def bool
      @current_bool = {must: [], must_not: [], should: [], filter: []}
      @query[:query] = {bool: @current_bool}
      self
    end

    def must(&block)
      bool unless @current_bool
      with_bool_context(:must, &block)
      self
    end

    def must_not(&block)
      bool unless @current_bool
      with_bool_context(:must_not, &block)
      self
    end

    def should(&block)
      bool unless @current_bool
      with_bool_context(:should, &block)
      self
    end

    def filter(&block)
      bool unless @current_bool
      with_bool_context(:filter, &block)
      self
    end

    def size(size)
      @size = size
      self
    end

    def from(from)
      @from = from
      self
    end

    def sort(*args)
      @sort ||= []
      args.each do |arg|
        @sort << arg
      end
      self
    end

    def source(fields)
      @source = fields
      self
    end

    def aggregation(name, options)
      @aggs ||= {}
      @aggs[name] = options
      self
    end
    alias_method :aggs, :aggregation

    def build
      query = @query.dup
      query[:size] = @size if @size
      query[:from] = @from if @from
      query[:sort] = @sort if @sort
      query[:_source] = @source if @source
      query[:aggs] = @aggs if @aggs
      query
    end

    def execute
      @index.search(build)
    end

    private

    def add_query(query_type, field, value, options = {})
      payload = build_query_value(query_type, value, options)

      if @current_bool && @query_context
        @current_bool[@query_context] << {query_type => {field => payload}}
      else
        @query[:query] ||= {}
        @query[:query][query_type] ||= {}
        @query[:query][query_type][field] = payload
      end

      self
    end

    def with_bool_context(context, &block)
      previous_context = @query_context
      @query_context = context
      instance_eval(&block) if block_given?
    ensure
      @query_context = previous_context
    end

    def build_query_value(query_type, value, options)
      return value if options.nil? || options.empty?

      payload = options.dup
      unless payload.key?(:value) || payload.key?(:values) || payload.key?(:query)
        payload[query_value_key(query_type)] = value
      end
      payload
    end

    def query_value_key(query_type)
      case query_type
      when :match, :match_phrase, :match_phrase_prefix, :multi_match, :query_string, :simple_query_string
        :query
      when :terms
        :values
      else
        :value
      end
    end
  end
end
