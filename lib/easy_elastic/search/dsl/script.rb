module EasyElastic
  module Search
    module DSL
      class Script
        def initialize
          @script = {}
        end

        def lang(value)
          @script[:lang] = value
          self
        end

        def source(value)
          @script[:source] = value
          self
        end

        def params(values)
          @script[:params] = values
          self
        end

        def to_hash
          @script
        end
      end
    end
  end
end
