module EasyElastic
  module Search
    module DSL
      class Aggregation
        def initialize
          @agg = {}
        end

        def avg(field, opts = {})
          metric(:avg, field, opts)
        end

        def sum(field, opts = {})
          metric(:sum, field, opts)
        end

        def min(field, opts = {})
          metric(:min, field, opts)
        end

        def max(field, opts = {})
          metric(:max, field, opts)
        end

        def stats(field, opts = {})
          metric(:stats, field, opts)
        end

        def extended_stats(field, opts = {})
          metric(:extended_stats, field, opts)
        end

        def cardinality(field, opts = {})
          metric(:cardinality, field, opts)
        end

        def percentiles(field, percents = [1, 5, 25, 50, 75, 95, 99], opts = {})
          add_agg(:percentiles, { field: field, percents: percents }.merge(opts))
        end

        def value_count(field, opts = {})
          metric(:value_count, field, opts)
        end

        def terms(field, opts = {}, &block)
          add_bucket(:terms, field, opts, &block)
        end

        def range(field, ranges, opts = {}, &block)
          add_agg(:range, { field: field, ranges: ranges }.merge(opts), &block)
        end

        def date_range(field, ranges, opts = {}, &block)
          add_agg(:date_range, { field: field, ranges: ranges }.merge(opts), &block)
        end

        def histogram(field, interval, opts = {}, &block)
          add_agg(:histogram, { field: field, interval: interval }.merge(opts), &block)
        end

        def date_histogram(field, interval, opts = {}, &block)
          add_agg(:date_histogram, { field: field, calendar_interval: interval }.merge(opts), &block)
        end

        def filter(opts = {}, &block)
          filter_dsl = EasyElastic::Search::QueryDSL.new
          filter_dsl.query(&block) if block_given?
          add_agg(:filter, { filter: filter_dsl.query_body[:query] }.merge(opts))
        end

        def filters(filters_hash, opts = {})
          built_filters = filters_hash.each_with_object({}) do |(name, filter_block), memo|
            filter_dsl = EasyElastic::Search::QueryDSL.new
            filter_dsl.query(&filter_block)
            memo[name] = filter_dsl.query_body[:query]
          end
          add_agg(:filters, { filters: built_filters }.merge(opts))
        end

        def nested(path, opts = {}, &block)
          add_agg(:nested, { path: path }.merge(opts), &block)
        end

        def aggregation(name, &block)
          @agg[:aggs] ||= {}
          sub = Aggregation.new
          sub.instance_eval(&block) if block_given?
          @agg[:aggs][name] = sub.to_hash
          self
        end
        alias_method :aggs, :aggregation

        def to_hash
          @agg
        end

        private

        def metric(type, field, opts = {})
          add_agg(type, { field: field }.merge(opts))
        end

        def add_bucket(type, field, opts = {}, &block)
          add_agg(type, { field: field }.merge(opts), &block)
        end

        def add_agg(type, params = {}, &block)
          @agg[type] = params
          if block_given?
            sub = Aggregation.new
            sub.instance_eval(&block)
            @agg[:aggs] ||= {}
            @agg[:aggs].merge!(sub.to_hash)
          end
          self
        end
      end
    end
  end
end
