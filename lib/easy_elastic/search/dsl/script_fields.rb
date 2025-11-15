require 'easy_elastic/search/dsl/script'

module EasyElastic
  module Search
    module DSL
      class ScriptFields
        def initialize
          @script_fields = {}
        end

        def field(name, &block)
          script = Script.new
          script.instance_eval(&block) if block_given?
          @script_fields[name] = { script: script.to_hash }
          self
        end

        def to_hash
          @script_fields
        end
      end
    end
  end
end
