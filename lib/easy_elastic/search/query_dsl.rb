require 'multi_json'
require 'easy_elastic/search/dsl/aggregation'
require 'easy_elastic/search/dsl/highlight'
require 'easy_elastic/search/dsl/source'
require 'easy_elastic/search/dsl/script_fields'

module EasyElastic
  module Search
    class QueryDSL
      attr_reader :query_body

      def initialize
        @query_body = {}
        @context_stack = []
        @current_context = @query_body
      end

      # Core query structure -------------------------------------------------
      def query(&block)
        with_context(:query) do
          instance_eval(&block) if block_given?
        end
        self
      end

      def bool(&block)
        create_context(:bool, { must: [], must_not: [], should: [], filter: [] }) do
          instance_eval(&block) if block_given?
        end
        self
      end

      def must(&block)
        with_array_context(:must, &block)
        self
      end

      def must_not(&block)
        with_array_context(:must_not, &block)
        self
      end

      def should(&block)
        with_array_context(:should, &block)
        self
      end

      def filter(&block)
        with_array_context(:filter, &block)
        self
      end

      # Query clauses --------------------------------------------------------
      def match(field, value, opts = {})
        add_leaf_query(:match, field, value, opts)
      end

      def match_phrase(field, value, opts = {})
        add_leaf_query(:match_phrase, field, value, opts)
      end

      def match_phrase_prefix(field, value, opts = {})
        add_leaf_query(:match_phrase_prefix, field, value, opts)
      end

      def multi_match(query, opts = {})
        add_query(:multi_match, { query: query }.merge(opts))
      end

      def match_all(opts = {})
        add_query(:match_all, opts)
      end

      def term(field, value, opts = {})
        add_leaf_query(:term, field, value, opts)
      end

      def terms(field, values, _opts = {})
        add_query(:terms, { field => Array(values) })
      end

      def range(field, opts = {})
        add_query(:range, { field => opts })
      end

      def exists(field)
        add_query(:exists, { field: field })
      end

      def prefix(field, value, opts = {})
        add_leaf_query(:prefix, field, value, opts)
      end

      def wildcard(field, value, opts = {})
        add_leaf_query(:wildcard, field, value, opts)
      end

      def regexp(field, value, opts = {})
        add_leaf_query(:regexp, field, value, opts)
      end

      def fuzzy(field, value, opts = {})
        add_leaf_query(:fuzzy, field, value, opts)
      end

      def ids(values)
        add_query(:ids, { values: Array(values) })
      end

      def nested(path, &block)
        nested_query = QueryDSL.new
        nested_query.query(&block) if block_given?
        add_query(:nested, { path: path, query: nested_query.query_body[:query] })
      end

      def function_score(options = {}, &block)
        create_context(:function_score, options.dup) do
          instance_eval(&block) if block_given?
        end
        self
      end

      def functions(values)
        ensure_current_context_is_hash
        @current_context[:functions] = values
        self
      end

      def score_mode(mode)
        ensure_current_context_is_hash
        @current_context[:score_mode] = mode
        self
      end

      def boost_mode(mode)
        ensure_current_context_is_hash
        @current_context[:boost_mode] = mode
        self
      end

      # Request-level options -----------------------------------------------
      def sort(field = nil, order = nil, mode = nil)
        @query_body[:sort] ||= []

        if field.is_a?(Hash)
          @query_body[:sort] << field
        elsif field && order
          sort_hash = { field => { order: order } }
          sort_hash[field][:mode] = mode if mode
          @query_body[:sort] << sort_hash
        end

        self
      end

      def aggregation(name, &block)
        @query_body[:aggs] ||= {}
  agg = DSL::Aggregation.new
        agg.instance_eval(&block) if block_given?
        @query_body[:aggs][name] = agg.to_hash
        self
      end
      alias_method :aggs, :aggregation

      def source(fields = nil, &block)
        if block_given?
          source_dsl = DSL::Source.new
          source_dsl.instance_eval(&block)
          @query_body[:_source] = source_dsl.to_hash
        elsif fields.nil?
          @query_body[:_source] = false
        else
          @query_body[:_source] = fields
        end
        self
      end

      def size(value)
        @query_body[:size] = value
        self
      end

      def from(value)
        @query_body[:from] = value
        self
      end

      def page(page_number, per_page = 10)
        @query_body[:size] = per_page
        @query_body[:from] = (page_number.to_i - 1) * per_page
        self
      end

      def highlight(fields = nil, &block)
  highlighter = DSL::Highlight.new
        highlighter.instance_eval(&block) if block_given?
        @query_body[:highlight] = highlighter.to_hash

        if fields
          fields.each do |field|
            @query_body[:highlight][:fields] ||= {}
            @query_body[:highlight][:fields][field] ||= {}
          end
        end

        self
      end

      def script_fields(&block)
  script_fields_dsl = DSL::ScriptFields.new
        script_fields_dsl.instance_eval(&block) if block_given?
        @query_body[:script_fields] = script_fields_dsl.to_hash
        self
      end

      def search_template(id, params = {})
        @query_body[:template] = { id: id, params: params }
        self
      end

      # Geo helpers ----------------------------------------------------------
      def geo_distance(field, lat, lon, distance, opts = {})
        add_query(:geo_distance, { distance: distance, field => { lat: lat, lon: lon } }.merge(opts))
      end

      def geo_bounding_box(field, top_left, bottom_right, opts = {})
        add_query(:geo_bounding_box, { field => { top_left: top_left, bottom_right: bottom_right } }.merge(opts))
      end

      # Output ---------------------------------------------------------------
      def to_hash
        @query_body
      end

      def to_json(*)
        MultiJson.dump(@query_body)
      end

      private

      def add_leaf_query(type, field, value, opts = {})
        query = { type => {} }
        if opts.any?
          query[type][field] = opts.merge(query_value_key(type) => value)
        else
          query[type][field] = value
        end
        add_query_to_context(@current_context, query)
        self
      end

      def add_query(type, payload)
        add_query_to_context(@current_context, { type => payload })
        self
      end

      def add_query_to_context(context, query)
        if context.is_a?(Array)
          context << query
        else
          query.each do |key, value|
            if context[key].is_a?(Hash) && value.is_a?(Hash)
              context[key] = context[key].merge(value)
            else
              context[key] = value
            end
          end
        end
      end

      def with_context(key)
        ensure_current_context_is_hash
        @context_stack << @current_context
        @current_context[key] ||= {}
        @current_context = @current_context[key]
        yield if block_given?
      ensure
        @current_context = @context_stack.pop if @context_stack.any?
      end

      def with_array_context(key)
        ensure_current_context_is_hash
        @context_stack << @current_context
        @current_context[key] ||= []
        @current_context = @current_context[key]
        yield if block_given?
      ensure
        @current_context = @context_stack.pop if @context_stack.any?
      end

      def create_context(type, context_hash = {})
        @context_stack << @current_context
        if @current_context.is_a?(Array)
          node = { type => context_hash }
          @current_context << node
          @current_context = context_hash
        else
          @current_context[type] ||= context_hash
          @current_context = @current_context[type]
        end
        yield if block_given?
      ensure
        @current_context = @context_stack.pop if @context_stack.any?
      end

      def ensure_current_context_is_hash
        return if @current_context.is_a?(Hash)

        raise ArgumentError, 'Current context must be a Hash to add nested structures'
      end

      def query_value_key(type)
        case type
        when :terms
          :values
        when :multi_match, :match, :match_phrase, :match_phrase_prefix
          :query
        else
          :value
        end
      end
    end

  end
end
