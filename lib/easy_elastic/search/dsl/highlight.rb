module EasyElastic
  module Search
    module DSL
      class Highlight
        def initialize
          @highlight = { fields: {} }
        end

        def field(name, opts = {})
          @highlight[:fields][name] = opts
          self
        end

        def pre_tags(tags)
          @highlight[:pre_tags] = Array(tags)
          self
        end

        def post_tags(tags)
          @highlight[:post_tags] = Array(tags)
          self
        end

        def encoder(value)
          @highlight[:encoder] = value
          self
        end

        def tagging_schema(value)
          @highlight[:tagging_schema] = value
          self
        end

        def fragment_size(size)
          @highlight[:fragment_size] = size
          self
        end

        def number_of_fragments(count)
          @highlight[:number_of_fragments] = count
          self
        end

        def to_hash
          @highlight
        end
      end
    end
  end
end
