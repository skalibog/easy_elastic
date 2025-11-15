module EasyElastic
  module Errors
    class Error < StandardError
      attr_reader :status, :error_data

      def initialize(message, status = nil, error_data = nil)
        super(message)
        @status = status
        @error_data = error_data
      end
    end

    class TransportError < Error; end
    class ParserError < Error; end

    class ResponseError < Error; end
    class ClientError < ResponseError; end
    class ServerError < ResponseError; end
  end
end
