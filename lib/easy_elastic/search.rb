module EasyElastic
  module Search
    class Executor
      attr_reader :client, :index_name

      def initialize(client, index_name)
        @client = client
        @index_name = index_name
      end

      def build(&block)
        dsl = EasyElastic::Search::QueryDSL.new
        dsl.instance_eval(&block) if block_given?
        dsl
      end

      def execute(query_or_dsl = nil, &block)
        query = if block_given?
                  build(&block).to_hash
                elsif query_or_dsl.is_a?(EasyElastic::Search::QueryDSL)
                  query_or_dsl.to_hash
                else
                  query_or_dsl || {}
                end

        client.search(index_name, query)
      end
    end
  end
end
