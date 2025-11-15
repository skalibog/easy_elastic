module EasyElastic
  module Search
    module DSL
      class Source
        def initialize
          @source = {}
        end

        def includes(fields)
          @source[:includes] = Array(fields)
          self
        end

        def excludes(fields)
          @source[:excludes] = Array(fields)
          self
        end

        def to_hash
          @source
        end
      end
    end
  end
end
