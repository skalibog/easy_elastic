module EasyElastic
  class Response
    attr_reader :raw

    def initialize(raw_response)
      @raw = raw_response
    end

    def total_hits
      @raw.dig('hits', 'total', 'value') ||
        @raw.dig('hits', 'total') || 0
    end

    def max_score
      @raw.dig('hits', 'max_score')
    end

    def hits
      @raw.dig('hits', 'hits') || []
    end

    def documents
      hits.map { |hit| hit['_source'] }
    end

    def ids
      hits.map { |hit| hit['_id'] }
    end

    def aggregations
      @aggregations ||= AggregationWrapper.new(@raw['aggregations'] || {})
    end
    alias_method :aggs, :aggregations

    def [](key)
      aggregations[key]
    end

    def took
      @raw['took']
    end

    def timed_out
      @raw['timed_out']
    end

    def shards
      @raw['_shards']
    end

    def scroll_id
      @raw['_scroll_id']
    end

    def to_h
      @raw
    end

    class AggregationWrapper
      def initialize(payload)
        @payload = payload || {}
      end

      def [](key)
        value = fetch_value(key)
        wrap(value)
      end

      def method_missing(name, *args, &block)
        return super unless key?(name)

        self[name]
      end

      def respond_to_missing?(name, include_private = false)
        key?(name) || super
      end

      def to_h
        @payload
      end

      private

      def key?(name)
        @payload.key?(name.to_s) || @payload.key?(name.to_sym)
      end

      def fetch_value(name)
        @payload[name.to_s] || @payload[name.to_sym]
      end

      def wrap(value)
        case value
        when Hash
          AggregationNode.new(value)
        when Array
          value.map { |item| item.is_a?(Hash) ? AggregationNode.new(item) : item }
        else
          value
        end
      end
    end

    class AggregationNode
      def initialize(payload)
        @payload = payload || {}
      end

      def [](key)
        value = fetch_value(key)
        wrap(value)
      end

      def method_missing(name, *args, &block)
        return super unless key?(name)

        self[name]
      end

      def respond_to_missing?(name, include_private = false)
        key?(name) || super
      end

      def to_h
        @payload
      end

      private

      def key?(name)
        @payload.key?(name.to_s) || @payload.key?(name.to_sym)
      end

      def fetch_value(name)
        @payload[name.to_s] || @payload[name.to_sym]
      end

      def wrap(value)
        case value
        when Hash
          AggregationNode.new(value)
        when Array
          value.map { |item| item.is_a?(Hash) ? AggregationNode.new(item) : item }
        else
          value
        end
      end
    end
  end
end
