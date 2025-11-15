Мне не нравятся адаптеры elasticsearch написанные на руби. Все неудобно. Давай напишем свой гем, чтобы было удобно всем и для всех.
Давайте напишем Ruby гем для работы с Elasticsearch, который будет удобным и понятным. Для начала я создам скелет гема с основной функциональностью.

# easy_elastic.gemspec

Gem::Specification.new do |spec|
spec.name          = "easy_elastic"
spec.version       = "0.1.0"
spec.authors       = ["Your Name"]
spec.email         = ["your.email@example.com"]
spec.summary       = "Удобный адаптер для работы с Elasticsearch"
spec.description   = "Ruby гем, упрощающий взаимодействие с Elasticsearch API"
spec.homepage      = "https://github.com/yourusername/easy_elastic"
spec.license       = "MIT"

spec.files         = Dir.glob("{bin,lib}/**/*") + %w(LICENSE README.md)
spec.require_paths = ["lib"]

spec.add_dependency "faraday", "~> 2.0"
spec.add_dependency "multi_json", "~> 1.15"

spec.add_development_dependency "rspec", "~> 3.10"
spec.add_development_dependency "webmock", "~> 3.14"
spec.add_development_dependency "rake", "~> 13.0"
end

# lib/easy_elastic.rb
require "easy_elastic/version"
require "easy_elastic/client"
require "easy_elastic/index"
require "easy_elastic/query_builder"
require "easy_elastic/response"
require "easy_elastic/errors"

module EasyElastic
class << self
attr_accessor :configuration

    def configure
      self.configuration ||= Configuration.new
      yield(configuration) if block_given?
    end
    
    def client
      @client ||= Client.new(configuration)
    end
    
    def reset_client
      @client = nil
    end
end

class Configuration
attr_accessor :hosts, :username, :password, :api_key, :retry_on_failure,
:request_timeout, :log, :trace, :transport_options

    def initialize
      @hosts = ["http://localhost:9200"]
      @retry_on_failure = 3
      @request_timeout = 30
      @log = false
      @trace = false
      @transport_options = {}
    end
end
end

# lib/easy_elastic/version.rb
module EasyElastic
VERSION = "0.1.0"
end

# lib/easy_elastic/client.rb
require "faraday"
require "multi_json"
require "logger"

module EasyElastic
class Client
attr_reader :config, :logger

    def initialize(config = nil)
      @config = config || EasyElastic.configuration || Configuration.new
      setup_logger if @config.log
    end
    
    def index(index_name)
      Index.new(self, index_name)
    end
    
    def indices
      perform_request(:get, "_cat/indices?format=json")
    end
    
    def health
      perform_request(:get, "_cluster/health")
    end
    
    def create_index(index_name, body = {})
      perform_request(:put, index_name, body)
    end
    
    def delete_index(index_name)
      perform_request(:delete, index_name)
    end
    
    def search(index_name, query = {})
      path = "#{index_name}/_search"
      response = perform_request(:post, path, query)
      Response.new(response)
    end
    
    def bulk(operations)
      body = operations.map { |op| MultiJson.dump(op) }.join("\n") + "\n"
      perform_request(:post, "_bulk", body, {"Content-Type" => "application/x-ndjson"})
    end
    
    def perform_request(method, path, body = nil, headers = {})
      url = build_url(path)
      headers = default_headers.merge(headers)
      
      log_request(method, url, body, headers) if @config.log
      
      begin
        response = connection.run_request(method, url, body.nil? ? nil : MultiJson.dump(body), headers)
        log_response(response) if @config.log
        
        if response.status >= 400
          handle_error(response)
        else
          parse_response(response)
        end
      rescue Faraday::Error => e
        raise Errors::TransportError.new(e.message)
      end
    end
    
    private
    
    def connection
      @connection ||= Faraday.new do |faraday|
        faraday.options.timeout = @config.request_timeout
        
        # Применяем transport_options если они указаны
        @config.transport_options.each do |key, value|
          faraday.options[key] = value
        end
        
        # Аутентификация
        if @config.username && @config.password
          faraday.request :authorization, :basic, @config.username, @config.password
        elsif @config.api_key
          faraday.request :authorization, 'ApiKey', @config.api_key
        end
        
        faraday.adapter Faraday.default_adapter
      end
    end
    
    def build_url(path)
      host = @config.hosts.first # В простой реализации используем первый хост
      "#{host}/#{path.gsub(/^\//, '')}"
    end
    
    def default_headers
      {
        "Content-Type" => "application/json",
        "Accept" => "application/json",
        "User-Agent" => "EasyElastic/#{VERSION} (Ruby #{RUBY_VERSION})"
      }
    end
    
    def setup_logger
      @logger = Logger.new(STDOUT)
      @logger.level = @config.trace ? Logger::DEBUG : Logger::INFO
    end
    
    def log_request(method, url, body, headers)
      @logger.info("=> #{method.upcase} #{url}")
      @logger.debug("=> HEADERS: #{headers.inspect}") if @config.trace
      @logger.debug("=> BODY: #{body.inspect}") if @config.trace && body
    end
    
    def log_response(response)
      @logger.info("<= #{response.status}")
      @logger.debug("<= HEADERS: #{response.headers.inspect}") if @config.trace
      @logger.debug("<= BODY: #{response.body}") if @config.trace
    end
    
    def parse_response(response)
      return {} if response.body.nil? || response.body.empty?
      
      begin
        MultiJson.load(response.body)
      rescue MultiJson::ParseError => e
        raise Errors::ParserError.new(e.message, response.body)
      end
    end
    
    def handle_error(response)
      error = parse_response(response) rescue {}
      
      error_type = error.dig('error', 'type') || 'unknown'
      error_reason = error.dig('error', 'reason') || response.body || 'Unknown error'
      
      case response.status
      when 400..499
        raise Errors::ClientError.new(error_reason, response.status, error)
      when 500..599
        raise Errors::ServerError.new(error_reason, response.status, error)
      else
        raise Errors::ResponseError.new(error_reason, response.status, error)
      end
    end
end
end

# lib/easy_elastic/index.rb
module EasyElastic
class Index
attr_reader :client, :name

    def initialize(client, name)
      @client = client
      @name = name
    end
    
    def exists?
      response = @client.perform_request(:head, @name)
      true
    rescue Errors::ClientError => e
      return false if e.status == 404
      raise e
    end
    
    def create(body = {})
      @client.create_index(@name, body)
    end
    
    def delete
      @client.delete_index(@name)
    end
    
    def refresh
      @client.perform_request(:post, "#{@name}/_refresh")
    end
    
    def search(query = {})
      @client.search(@name, query)
    end
    
    def get(id)
      @client.perform_request(:get, "#{@name}/_doc/#{id}")
    end
    
    def index_document(id, document, options = {})
      path = "#{@name}/_doc/#{id}"
      path += "?#{URI.encode_www_form(options)}" unless options.empty?
      @client.perform_request(:put, path, document)
    end
    
    def update_document(id, document, options = {})
      path = "#{@name}/_update/#{id}"
      path += "?#{URI.encode_www_form(options)}" unless options.empty?
      @client.perform_request(:post, path, {doc: document})
    end
    
    def delete_document(id, options = {})
      path = "#{@name}/_doc/#{id}"
      path += "?#{URI.encode_www_form(options)}" unless options.empty?
      @client.perform_request(:delete, path)
    end
    
    def bulk(operations)
      # Преобразуем операции к формату для bulk API
      formatted_operations = operations.map do |op|
        action_and_metadata = op.keys.first
        document = op.values.first
        
        # Добавляем _index к метаданным, если ещё не указан
        metadata = action_and_metadata.values.first
        metadata[:_index] = @name unless metadata.key?(:_index)
        
        [
          {action_and_metadata.keys.first => metadata},
          document
        ]
      end.flatten
      
      @client.bulk(formatted_operations)
    end
    
    def query
      QueryBuilder.new(self)
    end
end
end

# lib/easy_elastic/query_builder.rb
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
      instance_eval(&block)
      @query_context = :must
      self
    end
    
    def must_not(&block)
      bool unless @current_bool
      instance_eval(&block)
      @query_context = :must_not
      self
    end
    
    def should(&block)
      bool unless @current_bool
      instance_eval(&block)
      @query_context = :should
      self
    end
    
    def filter(&block)
      bool unless @current_bool
      instance_eval(&block)
      @query_context = :filter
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
      if @current_bool && @query_context
        query_body = {query_type => {field => value}}
        query_body[query_type][field] = options.merge({field => value}) if options.any?
        @current_bool[@query_context] << query_body
      else
        if !@query[:query]
          @query[:query] = {query_type => {}}
        elsif !@query[:query][query_type]
          @query[:query][query_type] = {}
        end
        
        if options.any?
          @query[:query][query_type][field] = options.merge({field => value})
        else
          @query[:query][query_type][field] = value
        end
      end
      
      self
    end
end
end

# lib/easy_elastic/response.rb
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
      @raw['aggregations'] || {}
    end
    alias_method :aggs, :aggregations
    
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
end
end

# lib/easy_elastic/errors.rb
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

require 'easy_elastic'

# Настройка клиента
EasyElastic.configure do |config|
config.hosts = ["http://localhost:9200"]
config.username = "elastic" # опционально
config.password = "password" # опционально
config.log = true # включить логирование
end

# Получение клиента
client = EasyElastic.client

# Проверка здоровья кластера
health = client.health
puts "Статус кластера: #{health['status']}"

# Создание индекса с настройками и маппингом
index_settings = {
settings: {
number_of_shards: 1,
number_of_replicas: 0
},
mappings: {
properties: {
title: { type: 'text', analyzer: 'russian' },
description: { type: 'text', analyzer: 'russian' },
created_at: { type: 'date' },
price: { type: 'float' },
active: { type: 'boolean' }
}
}
}

products = client.index('products')
products.create(index_settings) unless products.exists?

# Индексация документов
product1 = {
title: 'Смартфон XYZ',
description: 'Новейший смартфон с большим экраном',
created_at: Time.now.iso8601,
price: 42999.99,
active: true
}

products.index_document('1', product1)

# Массовая индексация с Bulk API
bulk_operations = [
{ index: { _id: '2' } },
{ title: 'Ноутбук ABC', description: 'Мощный ноутбук для работы', created_at: Time.now.iso8601, price: 89999.0, active: true },
{ index: { _id: '3' } },
{ title: 'Планшет 123', description: 'Компактный планшет для развлечений', created_at: Time.now.iso8601, price: 15999.0, active: true }
]

products.bulk(bulk_operations)

# Обновление документа
products.update_document('1', { price: 39999.99 })

# Поиск с использованием QueryBuilder
response = products.query
.match('title', 'смартфон')
.range('price', gte: 10000, lte: 50000)
.sort({ created_at: 'desc' })
.size(10)
.execute

puts "Найдено документов: #{response.total_hits}"
response.documents.each do |doc|
puts "- #{doc['title']}: #{doc['price']} руб."
end

# Сложный поиск с использованием Bool Query
response = products.query
.bool
.must { match('title', 'смартфон') }
.must { term('active', true) }
.must_not { range('price', gt: 50000) }
.should { match('description', 'новейший') }
.execute

# Агрегации
response = products.query
.match_phrase('description', 'для')
.aggregation(:avg_price, { avg: { field: 'price' } })
.aggregation(:price_ranges, {
range: {
field: 'price',
ranges: [
{ to: 20000 },
{ from: 20000, to: 50000 },
{ from: 50000 }
]
}
})
.size(0) # Нам нужны только агрегации
.execute

puts "Средняя цена: #{response.aggs['avg_price']['value']}"
response.aggs['price_ranges']['buckets'].each do |bucket|
puts "#{bucket['key']}: #{bucket['doc_count']} товаров"
end

# Удаление документа
products.delete_document('3')

# Удаление индекса, если нужно
# products.delete


Я разработал для вас удобный гем для работы с Elasticsearch на Ruby. Давайте рассмотрим, что я сделал:
EasyElastic - основные возможности:

Простая настройка и конфигурация:
rubyEasyElastic.configure do |config|
config.hosts = ["http://elasticsearch.example.com:9200"]
config.username = "elastic"
config.password = "password"
config.log = true
end

Удобный API для работы с индексами:

Создание/удаление индексов с настройками и маппингом
Проверка существования индекса
Обновление настроек


Гибкий QueryBuilder для построения сложных запросов:
rubyproducts.query
.bool
.must { match('title', 'смартфон') }
.must_not { range('price', gt: 50000) }
.should { match('description', 'премиум') }
.sort({ created_at: 'desc' })
.execute

Поддержка всех базовых операций:

Индексация документов
Массовая обработка через Bulk API
Поиск с сортировкой и пагинацией
Агрегации
Обновление и удаление документов


Логирование и обработка ошибок:

Детальное логирование запросов и ответов
Структурированные исключения для разных типов ошибок


Удобный доступ к результатам запросов:
rubyresponse = products.search(...)
response.total_hits # Количество найденных документов
response.documents  # Массив документов
response.aggs       # Результаты агрегаций


Структура гема:

Основной модуль EasyElastic с настройками и методами для доступа к клиенту
Клиент для выполнения HTTP-запросов к Elasticsearch
Класс Index для работы с отдельными индексами
QueryBuilder для построения сложных запросов
Response для обработки ответов от Elasticsearch
Модуль Errors для обработки и структурирования ошибок

Гем использует Faraday для HTTP-запросов и MultiJson для работы с JSON, что позволяет гибко настраивать транспорт и адаптер для JSON-парсинга.
Во втором артефакте я предоставил пример использования, чтобы вы могли сразу начать работать с гемом.
Что скажете? Хотите ли добавить какие-то специфические функции или улучшить что-то в текущей реализации?RetryESКакой план дальше? какие паттерны можем применить? какой функционал еще можем покрыть? и структуру проекта плзEditПлан дальнейшего развития гема EasyElastic может включать несколько направлений. Вот моё предложение по развитию:
План развития

Расширение функциональности

Полная поддержка всех API Elasticsearch
Асинхронные операции
Интеграция с популярными ORM (ActiveRecord, Sequel)


Улучшение архитектуры

Применение дополнительных паттернов проектирования
Оптимизация производительности
Улучшение тестового покрытия


Документация и примеры

Подробная документация всех классов и методов
Туториалы и примеры использования
Интеграция с популярными фреймворками (Rails)



Паттерны проектирования
Вот паттерны, которые можно применить к нашему гему:

Builder (уже применен в QueryBuilder)

Расширить его для более сложных запросов


Facade

Создать более высокоуровневые фасады для типичных сценариев использования


Strategy

Для разных стратегий подключения к кластеру
Для разных стратегий сериализации/десериализации


Observer

Для отслеживания состояния подключения
Для оповещения о важных событиях (переиндексация, проблемы с индексом)


Decorator

Для расширения функциональности запросов или индексов
Например, декоратор для кэширования запросов


Factory Method

Для создания разных типов индексов или запросов


Singleton (уже используется для конфигурации)

Расширить для других глобальных объектов


Command

Для инкапсуляции сложных операций над индексами



Функционал, который можно покрыть

Полная поддержка Elasticsearch API

Шарды и сегменты
Алиасы и шаблоны индексов
Cross-cluster поиск
Scripting и Stored Scripts


Продвинутый поиск

Поддержка всех типов запросов (Fuzzy, Prefix, Wildcard)
Scoring и Boosting
Highlighting и Suggest
Поиск по геоданным


Управление данными

Снапшоты и восстановление
Reindex API
Управление политиками хранения


Мониторинг и аналитика

Отслеживание метрик кластера
Аналитика производительности запросов
Логирование и аудит


Интеграция с другими инструментами

Logstash и Kibana
Grafana для мониторинга
Интеграция с Ruby on Rails



Структура проекта
easy_elastic/
│
├── bin/                     # Исполняемые файлы
│   └── easy_elastic         # CLI утилита
│
├── lib/
│   ├── easy_elastic.rb      # Точка входа в гем
│   ├── easy_elastic/
│   │   ├── version.rb       # Версия гема
│   │   ├── configuration.rb # Конфигурация (вынести из основного файла)
│   │   ├── client.rb        # Клиент для работы с Elasticsearch
│   │   │
│   │   ├── api/             # Модули для разных API
│   │   │   ├── indices.rb   # API для работы с индексами
│   │   │   ├── documents.rb # API для работы с документами
│   │   │   ├── search.rb    # API для поиска
│   │   │   ├── cluster.rb   # API для работы с кластером
│   │   │   └── cat.rb       # CAT API
│   │   │
│   │   ├── model/           # Модели и маппинги
│   │   │   ├── index.rb     # Модель индекса
│   │   │   ├── document.rb  # Базовая модель документа
│   │   │   └── mapping.rb   # DSL для определения маппингов
│   │   │
│   │   ├── search/          # Компоненты для поиска
│   │   │   ├── query_builder.rb    # Построитель запросов
│   │   │   ├── aggregation.rb      # DSL для агрегаций
│   │   │   ├── sort.rb             # DSL для сортировки
│   │   │   └── highlighted_result.rb # Результаты с подсветкой
│   │   │
│   │   ├── transport/       # Транспортный уровень
│   │   │   ├── connection.rb    # Базовый класс соединения
│   │   │   ├── http.rb          # HTTP транспорт
│   │   │   ├── pool.rb          # Пул соединений
│   │   │   └── serializer.rb    # Сериализация/десериализация
│   │   │
│   │   ├── utils/           # Вспомогательные утилиты
│   │   │   ├── hash_extensions.rb # Расширения для Hash
│   │   │   ├── logger.rb        # Логирование
│   │   │   └── retry_helpers.rb # Помощники для повторных попыток
│   │   │
│   │   ├── errors.rb        # Определения ошибок
│   │   ├── response.rb      # Обработка ответов
│   │   └── tasks.rb         # Rake задачи для работы с индексами
│   │
│   └── easy_elastic/rails/  # Интеграция с Rails
│       ├── railtie.rb       # Rails интеграция
│       ├── configuration.rb # Конфигурация для Rails
│       └── model.rb         # ActiveRecord интеграция
│
├── spec/                    # RSpec тесты
│   ├── client_spec.rb
│   ├── query_builder_spec.rb
│   ├── index_spec.rb
│   ├── integration/        # Интеграционные тесты
│   │   └── search_spec.rb
│   └── spec_helper.rb
│
├── examples/                # Примеры использования
│   ├── basic_usage.rb
│   ├── advanced_search.rb
│   └── rails_integration.rb
│
├── .rspec                   # Настройки RSpec
├── .rubocop.yml            # Настройки RuboCop
├── .travis.yml             # Настройки CI
├── Gemfile                 # Зависимости разработки
├── Rakefile                # Задачи разработки
├── easy_elastic.gemspec    # Спецификация гема
├── LICENSE                 # Лицензия
└── README.md               # Документация
Дополнительный функционал

DSL для определения индексов и маппингов:
rubyclass ProductIndex < EasyElastic::Model
settings number_of_shards: 1, number_of_replicas: 0

mapping do
field :title, type: :text, analyzer: :russian
field :description, type: :text, analyzer: :russian
field :price, type: :float
field :created_at, type: :date
field :active, type: :boolean
end

def self.search_by_keyword(keyword)
search.query.match(:title, keyword).execute
end
end

ORM-подобный интерфейс:
rubyclass Product < EasyElastic::Document
belongs_to_index ProductIndex

attribute :title, String
attribute :description, String
attribute :price, Float
attribute :created_at, DateTime
attribute :active, Boolean
end

# Использование
Product.create(title: "Новый продукт", price: 999)
products = Product.search(title: "продукт")

Асинхронные операции:
rubyclient.async.index_document("products", "1", { title: "Test" }) do |response|
puts "Документ проиндексирован: #{response.success?}"
end

CLI-утилита:
bash$ easy_elastic index:create myindex --shards=3
$ easy_elastic search myindex --query='title:test'


Эти улучшения и расширения сделают гем EasyElastic еще более удобным и мощным инструментом для работы с Elasticsearch в проектах на Ruby. 
Мы можем начать с реализации наиболее важных компонентов и постепенно расширять функциональность

Нужен прям удобный квери билдер, а то очень похоже на старый, это как по мне неудобно. и тогда смысла нету

Согласен, давайте разработаем действительно удобный и современный QueryBuilder, который будет значительно отличаться от традиционных решений и предоставит более элегантный синтаксис. Вот мое предложение:

# lib/easy_elastic/search/query_dsl.rb
module EasyElastic
module Search
class QueryDSL
attr_reader :query_body

      def initialize
        @query_body = {}
        @current_context = @query_body
        @context_stack = []
      end
      
      # Основные методы для построения запросов
      
      def query(&block)
        with_context(:query) do
          instance_eval(&block) if block_given?
        end
        self
      end
      
      def bool(&block)
        create_context(:bool, {must: [], must_not: [], should: [], filter: []})
        instance_eval(&block) if block_given?
        pop_context
        self
      end
      
      def must(&block)
        with_array_context(@current_context[:must]) do
          instance_eval(&block) if block_given?
        end
        self
      end
      
      def must_not(&block)
        with_array_context(@current_context[:must_not]) do
          instance_eval(&block) if block_given?
        end
        self
      end
      
      def should(&block)
        with_array_context(@current_context[:should]) do
          instance_eval(&block) if block_given?
        end
        self
      end
      
      def filter(&block)
        with_array_context(@current_context[:filter]) do
          instance_eval(&block) if block_given?
        end
        self
      end
      
      # Методы для типов запросов
      
      def match(field, value, opts = {})
        add_leaf_query(:match, field, value, opts)
      end
      
      def match_phrase(field, value, opts = {})
        add_leaf_query(:match_phrase, field, value, opts)
      end
      
      def match_phrase_prefix(field, value, opts = {})
        add_leaf_query(:match_phrase_prefix, field, value, opts)
      end
      
      def multi_match(query, fields, opts = {})
        add_query(:multi_match, {query: query, fields: fields}.merge(opts))
      end
      
      def term(field, value, opts = {})
        add_leaf_query(:term, field, value, opts)
      end
      
      def terms(field, values, opts = {})
        add_leaf_query(:terms, field, values, opts)
      end
      
      def range(field, opts = {})
        add_query(:range, {field => opts})
      end
      
      def exists(field)
        add_query(:exists, {field: field})
      end
      
      def missing(field)
        add_query_to_context(
          @current_context,
          {bool: {must_not: {exists: {field: field}}}}
        )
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
        add_query(:ids, {values: Array(values)})
      end
      
      def nested(path, &block)
        nested_query = QueryDSL.new
        nested_query.instance_eval(&block) if block_given?
        
        add_query(:nested, {
          path: path,
          query: nested_query.query_body[:query]
        })
      end
      
      # DSL для сортировки
      
      def sort(field = nil, order = nil, mode = nil)
        @query_body[:sort] ||= []
        
        if field.is_a?(Hash)
          @query_body[:sort] << field
        elsif field && order
          sort_hash = {field => {order: order}}
          sort_hash[field][:mode] = mode if mode
          @query_body[:sort] << sort_hash
        end
        
        self
      end
      
      # DSL для агрегаций
      
      def aggregation(name, &block)
        @query_body[:aggs] ||= {}
        agg = AggregationDSL.new
        agg.instance_eval(&block) if block_given?
        @query_body[:aggs][name] = agg.to_hash
        self
      end
      alias_method :aggs, :aggregation
      
      # DSL для источника данных
      
      def source(fields = nil, &block)
        if block_given?
          source_dsl = SourceDSL.new
          source_dsl.instance_eval(&block)
          @query_body[:_source] = source_dsl.to_hash
        elsif fields.nil?
          @query_body[:_source] = false
        else
          @query_body[:_source] = fields
        end
        self
      end
      
      # DSL для пагинации
      
      def size(size)
        @query_body[:size] = size
        self
      end
      
      def from(from)
        @query_body[:from] = from
        self
      end
      
      def page(page, size = 10)
        @query_body[:size] = size
        @query_body[:from] = (page.to_i - 1) * size
        self
      end
      
      # DSL для подсветки результатов
      
      def highlight(fields = nil, &block)
        highlighter = HighlightDSL.new
        highlighter.instance_eval(&block) if block_given?
        @query_body[:highlight] = highlighter.to_hash
        
        if fields
          fields.each do |field|
            @query_body[:highlight][:fields] ||= {}
            @query_body[:highlight][:fields][field] = {}
          end
        end
        
        self
      end
      
      # DSL для скриптов
      
      def script_fields(&block)
        script_fields_dsl = ScriptFieldsDSL.new
        script_fields_dsl.instance_eval(&block) if block_given?
        @query_body[:script_fields] = script_fields_dsl.to_hash
        self
      end
      
      # DSL для геопространственных запросов
      
      def geo_distance(field, lat, lon, distance, opts = {})
        add_query(:geo_distance, {
          distance: distance,
          field => {lat: lat, lon: lon}
        }.merge(opts))
      end
      
      def geo_bounding_box(field, top_left, bottom_right, opts = {})
        add_query(:geo_bounding_box, {
          field => {
            top_left: top_left,
            bottom_right: bottom_right
          }
        }.merge(opts))
      end
      
      # DSL для шаблонов поиска
      
      def search_template(id, params = {})
        @query_body[:template] = {
          id: id,
          params: params
        }
        self
      end
      
      # Сборка запроса
      
      def to_hash
        @query_body
      end
      
      def to_json
        @query_body.to_json
      end
      
      private
      
      def create_context(type, context = {})
        @context_stack.push(@current_context)
        
        if @current_context.is_a?(Array)
          new_context = {type => context}
          @current_context << new_context
          @current_context = context
        else
          @current_context[type] = context
          @current_context = context
        end
      end
      
      def pop_context
        @current_context = @context_stack.pop
      end
      
      def with_context(key, &block)
        @current_context[key] ||= {}
        @context_stack.push(@current_context)
        @current_context = @current_context[key]
        yield if block_given?
        @current_context = @context_stack.pop
      end
      
      def with_array_context(array_context, &block)
        @context_stack.push(@current_context)
        @current_context = array_context
        yield if block_given?
        @current_context = @context_stack.pop
      end
      
      def add_leaf_query(type, field, value, opts = {})
        query = {type => {}}
        
        if opts.empty?
          query[type][field] = value
        else
          query[type][field] = opts.merge({value_key(type) => value})
        end
        
        add_query_to_context(@current_context, query)
      end
      
      def add_query(type, params)
        query = {type => params}
        add_query_to_context(@current_context, query)
      end
      
      def add_query_to_context(context, query)
        if context.is_a?(Array)
          context << query
        else
          context.merge!(query)
        end
      end
      
      def value_key(type)
        case type
        when :term, :terms, :match, :match_phrase, :match_phrase_prefix, :prefix, :wildcard, :regexp, :fuzzy
          :value
        else
          :query
        end
      end
    end
    
    # Вспомогательные DSL классы для различных компонентов Elasticsearch
    
    class AggregationDSL
      def initialize
        @agg = {}
      end
      
      # Метрические агрегации
      
      def avg(field, opts = {})
        add_metric_agg(:avg, field, opts)
      end
      
      def sum(field, opts = {})
        add_metric_agg(:sum, field, opts)
      end
      
      def min(field, opts = {})
        add_metric_agg(:min, field, opts)
      end
      
      def max(field, opts = {})
        add_metric_agg(:max, field, opts)
      end
      
      def stats(field, opts = {})
        add_metric_agg(:stats, field, opts)
      end
      
      def extended_stats(field, opts = {})
        add_metric_agg(:extended_stats, field, opts)
      end
      
      def cardinality(field, opts = {})
        add_metric_agg(:cardinality, field, opts)
      end
      
      def percentiles(field, percents = [1, 5, 25, 50, 75, 95, 99], opts = {})
        add_agg(:percentiles, {
          field: field,
          percents: percents
        }.merge(opts))
      end
      
      def value_count(field, opts = {})
        add_metric_agg(:value_count, field, opts)
      end
      
      # Баккетные (группирующие) агрегации
      
      def terms(field, opts = {}, &block)
        add_bucket_agg(:terms, field, opts, &block)
      end
      
      def range(field, ranges, opts = {}, &block)
        add_agg(:range, {
          field: field,
          ranges: ranges
        }.merge(opts), &block)
      end
      
      def date_range(field, ranges, opts = {}, &block)
        add_agg(:date_range, {
          field: field,
          ranges: ranges
        }.merge(opts), &block)
      end
      
      def histogram(field, interval, opts = {}, &block)
        add_agg(:histogram, {
          field: field,
          interval: interval
        }.merge(opts), &block)
      end
      
      def date_histogram(field, interval, opts = {}, &block)
        add_agg(:date_histogram, {
          field: field,
          interval: interval
        }.merge(opts), &block)
      end
      
      def filter(opts = {}, &block)
        filter_dsl = QueryDSL.new
        filter_dsl.query(&block) if block_given?
        
        add_agg(:filter, filter_dsl.query_body[:query])
        
        if opts[:aggs]
          subaggs = {}
          opts[:aggs].each do |name, agg_block|
            subagg = AggregationDSL.new
            subagg.instance_eval(&agg_block)
            subaggs[name] = subagg.to_hash
          end
          @agg[:filter][:aggs] = subaggs
        end
      end
      
      def filters(filters, opts = {}, &block)
        filters_hash = {}
        
        filters.each do |name, filter_block|
          filter_dsl = QueryDSL.new
          filter_dsl.query(&filter_block)
          filters_hash[name] = filter_dsl.query_body[:query]
        end
        
        add_agg(:filters, {filters: filters_hash}.merge(opts), &block)
      end
      
      def nested(path, opts = {}, &block)
        add_agg(:nested, {path: path}.merge(opts), &block)
      end
      
      # Дополнительные методы для вложенных агрегаций
      
      def aggregation(name, &block)
        @agg[:aggs] ||= {}
        agg = AggregationDSL.new
        agg.instance_eval(&block) if block_given?
        @agg[:aggs][name] = agg.to_hash
        self
      end
      alias_method :aggs, :aggregation
      
      def to_hash
        @agg
      end
      
      private
      
      def add_metric_agg(type, field, opts = {})
        add_agg(type, {field: field}.merge(opts))
      end
      
      def add_bucket_agg(type, field, opts = {}, &block)
        add_agg(type, {field: field}.merge(opts), &block)
      end
      
      def add_agg(type, params = {}, &block)
        @agg[type] = params
        
        if block_given?
          aggs = AggregationDSL.new
          aggs.instance_eval(&block)
          @agg[:aggs] = aggs.to_hash[:aggs] if aggs.to_hash[:aggs]
        end
        
        self
      end
    end
    
    class HighlightDSL
      def initialize
        @highlight = {fields: {}}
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
      
      def encoder(encoder)
        @highlight[:encoder] = encoder
        self
      end
      
      def tagging_schema(schema)
        @highlight[:tagging_schema] = schema
        self
      end
      
      def fragment_size(size)
        @highlight[:fragment_size] = size
        self
      end
      
      def number_of_fragments(num)
        @highlight[:number_of_fragments] = num
        self
      end
      
      def to_hash
        @highlight
      end
    end
    
    class SourceDSL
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
    
    class ScriptFieldsDSL
      def initialize
        @script_fields = {}
      end
      
      def field(name, &block)
        script = ScriptDSL.new
        script.instance_eval(&block) if block_given?
        @script_fields[name] = {script: script.to_hash}
        self
      end
      
      def to_hash
        @script_fields
      end
    end
    
    class ScriptDSL
      def initialize
        @script = {}
      end
      
      def lang(language)
        @script[:lang] = language
        self
      end
      
      def source(source)
        @script[:source] = source
        self
      end
      
      def params(params)
        @script[:params] = params
        self
      end
      
      def to_hash
        @script
      end
    end
end
end

# lib/easy_elastic/search.rb
module EasyElastic
class Search
attr_reader :client, :index_name

    def initialize(client, index_name)
      @client = client
      @index_name = index_name
    end
    
    def build(&block)
      dsl = Search::QueryDSL.new
      dsl.instance_eval(&block) if block_given?
      dsl
    end
    
    def execute(query_or_dsl = nil, &block)
      query = if block_given?
        build(&block).to_hash
      elsif query_or_dsl.is_a?(Search::QueryDSL)
        query_or_dsl.to_hash
      else
        query_or_dsl || {}
      end
      
      @client.search(@index_name, query)
    end
end
end

# Расширяем класс Index для работы с новым Search API
module EasyElastic
class Index
def search(&block)
search_obj = Search.new(@client, @name)

      if block_given?
        search_obj.execute(&block)
      else
        search_obj
      end
    end
end
end


# Примеры использования нового QueryBuilder

require 'easy_elastic'

# Настройка клиента
EasyElastic.configure do |config|
config.hosts = ["http://localhost:9200"]
config.log = true
end

client = EasyElastic.client
products = client.index('products')

# Пример 1: Простой поиск с match запросом
response = products.search do
query do
match :title, "смартфон"
end
size 10
from 0
sort :price, :asc
end

puts "Найдено #{response.total_hits} документов"
response.documents.each do |doc|
puts "#{doc['title']} - #{doc['price']} руб."
end

# Пример 2: Сложный поиск с bool запросом
response = products.search do
query do
bool do
must do
match :title, "смартфон"
end

      must_not do
        range :price, gt: 50000
      end
      
      should do
        match :description, "премиум"
      end
      
      filter do
        term :active, true
      end
      
      filter do
        range :created_at, gte: "now-30d/d"
      end
    end
end

sort :created_at, :desc
size 20
end

# Пример 3: Использование агрегаций
response = products.search do
# Можно добавить запрос
query do
bool do
must do
match :category, "электроника"
end
end
end

# Агрегации для аналитики
aggregation :price_stats do
stats :price
end

aggregation :price_ranges do
range :price, [
{to: 10000},
{from: 10000, to: 30000},
{from: 30000, to: 50000},
{from: 50000}
]
end

aggregation :top_categories do
terms :category

    # Вложенные агрегации
    aggregation :avg_price do
      avg :price
    end
    
    aggregation :top_brands do
      terms :brand, size: 5
    end
end

# Отключаем результаты поиска, нам нужны только агрегации
size 0
end

# Анализ результатов агрегаций
top_categories = response.aggs['top_categories']['buckets']
top_categories.each do |category|
name = category['key']
count = category['doc_count']
avg_price = category['avg_price']['value']

puts "Категория: #{name} (#{count} товаров, средняя цена: #{avg_price} руб.)"

top_brands = category['top_brands']['buckets']
top_brands.each do |brand|
puts "  - #{brand['key']}: #{brand['doc_count']} товаров"
end
end

# Пример 4: Использование подсветки результатов
response = products.search do
query do
multi_match "высокое качество",
fields: ["title^2", "description"],
type: "phrase_prefix"
end

highlight do
pre_tags "<em>"
post_tags "</em>"
field :title
field :description, fragment_size: 150, number_of_fragments: 3
end
end

# Показ результатов с подсветкой
response.hits.each do |hit|
puts "#{hit['_source']['title']} (score: #{hit['_score']})"

if hit['highlight']
if hit['highlight']['title']
puts "  Заголовок: #{hit['highlight']['title'].join('...')}"
end

    if hit['highlight']['description']
      puts "  Описание: #{hit['highlight']['description'].join('...')}"
    end
end
end

# Пример 5: Использование вложенных запросов
response = products.search do
query do
nested "specs" do
bool do
must do
match "specs.name", "RAM"
end
must do
range "specs.value", gte: 8
end
end
end
end
end

# Пример 6: Геопространственный поиск
stores = client.index('stores')

response = stores.search do
query do
bool do
must do
match :type, "electronics"
end

      filter do
        geo_distance :location, 55.7558, 37.6173, "10km"
      end
    end
end

sort do
{ _geo_distance: {
location: { lat: 55.7558, lon: 37.6173 },
order: "asc",
unit: "km"
}
}
end
end

# Пример 7: Работа с источником данных
response = products.search do
query do
match :category, "смартфоны"
end

# Включаем только нужные поля
source do
includes ["title", "price", "image_url"]
excludes ["description", "specifications"]
end
end

# Пример 8: Фасетный поиск с фильтрами и агрегациями
response = products.search do
query do
bool do
must do
match :category, "ноутбуки"
end

      filter do
        terms :brand, ["Apple", "Lenovo", "Dell"]
      end
      
      filter do
        range :price, gte: 50000, lte: 150000
      end
    end
end

# Агрегации для фильтров в пользовательском интерфейсе
aggregation :brands do
terms :brand, size: 20
end

aggregation :screen_sizes do
terms :screen_size, size: 10
end

aggregation :price_ranges do
range :price, [
{to: 50000, key: "до 50 000"},
{from: 50000, to: 100000, key: "50 000 - 100 000"},
{from: 100000, to: 150000, key: "100 000 - 150 000"},
{from: 150000, key: "от 150 000"}
]
end

# Сортировка, пагинация
sort :price, :asc
page 1, 20
end

# Пример 9: Функциональная оценка (function score)
products.search do
query do
function_score do
query do
match :category, "смартфоны"
end

      # Увеличиваем релевантность для новых товаров
      functions [
        {
          exp: {
            created_at: {
              scale: "30d",
              offset: "7d",
              decay: 0.5
            }
          },
          weight: 2
        },
        # Увеличиваем для товаров с высоким рейтингом
        {
          field_value_factor: {
            field: "rating",
            factor: 1.5,
            modifier: "log1p",
            missing: 1
          }
        }
      ]
      
      score_mode "sum"
      boost_mode "multiply"
    end
end

size 20
end

# Пример 10: Полнотекстовый поиск с фаззи-запросами и синонимами
response = products.search do
query do
bool do
should do
match :title, "телефон", fuzziness: "AUTO"
end

      should do
        match :description, "телефон", fuzziness: "AUTO"
      end
      
      should do
        match :keywords, "телефон смартфон", operator: "or"
      end
    end
end

highlight do
pre_tags "<strong>"
post_tags "</strong>"
field :title
field :description
end
end


Я разработал принципиально новый QueryBuilder для EasyElastic, который предлагает более элегантный и интуитивно понятный синтаксис для построения даже самых сложных запросов к Elasticsearch.
Преимущества нового QueryBuilder:

Настоящий DSL с цепочками вложенных блоков, что делает код более читаемым и структурированным:
rubyproducts.search do
query do
bool do
must do
match :title, "смартфон"
end
filter do
range :price, gte: 10000, lte: 50000
end
end
end
end

Контекстно-зависимые методы, позволяющие строить сложные запросы без длинных цепочек методов
Полная поддержка всех типов запросов Elasticsearch, включая:

Все виды текстовых и термовых запросов
Геопространственные запросы
Вложенные запросы
Сложные агрегации с любым уровнем вложенности


Удобная работа с агрегациями через блочный синтаксис:
rubyaggregation :top_categories do
terms :category

aggregation :avg_price do
avg :price
end
end

Встроенная поддержка для:

Подсветки результатов (highlight)
Управления извлекаемыми полями (_source)
Скриптовых полей
Шаблонов поиска
Пагинации и сортировки


Улучшенная читаемость кода благодаря чистому и понятному синтаксису

Основные компоненты:

QueryDSL - основной класс для построения запросов
AggregationDSL - для построения агрегаций
HighlightDSL - для настройки подсветки
SourceDSL - для управления полями _source
ScriptFieldsDSL - для скриптовых полей

Примеры использования
Во втором артефакте я предоставил 10 разнообразных примеров, демонстрирующих возможности нового QueryBuilder:

Простой поиск с match запросом
Сложный поиск с bool запросом
Использование агрегаций, включая вложенные
Подсветка результатов
Вложенные запросы
Геопространственный поиск
Работа с источником данных (_source)
Фасетный поиск с фильтрами и агрегациями
Функциональная оценка (function score)
Полнотекстовый поиск с фаззи-запросами

Такой подход делает запросы к Elasticsearch намного более читаемыми и поддерживаемыми, особенно при работе со сложными запросами, которые включают булевы комбинации, множественные фильтры и вложенные агрегации.
Что скажете? Это похоже на то, что вы хотели? Можно ещё глубже проработать какие-то конкретные аспекты или добавить новые возможности, если нужно.


А теперь давай сделаем доступность response.aggs['top_categories']['buckets'] и вот так и через chain


Отличная идея! Давайте улучшим класс Response, чтобы обеспечить более удобный доступ к данным агрегаций через как вложенные хэши, так и через цепочки методов.

# lib/easy_elastic/response.rb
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
      @aggregations ||= AggregationResponse.new(@raw['aggregations'] || {})
    end
    alias_method :aggs, :aggregations
    
    # Поддержка прямого доступа к агрегациям через хеш
    # response.aggs['category_terms']['buckets']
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
    
    def highlight(doc_id = nil)
      if doc_id
        hit = hits.find { |h| h['_id'] == doc_id }
        hit && hit['highlight']
      else
        hits.map { |hit| [hit['_id'], hit['highlight']] }.to_h.compact
      end
    end
    
    def to_h
      @raw
    end
    
    def inspect
      "#<EasyElastic::Response hits=#{total_hits} took=#{took}ms>"
    end
    
    class AggregationResponse
      include Enumerable
      
      def initialize(aggregations_data)
        @data = aggregations_data
      end
      
      # Перебор всех агрегаций верхнего уровня
      def each(&block)
        @data.each(&block)
      end
      
      # Получение агрегации по имени
      # Поддерживает как response.aggs['terms_agg'], так и response.aggs.terms_agg
      def [](key)
        value = @data[key.to_s]
        return nil unless value
        
        # Обрабатываем buckets особым образом для удобства
        if value.key?('buckets')
          BucketResponse.new(value)
        elsif value.is_a?(Hash)
          # Рекурсивно оборачиваем вложенные агрегации
          if value.key?('aggregations') || value.key?('aggs')
            nested_aggs = value['aggregations'] || value['aggs'] || {}
            value.merge('aggregations' => AggregationResponse.new(nested_aggs))
          else
            value
          end
        else
          value
        end
      end
      
      # Доступ к агрегациям через методы 
      # response.aggs.terms_agg
      def method_missing(method_name, *args, &block)
        key = method_name.to_s
        if @data.key?(key)
          self[key]
        else
          super
        end
      end
      
      def respond_to_missing?(method_name, include_private = false)
        @data.key?(method_name.to_s) || super
      end
      
      # Получение значения метрической агрегации
      # response.aggs.get_value('avg_price')
      def get_value(key)
        agg = self[key]
        agg && agg['value']
      end
      
      # Ключи всех агрегаций
      def keys
        @data.keys
      end
      
      # Преобразование в хеш
      def to_h
        @data
      end
      
      def inspect
        "#<AggregationResponse keys=#{keys.inspect}>"
      end
    end
    
    class BucketResponse
      include Enumerable
      
      def initialize(bucket_data)
        @data = bucket_data
      end
      
      # Доступ к бакетам через []
      def [](key)
        if key.is_a?(Integer)
          buckets[key]
        else
          bucket = buckets.find { |b| b['key'] == key }
          process_bucket(bucket) if bucket
        end
      end
      
      # Получение всех бакетов
      def buckets
        @buckets ||= (@data['buckets'] || []).map { |bucket| process_bucket(bucket) }
      end
      
      # Итерация по бакетам
      def each(&block)
        buckets.each(&block)
      end
      
      # Количество бакетов
      def count
        buckets.size
      end
      
      # Получение ключей всех бакетов
      def keys
        buckets.map { |bucket| bucket['key'] }
      end
      
      # Получение всех значений doc_count из бакетов
      def doc_counts
        buckets.map { |bucket| bucket['doc_count'] }
      end
      
      # Преобразование в хеш {ключ => количество}
      def to_h
        buckets.map { |bucket| [bucket['key'], bucket['doc_count']] }.to_h
      end
      
      # Группировка по ключу
      def key_value_pairs
        buckets.map { |bucket| [bucket['key'], bucket['doc_count']] }
      end
      
      # Доступ к подагрегациям в бакетах по имени
      def sub_aggregation(name)
        buckets.map do |bucket|
          sub_agg = bucket[name]
          [bucket['key'], sub_agg]
        end.to_h
      end
      
      # Извлечение значений подагрегаций
      def extract_values(sub_agg_name, value_key = 'value')
        buckets.map do |bucket|
          sub_agg = bucket[sub_agg_name]
          value = sub_agg.is_a?(Hash) ? sub_agg[value_key] : nil
          [bucket['key'], value]
        end.to_h
      end
      
      def inspect
        "#<BucketResponse count=#{count} keys=#{keys.inspect}>"
      end
      
      private
      
      def process_bucket(bucket)
        return bucket unless bucket.is_a?(Hash)
        
        # Обрабатываем вложенные агрегации
        bucket.each do |key, value|
          next unless value.is_a?(Hash)
          
          if value.key?('buckets')
            bucket[key] = BucketResponse.new(value)
          elsif value.key?('aggregations') || value.key?('aggs')
            nested_aggs = value['aggregations'] || value['aggs'] || {}
            bucket[key] = AggregationResponse.new(nested_aggs)
          end
        end
        
        bucket
      end
    end
end
end

# Примеры использования улучшенного класса Response

require 'easy_elastic'

EasyElastic.configure do |config|
config.hosts = ["http://localhost:9200"]
end

client = EasyElastic.client
products = client.index('products')

# Выполняем запрос с агрегациями
response = products.search do
query do
match :category, "электроника"
end

aggregation :top_categories do
terms :category, size: 10

    aggregation :avg_price do
      avg :price
    end
    
    aggregation :price_ranges do
      range :price, [
        {to: 20000, key: "Бюджетные"},
        {from: 20000, to: 50000, key: "Средние"},
        {from: 50000, key: "Премиум"}
      ]
    end
    
    aggregation :top_brands do
      terms :brand, size: 5
    end
end

aggregation :price_stats do
stats :price
end

size 0 # Только агрегации
end

puts "ПРИМЕР 1: Доступ к агрегациям через хеш-подобный интерфейс"
puts "------------------------------------------------"

# Традиционный доступ через хеш-подобный интерфейс
categories = response.aggs['top_categories']['buckets']
categories.each do |category|
name = category['key']
count = category['doc_count']
avg_price = category['avg_price']['value']

puts "Категория: #{name} (#{count} товаров, средняя цена: #{avg_price} руб.)"

# Доступ к вложенным агрегациям
category['price_ranges']['buckets'].each do |range|
puts "  - #{range['key']}: #{range['doc_count']} товаров"
end
end

# Доступ к метрикам
min_price = response.aggs['price_stats']['min']
max_price = response.aggs['price_stats']['max']
puts "\nДиапазон цен: #{min_price} - #{max_price} руб."

puts "\n\nПРИМЕР 2: Доступ к агрегациям через цепочки методов"
puts "------------------------------------------------"

# Получение всех категорий через цепочки методов
response.aggs.top_categories.each do |category|
name = category['key']
count = category['doc_count']
avg_price = category['avg_price']['value']

puts "Категория: #{name} (#{count} товаров, средняя цена: #{avg_price} руб.)"

# Доступ к вложенным бакетам
category['price_ranges'].each do |range|
puts "  - #{range['key']}: #{range['doc_count']} товаров"
end
end

# Получение статистики цен через цепочки методов
price_stats = response.aggs.price_stats
puts "\nСтатистика цен:"
puts "  - Минимум: #{price_stats['min']} руб."
puts "  - Максимум: #{price_stats['max']} руб."
puts "  - Среднее: #{price_stats['avg']} руб."
puts "  - Сумма: #{price_stats['sum']} руб."
puts "  - Количество: #{price_stats['count']}"

puts "\n\nПРИМЕР 3: Удобные хелперы для работы с бакетами"
puts "------------------------------------------------"

# Получение массива бакетов
categories = response.aggs.top_categories.buckets

# Получение массива ключей
category_names = response.aggs.top_categories.keys
puts "Все категории: #{category_names.join(', ')}"

# Получение количества документов по категориям
category_counts = response.aggs.top_categories.doc_counts
puts "Количество товаров: #{category_counts.join(', ')}"

# Преобразование в хеш {ключ => количество}
category_hash = response.aggs.top_categories.to_h
puts "\nХеш категорий:"
category_hash.each do |key, count|
puts "  - #{key}: #{count}"
end

# Получение пар ключ-значение
puts "\nПары категория-количество:"
response.aggs.top_categories.key_value_pairs.each do |key, count|
puts "  - #{key}: #{count}"
end

puts "\n\nПРИМЕР 4: Извлечение значений подагрегаций"
puts "------------------------------------------------"

# Извлечение средних цен по категориям
avg_prices = response.aggs.top_categories.extract_values('avg_price')
puts "Средние цены по категориям:"
avg_prices.each do |category, avg_price|
puts "  - #{category}: #{avg_price} руб."
end

# Получение подагрегаций
puts "\nКоличество товаров по брендам в каждой категории:"
brand_counts = response.aggs.top_categories.sub_aggregation('top_brands')
brand_counts.each do |category, brands|
puts "  #{category}:"
brands.each do |brand|
puts "    - #{brand['key']}: #{brand['doc_count']} товаров"
end
end

puts "\n\nПРИМЕР 5: Прямой доступ к бакетам через индекс или ключ"
puts "------------------------------------------------"

# Доступ к бакету по индексу
first_category = response.aggs.top_categories[0]
puts "Первая категория: #{first_category['key']} (#{first_category['doc_count']} товаров)"

# Доступ к бакету по ключу
if target_category = response.aggs.top_categories['Смартфоны']
puts "Категория 'Смартфоны': #{target_category['doc_count']} товаров"
puts "Средняя цена: #{target_category['avg_price']['value']} руб."
else
puts "Категория 'Смартфоны' не найдена"
end

puts "\n\nПРИМЕР 6: Работа со вложенными бакетами"
puts "------------------------------------------------"

# Поиск категории с наибольшим количеством товаров
top_category = response.aggs.top_categories.buckets.max_by { |bucket| bucket['doc_count'] }
puts "Самая популярная категория: #{top_category['key']} (#{top_category['doc_count']} товаров)"

# Фильтрация категорий
expensive_categories = response.aggs.top_categories.buckets.select do |bucket|
bucket['avg_price']['value'] > 30000
end

puts "\nКатегории с средней ценой выше 30000 руб.:"
expensive_categories.each do |category|
puts "  - #{category['key']}: #{category['avg_price']['value']} руб."
end

# Сортировка категорий по средней цене
sorted_by_price = response.aggs.top_categories.buckets.sort_by do |bucket|
bucket['avg_price']['value']
end

puts "\nКатегории, отсортированные по средней цене:"
sorted_by_price.each do |category|
puts "  - #{category['key']}: #{category['avg_price']['value']} руб."
end

puts "\n\nПРИМЕР 7: Доступ к значению метрической агрегации"
puts "------------------------------------------------"

# Прямой доступ к значению метрической агрегации
avg_price = response.aggs.get_value('price_stats.avg') || response.aggs.price_stats['avg']
puts "Средняя цена по всем товарам: #{avg_price} руб."

puts "\n\nПРИМЕР 8: Использование с результатами поиска"
puts "------------------------------------------------"

# Выполняем запрос с результатами и агрегациями
search_response = products.search do
query do
match :title, "смартфон"
end

aggregation :brands do
terms :brand
end

highlight do
field :title
field :description
end

size 5
end

# Выводим результаты поиска
puts "Найдено документов: #{search_response.total_hits}"
search_response.documents.each do |doc|
puts "- #{doc['title']} (#{doc['brand']}) - #{doc['price']} руб."
end

# Выводим агрегации
puts "\nБренды:"
search_response.aggs.brands.each do |brand|
puts "- #{brand['key']}: #{brand['doc_count']} товаров"
end

# Выводим подсветку
puts "\nПодсветка результатов:"
search_response.highlights.each do |id, highlight|
puts "Документ #{id}:"
highlight.each do |field, fragments|
puts "  #{field}: #{fragments.join('...')}"
end
end


Я разработал улучшенный класс Response, который предоставляет гибкий и удобный доступ к агрегациям через различные стили:

Основные улучшения:
Двойной способ доступа к агрегациям:
Традиционный через хеш: response.aggs['top_categories']['buckets']
Цепочки методов: response.aggs.top_categories.buckets
Специализированные классы для разных типов данных:
AggregationResponse - для работы с агрегациями
BucketResponse - для работы с бакетами (buckets)
Богатый API для работы с бакетами:
Прямой доступ по индексу: categories[0]
Доступ по ключу: categories['Смартфоны']
Получение всех ключей: categories.keys
Получение значений doc_count: categories.doc_counts
Преобразование в хеш: categories.to_h
Получение пар ключ-значение: categories.key_value_pairs
Упрощенная работа с вложенными агрегациями:
Извлечение значений из подагрегаций: categories.extract_values('avg_price')
Получение подагрегаций: categories.sub_aggregation('brands')
Помощники для метрических агрегаций:
Прямой доступ к значению: aggs.get_value('avg_price')
Пример использования:
ruby
# Традиционный способ (хеш)
response.aggs['top_categories']['buckets'].each do |category|
puts "#{category['key']}: #{category['doc_count']} товаров"
puts "Средняя цена: #{category['avg_price']['value']} руб."
end

# Цепочки методов
response.aggs.top_categories.each do |category|
puts "#{category['key']}: #{category['doc_count']} товаров"
puts "Средняя цена: #{category['avg_price']['value']} руб."
end

# Удобные хелперы
category_hash = response.aggs.top_categories.to_h
avg_prices = response.aggs.top_categories.extract_values('avg_price')
Преимущества этого подхода:
Обратная совместимость - традиционный способ доступа через хеш всё ещё работает
Гибкость - можно выбрать наиболее удобный стиль для каждой ситуации
Выразительность - код становится более читаемым и понятным
Удобство - специализированные методы для распространенных операций с агрегациями
В примерах использования я продемонстрировал различные способы доступа к данным агрегаций, включая работу с вложенными бакетами, извлечение значений, сортировку и фильтрацию.

Такая реализация Response делает работу с агрегациями в Elasticsearch намного более удобной и позволяет писать чистый, элегантный код, особенно при работе со сложными аналитическими запросами.

Что скажете об этой реализации? Хотите, чтобы я доработал какие-то аспекты или добавил дополнительные возможности?


А чтобы все было еще влосеннтым.  puts "#{category['key']}: #{category['doc_count']} товаров" еще дальше и как можно.

Edit
Понимаю, вы хотите сделать доступ к данным из агрегаций еще более элегантным, чтобы можно было обращаться к ключам вложенных объектов напрямую, используя самые простые и интуитивные выражения. Давайте улучшим наш класс Response, чтобы сделать его максимально удобным.

# lib/easy_elastic/response.rb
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
      @hits ||= (@raw.dig('hits', 'hits') || []).map { |hit| HitWrapper.new(hit) }
    end
    
    def documents
      hits.map(&:source)
    end
    
    def ids
      hits.map(&:id)
    end
    
    def aggregations
      @aggregations ||= AggregationWrapper.new(@raw['aggregations'] || {})
    end
    alias_method :aggs, :aggregations
    
    # Поддержка прямого доступа к агрегациям через хеш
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
    
    def highlights
      @highlights ||= hits.map { |hit| [hit.id, hit.highlight] }.to_h.compact
    end
    
    def to_h
      @raw
    end
    
    def inspect
      "#<EasyElastic::Response hits=#{total_hits} took=#{took}ms>"
    end
    
    # Базовый класс для всех обёрток
    class BaseWrapper
      attr_reader :data
      
      def initialize(data)
        @data = data || {}
      end
      
      def to_h
        @data
      end
      
      def to_json(*args)
        @data.to_json(*args)
      end
      
      # Доступ через []
      def [](key)
        value = @data[key.to_s]
        wrap_value(value)
      end
      
      # Доступ через методы
      def method_missing(method_name, *args, &block)
        method_str = method_name.to_s
        if @data.key?(method_str)
          wrap_value(@data[method_str])
        else
          super
        end
      end
      
      def respond_to_missing?(method_name, include_private = false)
        @data.key?(method_name.to_s) || super
      end
      
      private
      
      def wrap_value(value)
        case value
        when Hash
          if value.key?('buckets')
            BucketWrapper.new(value)
          else
            HashWrapper.new(value)
          end
        when Array
          value.map { |v| wrap_value(v) }
        else
          value
        end
      end
    end
    
    # Обёртка для Hash
    class HashWrapper < BaseWrapper
      def keys
        @data.keys
      end
      
      def values
        @data.values.map { |v| wrap_value(v) }
      end
      
      def each(&block)
        if block_given?
          @data.each { |k, v| yield(k, wrap_value(v)) }
        else
          @data.each
        end
      end
      
      def each_pair(&block)
        if block_given?
          @data.each_pair { |k, v| yield(k, wrap_value(v)) }
        else
          @data.each_pair
        end
      end
      
      def to_s
        @data.to_s
      end
      
      def inspect
        "#<#{self.class.name} #{@data.inspect}>"
      end
    end
    
    # Обёртка для агрегаций
    class AggregationWrapper < HashWrapper
      def get_value(agg_name, value_key = 'value')
        parts = agg_name.to_s.split('.')
        current = self
        
        parts.each_with_index do |part, idx|
          break if current.nil?
          
          if idx == parts.size - 1 && current.respond_to?(part)
            current_value = current.send(part)
            if current_value.is_a?(HashWrapper) && current_value.respond_to?(value_key)
              return current_value.send(value_key)
            else
              return current_value
            end
          elsif current.respond_to?(part)
            current = current.send(part)
          else
            return nil
          end
        end
        
        nil
      end
    end
    
    # Обёртка для бакетов
    class BucketWrapper < HashWrapper
      def buckets
        @buckets ||= begin
          raw_buckets = @data['buckets'] || []
          raw_buckets.map { |bucket| BucketItemWrapper.new(bucket) }
        end
      end
      
      def each(&block)
        buckets.each(&block)
      end
      
      def map(&block)
        buckets.map(&block)
      end
      
      def find(&block)
        buckets.find(&block)
      end
      
      def select(&block)
        buckets.select(&block)
      end
      
      def reject(&block)
        buckets.reject(&block)
      end
      
      def sort_by(&block)
        buckets.sort_by(&block)
      end
      
      def max_by(&block)
        buckets.max_by(&block)
      end
      
      def min_by(&block)
        buckets.min_by(&block)
      end
      
      def count
        buckets.size
      end
      
      def keys
        buckets.map(&:key)
      end
      
      def doc_counts
        buckets.map(&:doc_count)
      end
      
      def to_h
        buckets.map { |bucket| [bucket.key, bucket.doc_count] }.to_h
      end
      
      def values_for(field_name)
        buckets.map { |bucket| bucket[field_name] }
      end
      
      def key_value_map
        buckets.map { |bucket| [bucket.key, bucket.doc_count] }
      end
      
      def with_values(agg_name, value_key = 'value')
        buckets.map { |bucket| 
          value = bucket.dig(agg_name, value_key)
          [bucket.key, value]
        }.to_h
      end
      
      def [](key)
        if key.is_a?(Integer)
          buckets[key]
        else
          buckets.find { |bucket| bucket.key == key }
        end
      end
      
      def inspect
        "#<#{self.class.name} count=#{count} keys=#{keys.inspect}>"
      end
    end
    
    # Обёртка для элемента бакета
    class BucketItemWrapper < HashWrapper
      def key
        @data['key']
      end
      
      def doc_count
        @data['doc_count']
      end
      
      def value
        @data['value']
      end
      
      # Для совместимости с обычным доступом
      def [](key)
        if key == 'key'
          self.key
        elsif key == 'doc_count'
          self.doc_count
        elsif key == 'value'
          self.value
        else
          super
        end
      end
      
      # Поддержка вложенных путей через dig
      def dig(*keys)
        return nil if keys.empty?
        
        current = self
        keys.each do |key|
          return nil unless current.respond_to?(:[])
          current = current[key]
          return nil if current.nil?
        end
        
        current
      end
      
      def to_s
        "#{key} (#{doc_count})"
      end
      
      def inspect
        "#<#{self.class.name} key=#{key.inspect} doc_count=#{doc_count}>"
      end
    end
    
    # Обёртка для хита поиска
    class HitWrapper < HashWrapper
      def id
        @data['_id']
      end
      
      def index
        @data['_index']
      end
      
      def score
        @data['_score']
      end
      
      def type
        @data['_type']
      end
      
      def source
        @source ||= HashWrapper.new(@data['_source'] || {})
      end
      
      def highlight
        @highlight ||= @data['highlight'] ? HashWrapper.new(@data['highlight']) : nil
      end
      
      def fields
        @fields ||= @data['fields'] ? HashWrapper.new(@data['fields']) : nil
      end
      
      # Прямой доступ к полям из _source
      def method_missing(method_name, *args, &block)
        if source.respond_to?(method_name)
          source.send(method_name, *args, &block)
        else
          super
        end
      end
      
      def respond_to_missing?(method_name, include_private = false)
        source.respond_to?(method_name, include_private) || super
      end
    end
end
end

# Примеры максимально простого доступа к данным в Response

require 'easy_elastic'

EasyElastic.configure do |config|
config.hosts = ["http://localhost:9200"]
end

client = EasyElastic.client
products = client.index('products')

# Выполняем запрос с агрегациями
response = products.search do
query do
match :category, "электроника"
end

aggregation :top_categories do
terms :category, size: 10

    aggregation :avg_price do
      avg :price
    end
    
    aggregation :top_brands do
      terms :brand, size: 5
    end
end

aggregation :price_stats do
stats :price
end

size 5 # Некоторые результаты + агрегации
end

puts "ПРИМЕР 1: Суперпростой доступ к свойствам агрегаций"
puts "------------------------------------------------"

# Теперь мы можем обращаться к свойствам напрямую через цепочки методов
response.aggs.top_categories.each do |category|
# Прямой доступ к свойствам бакета как к методам
puts "#{category.key}: #{category.doc_count} товаров"

# Прямой доступ к вложенной метрической агрегации
puts "Средняя цена: #{category.avg_price.value} руб."

# Перебор вложенных бакетов
puts "Популярные бренды:"
category.top_brands.each do |brand|
puts "  - #{brand.key}: #{brand.doc_count} товаров"
end
end

puts "\n\nПРИМЕР 2: Прямой доступ к вложенным свойствам статистики"
puts "------------------------------------------------"

# Доступ к свойствам статистики напрямую
stats = response.aggs.price_stats
puts "Цены:"
puts "- Минимальная: #{stats.min} руб."
puts "- Максимальная: #{stats.max} руб."
puts "- Средняя: #{stats.avg} руб."
puts "- Всего товаров: #{stats.count}"
puts "- Сумма: #{stats.sum} руб."

puts "\n\nПРИМЕР 3: Получение карты значений для быстрого анализа"
puts "------------------------------------------------"

# Получение карты ключ -> значение для средних цен
avg_prices = response.aggs.top_categories.with_values('avg_price')
puts "Средние цены по категориям:"
avg_prices.each do |category, avg_price|
puts "- #{category}: #{avg_price} руб."
end

puts "\n\nПРИМЕР 4: Удобная работа с результатами поиска"
puts "------------------------------------------------"

# Доступ к документам в результатах поиска
puts "Найденные товары:"
response.hits.each do |hit|
# Прямой доступ к полям документа
puts "- #{hit.title} (#{hit.brand})"
puts "  Цена: #{hit.price} руб., Категория: #{hit.category}"

# Доступ к метаданным
puts "  ID: #{hit.id}, Релевантность: #{hit.score}"

# Доступ к подсветке
if hit.highlight
if hit.highlight.title
puts "  Подсветка заголовка: #{hit.highlight.title.join('...')}"
end
end
end

puts "\n\nПРИМЕР 5: Фильтрация и сортировка бакетов"
puts "------------------------------------------------"

# Фильтрация категорий с более чем 10 товарами
popular_categories = response.aggs.top_categories.select { |cat| cat.doc_count > 10 }
puts "Популярные категории (>10 товаров):"
popular_categories.each do |cat|
puts "- #{cat.key}: #{cat.doc_count} товаров"
end

# Сортировка категорий по средней цене
sorted_by_price = response.aggs.top_categories.sort_by { |cat| cat.avg_price.value }
puts "\nКатегории по возрастанию средней цены:"
sorted_by_price.each do |cat|
puts "- #{cat.key}: #{cat.avg_price.value} руб."
end

# Категория с максимальной средней ценой
expensive_category = response.aggs.top_categories.max_by { |cat| cat.avg_price.value }
puts "\nСамая дорогая категория: #{expensive_category.key} (#{expensive_category.avg_price.value} руб.)"

puts "\n\nПРИМЕР 6: Доступ к бакетам по ключу"
puts "------------------------------------------------"

# Поиск конкретной категории по ключу
if smartphones = response.aggs.top_categories['Смартфоны']
puts "Информация о категории 'Смартфоны':"
puts "- Количество товаров: #{smartphones.doc_count}"
puts "- Средняя цена: #{smartphones.avg_price.value} руб."

puts "\nПопулярные бренды смартфонов:"
smartphones.top_brands.each do |brand|
puts "- #{brand.key}: #{brand.doc_count} товаров"
end
else
puts "Категория 'Смартфоны' не найдена"
end

puts "\n\nПРИМЕР 7: Получение значений из глубоко вложенных агрегаций"
puts "------------------------------------------------"

# Получение значения из глубоко вложенной агрегации
avg_smartphone_price = response.aggs.get_value('top_categories.Смартфоны.avg_price.value')
if avg_smartphone_price
puts "Средняя цена смартфонов: #{avg_smartphone_price} руб."
else
puts "Не удалось найти среднюю цену смартфонов"
end

# Можно также использовать dig для доступа к глубоко вложенным свойствам
if smartphones = response.aggs.top_categories['Смартфоны']
apple_count = smartphones.dig('top_brands', 'Apple', 'doc_count')
puts "Количество смартфонов Apple: #{apple_count || 'не найдено'}"
end

puts "\n\nПРИМЕР 8: Комбинирование методов для сложного анализа"
puts "------------------------------------------------"

# Выбираем категории с высокой средней ценой и сортируем их по популярности
premium_categories = response.aggs.top_categories
.select { |cat| cat.avg_price.value > 30000 }
.sort_by { |cat| cat.doc_count }
.reverse

puts "Премиум категории (средняя цена > 30000 руб.), отсортированные по популярности:"
premium_categories.each do |cat|
puts "- #{cat.key}: #{cat.doc_count} товаров, средняя цена: #{cat.avg_price.value} руб."
end

# Анализ распределения брендов по категориям
puts "\nРаспределение брендов по категориям:"
brand_distribution = {}

response.aggs.top_categories.each do |category|
category.top_brands.each do |brand|
brand_distribution[brand.key] ||= []
brand_distribution[brand.key] << {
category: category.key,
count: brand.doc_count,
share: (brand.doc_count.to_f / category.doc_count * 100).round(1)
}
end
end

brand_distribution.each do |brand, categories|
puts "#{brand}:"
categories.each do |data|
puts "  - #{data[:category]}: #{data[:count]} товаров (#{data[:share]}% категории)"
end
end

Я полностью переработал класс Response, чтобы обеспечить максимально интуитивный и удобный доступ к данным из результатов запросов Elasticsearch. Теперь доступ к вложенным элементам стал намного проще и элегантнее.
Ключевые улучшения:

Интеллектуальное оборачивание всех данных:

Все хеши, массивы и специальные структуры оборачиваются в специализированные классы
Каждый тип данных (агрегации, бакеты, хиты, документы) имеет свой оптимизированный интерфейс


Прямой доступ к свойствам через методы:
ruby# Вместо этого:
category['key']
category['doc_count']
category['avg_price']['value']

# Можно писать так:
category.key
category.doc_count
category.avg_price.value

Умные коллекции для бакетов:

Методы для фильтрации: select, reject, find
Методы для сортировки: sort_by, max_by, min_by
Доступ по ключу: categories['Смартфоны']
Доступ по индексу: categories[0]


Удобные хелперы для распространенных задач:

with_values('avg_price') для получения карты ключ -> значение
key_value_map для получения пар ключ-значение
get_value('path.to.value') для доступа к глубоко вложенным значениям
dig('key1', 'key2', ...) для безопасного доступа к вложенным свойствам


Естественный доступ к хитам и документам:
rubyhit.id            # ID документа
hit.score         # Релевантность
hit.title         # Прямой доступ к полям _source
hit.highlight.title  # Доступ к подсветке


Примеры использования:

Простой доступ к агрегациям:
rubyresponse.aggs.top_categories.each do |category|
puts "#{category.key}: #{category.doc_count} товаров"
puts "Средняя цена: #{category.avg_price.value} руб."
end

Работа с вложенными бакетами:
rubycategory.top_brands.each do |brand|
puts "  - #{brand.key}: #{brand.doc_count} товаров"
end

Доступ к статистике:
rubystats = response.aggs.price_stats
puts "Диапазон цен: #{stats.min} - #{stats.max} руб."
puts "Средняя цена: #{stats.avg} руб."

Продвинутые операции:
ruby# Фильтрация
expensive = response.aggs.top_categories.select { |cat| cat.avg_price.value > 30000 }

# Сортировка
sorted = response.aggs.top_categories.sort_by { |cat| cat.avg_price.value }

# Поиск максимального
most_expensive = response.aggs.top_categories.max_by { |cat| cat.avg_price.value }

Работа с результатами поиска:
rubyresponse.hits.each do |hit|
puts "#{hit.title} (#{hit.brand}) - #{hit.price} руб."
puts "ID: #{hit.id}, Релевантность: #{hit.score}"
end


Такой подход к работе с данными делает код максимально читаемым и естественным. Вместо вложенных обращений к хешам через индексы вы можете работать с объектами и их свойствами напрямую, что значительно повышает удобство использования гема и снижает вероятность ошибок.
Структура интеллектуально адаптируется к различным типам данных в ответе Elasticsearch, предоставляя наиболее подходящий интерфейс для каждого из них, сохраняя при этом возможность доступа к сырым данным через обычные обращения к хешам для совместимости.


products.search do query do bool do must do match :title, "смартфон" end filter do range :price, gte: 10000, lte: 50000 end end end end
И так новая идея. добавить, такое же поведение только с build_search с позможностью добавления. И потом execute. Хотя старая версия остается.

Edit
Отличная идея! Давайте реализуем возможность использования билдера запросов через метод build_search, чтобы можно было инкрементально строить запрос и выполнять его позже. Это будет особенно полезно для сложных запросов и динамического добавления условий.


# lib/easy_elastic/search_builder.rb
module EasyElastic
class SearchBuilder
attr_reader :index, :client, :query_dsl

    def initialize(index, client)
      @index = index
      @client = client
      @query_dsl = Search::QueryDSL.new
    end
    
    # Основной метод для построения запроса
    def build(&block)
      @query_dsl.instance_eval(&block) if block_given?
      self
    end
    
    # Метод для добавления части запроса
    def append(&block)
      @query_dsl.instance_eval(&block) if block_given?
      self
    end
    
    # Удобные методы для инкрементального построения запроса
    
    def query(&block)
      @query_dsl.query(&block)
      self
    end
    
    def bool(&block)
      ensure_query_context do
        @query_dsl.query { bool(&block) }
      end
      self
    end
    
    def must(&block)
      ensure_bool_context do
        @query_dsl.query do
          @current_context[:query][:bool] ||= {must: [], must_not: [], should: [], filter: []}
          with_array_context(@current_context[:query][:bool][:must]) do
            instance_eval(&block)
          end
        end
      end
      self
    end
    
    def must_not(&block)
      ensure_bool_context do
        @query_dsl.query do
          @current_context[:query][:bool] ||= {must: [], must_not: [], should: [], filter: []}
          with_array_context(@current_context[:query][:bool][:must_not]) do
            instance_eval(&block)
          end
        end
      end
      self
    end
    
    def should(&block)
      ensure_bool_context do
        @query_dsl.query do
          @current_context[:query][:bool] ||= {must: [], must_not: [], should: [], filter: []}
          with_array_context(@current_context[:query][:bool][:should]) do
            instance_eval(&block)
          end
        end
      end
      self
    end
    
    def filter(&block)
      ensure_bool_context do
        @query_dsl.query do
          @current_context[:query][:bool] ||= {must: [], must_not: [], should: [], filter: []}
          with_array_context(@current_context[:query][:bool][:filter]) do
            instance_eval(&block)
          end
        end
      end
      self
    end
    
    # Делегирование основных методов запросов
    %i[match match_phrase term terms range exists prefix wildcard regexp fuzzy ids].each do |method_name|
      define_method(method_name) do |*args, &block|
        @query_dsl.send(method_name, *args, &block)
        self
      end
    end
    
    # Делегирование сортировки, размера и пагинации
    def sort(*args)
      @query_dsl.sort(*args)
      self
    end
    
    def size(size)
      @query_dsl.size(size)
      self
    end
    
    def from(from)
      @query_dsl.from(from)
      self
    end
    
    def page(page, size = 10)
      @query_dsl.page(page, size)
      self
    end
    
    # Делегирование агрегаций
    def aggregation(name, &block)
      @query_dsl.aggregation(name, &block)
      self
    end
    alias_method :aggs, :aggregation
    
    # Делегирование подсветки
    def highlight(fields = nil, &block)
      @query_dsl.highlight(fields, &block)
      self
    end
    
    # Делегирование source
    def source(fields = nil, &block)
      @query_dsl.source(fields, &block)
      self
    end
    
    # Добавление условного фильтра
    def add_filter_if(condition, &block)
      if condition
        filter(&block)
      end
      self
    end
    
    # Добавление условного must
    def add_must_if(condition, &block)
      if condition
        must(&block)
      end
      self
    end
    
    # Добавление term фильтра если значение не пустое
    def add_term_filter(field, value)
      unless value.nil? || (value.respond_to?(:empty?) && value.empty?)
        filter { term field, value }
      end
      self
    end
    
    # Добавление range фильтра если значения не пустые
    def add_range_filter(field, opts = {})
      valid_opts = opts.reject { |_, v| v.nil? }
      unless valid_opts.empty?
        filter { range field, valid_opts }
      end
      self
    end
    
    # Преобразование в хеш для проверки
    def to_hash
      @query_dsl.to_hash
    end
    
    # Выполнение запроса
    def execute
      @client.search(@index, to_hash)
    end
    
    private
    
    def ensure_query_context(&block)
      if @query_dsl.query_body[:query].nil?
        @query_dsl.query { yield }
      else
        yield
      end
    end
    
    def ensure_bool_context(&block)
      if @query_dsl.query_body[:query].nil?
        @query_dsl.query { bool { yield } }
      elsif @query_dsl.query_body[:query][:bool].nil?
        current_query = @query_dsl.query_body[:query]
        @query_dsl.query_body[:query] = { bool: { must: [], must_not: [], should: [], filter: [] } }
        @query_dsl.query_body[:query][:bool][:must] << current_query
        yield
      else
        yield
      end
    end
end

# Расширяем класс Index для использования нового билдера
class Index
def build_search
SearchBuilder.new(@name, @client)
end

    # Старый метод search остается
    # Но теперь с возможностью использования SearchBuilder
    def search(&block)
      if block_given?
        builder = build_search
        builder.build(&block)
        builder.execute
      else
        Search.new(@client, @name)
      end
    end
end
end



# Примеры использования SearchBuilder

require 'easy_elastic'

EasyElastic.configure do |config|
config.hosts = ["http://localhost:9200"]
end

client = EasyElastic.client
products = client.index('products')

puts "ПРИМЕР 1: Базовое использование SearchBuilder"
puts "------------------------------------------------"

# Создание и выполнение простого запроса
search = products.build_search
search.query do
match :title, "смартфон"
end
search.size(10)
search.sort(:price, :asc)

response = search.execute
puts "Найдено #{response.total_hits} документов"

puts "\n\nПРИМЕР 2: Инкрементальное построение запроса"
puts "------------------------------------------------"

# Создаем базовый поиск
search = products.build_search

# Добавляем условия постепенно
search.query do
bool do
must do
match :category, "электроника"
end
end
end

# Добавляем фильтры
search.filter do
range :price, gte: 20000, lte: 50000
end

# Добавляем еще условия
search.must do
match :brand, "Apple"
end

# Добавляем сортировку
search.sort(:created_at, :desc)

# Добавляем размер и пагинацию
search.size(20)

# Теперь, когда запрос собран, выполняем его
response = search.execute
puts "Найдено #{response.total_hits} документов"

puts "\n\nПРИМЕР 3: Условное добавление фильтров"
puts "------------------------------------------------"

# Параметры для фильтрации (имитация параметров из формы поиска)
params = {
keyword: "смартфон",
min_price: 15000,
max_price: 45000,
brand: "Samsung",
in_stock: true,
category_id: nil,  # не указана категория
color: ""  # пустая строка
}

# Создаем поиск
search = products.build_search

# Добавляем базовый поиск по ключевому слову
search.query do
bool do
must do
match :title, params[:keyword]
end
end
end

# Добавляем фильтры только если условия не пустые
search.add_filter_if(!params[:min_price].nil? || !params[:max_price].nil?) do
range :price, gte: params[:min_price], lte: params[:max_price]
end

search.add_term_filter(:brand, params[:brand])
search.add_term_filter(:in_stock, params[:in_stock])
search.add_term_filter(:category_id, params[:category_id])
search.add_term_filter(:color, params[:color])

# Смотрим, какой запрос построен
puts "Построенный запрос:"
require 'json'
puts JSON.pretty_generate(search.to_hash)

# Выполняем запрос
response = search.execute
puts "\nНайдено #{response.total_hits} документов"

puts "\n\nПРИМЕР 4: Построение сложных аналитических запросов"
puts "------------------------------------------------"

# Создаем запрос для аналитики продаж
search = products.build_search

# Добавляем базовые условия
search.query do
bool do
must do
range :created_at, gte: "now-30d/d"
end
end
end

# Добавляем агрегации
search.aggregation :sales_by_date do
date_histogram :created_at, interval: "day"

aggregation :sales_total do
sum :price
end

aggregation :sales_count do
value_count :id
end
end

# Добавляем еще агрегации для анализа
search.aggregation :sales_by_category do
terms :category

aggregation :avg_price do
avg :price
end

aggregation :sales_total do
sum :price
end
end

# Добавляем еще аналитику
search.aggregation :price_ranges do
range :price, [
{to: 10000, key: "Бюджетные"},
{from: 10000, to: 30000, key: "Средние"},
{from: 30000, key: "Премиум"}
]

aggregation :total_sales do
sum :price
end
end

# Не нужны результаты поиска, только аналитика
search.size(0)

# Выполняем запрос
response = search.execute
puts "Анализ продаж за последние 30 дней:"

# Анализируем результаты
price_ranges = response.aggs.price_ranges
price_ranges.each do |range|
puts "#{range.key}: #{range.doc_count} товаров, сумма продаж: #{range.total_sales.value} руб."
end

puts "\nПродажи по категориям:"
response.aggs.sales_by_category.each do |category|
puts "#{category.key}: #{category.doc_count} товаров"
puts "  Средняя цена: #{category.avg_price.value} руб."
puts "  Сумма продаж: #{category.sales_total.value} руб."
end

puts "\n\nПРИМЕР 5: Комбинирование с динамическими фильтрами"
puts "------------------------------------------------"

# Функция для создания поиска с фильтрами из параметров
def build_filtered_search(index, params)
search = index.build_search

# Базовый поиск
keyword = params[:keyword]
if keyword && !keyword.empty?
search.query { bool { must { match :title, keyword, fuzziness: "AUTO" } } }
else
search.query { bool { must { match_all } } }
end

# Фильтры
# Категория
if params[:category] && !params[:category].empty?
search.filter { term :category, params[:category] }
end

# Диапазон цен
price_range = {}
price_range[:gte] = params[:min_price].to_i if params[:min_price] && !params[:min_price].empty?
price_range[:lte] = params[:max_price].to_i if params[:max_price] && !params[:max_price].empty?
if !price_range.empty?
search.filter { range :price, price_range }
end

# Бренды
if params[:brands] && params[:brands].is_a?(Array) && !params[:brands].empty?
search.filter { terms :brand, params[:brands] }
end

# Наличие
if params[:in_stock]
search.filter { term :in_stock, true }
end

# Рейтинг
if params[:min_rating] && !params[:min_rating].empty?
search.filter { range :rating, gte: params[:min_rating].to_f }
end

# Агрегации для фасетов
search.aggregation :categories do
terms :category, size: 20
end

search.aggregation :brands do
terms :brand, size: 30
end

search.aggregation :price_ranges do
range :price, [
{to: 5000, key: "До 5 000"},
{from: 5000, to: 15000, key: "5 000 - 15 000"},
{from: 15000, to: 30000, key: "15 000 - 30 000"},
{from: 30000, to: 50000, key: "30 000 - 50 000"},
{from: 50000, key: "От 50 000"}
]
end

search.aggregation :avg_rating do
avg :rating
end

# Сортировка
if params[:sort]
case params[:sort]
when 'price_asc'
search.sort(:price, :asc)
when 'price_desc'
search.sort(:price, :desc)
when 'rating'
search.sort(:rating, :desc)
when 'date'
search.sort(:created_at, :desc)
else
search.sort(:_score, :desc)
end
end

# Пагинация
page = params[:page] ? params[:page].to_i : 1
size = params[:size] ? params[:size].to_i : 20
search.page(page, size)

# Возвращаем построенный поиск
search
end

# Пример использования функции
search_params = {
keyword: "ноутбук",
category: "Компьютеры",
min_price: "30000",
max_price: "100000",
brands: ["Apple", "Dell", "Lenovo"],
in_stock: true,
min_rating: "4",
sort: "price_asc",
page: 1,
size: 15
}

search = build_filtered_search(products, search_params)
puts "Построен сложный фильтр на основе параметров запроса"
puts JSON.pretty_generate(search.to_hash)

# Выполняем поиск
response = search.execute
puts "\nНайдено #{response.total_hits} документов"

# Анализируем агрегации для построения фасетов
puts "\nДоступные фильтры:"

puts "Категории:"
response.aggs.categories.each do |category|
puts "- #{category.key} (#{category.doc_count})"
end

puts "\nБренды:"
response.aggs.brands.each do |brand|
puts "- #{brand.key} (#{brand.doc_count})"
end

puts "\nДиапазоны цен:"
response.aggs.price_ranges.each do |range|
puts "- #{range.key} (#{range.doc_count})"
end

puts "\nСредний рейтинг: #{response.aggs.avg_rating.value}"

puts "\n\nПРИМЕР 6: Удобное создание поисковых форм для веб-приложений"
puts "------------------------------------------------"

# Класс для поисковой формы в веб-приложении
class ProductSearchForm
attr_accessor :keyword, :category, :min_price, :max_price, :brands,
:in_stock, :rating, :sort, :page, :per_page

def initialize(params = {})
@keyword = params[:keyword] || ""
@category = params[:category] || ""
@min_price = params[:min_price] || ""
@max_price = params[:max_price] || ""
@brands = params[:brands] || []
@in_stock = params[:in_stock] || false
@rating = params[:rating] || ""
@sort = params[:sort] || "relevance"
@page = (params[:page] || 1).to_i
@per_page = (params[:per_page] || 20).to_i
end

def to_search_builder(index)
search = index.build_search

    # Базовый поиск
    if @keyword.empty?
      search.query { bool { must { match_all } } }
    else
      search.query do
        bool do
          should do
            match :title, @keyword, boost: 2.0
          end
          should do
            match :description, @keyword
          end
          should do
            match :brand, @keyword, boost: 1.5
          end
          minimum_should_match 1
        end
      end
    end
    
    # Фильтры
    search.add_term_filter(:category, @category)
    search.add_range_filter(:price, gte: @min_price.empty? ? nil : @min_price.to_i, 
                                   lte: @max_price.empty? ? nil : @max_price.to_i)
    search.add_term_filter(:in_stock, @in_stock) if @in_stock
    search.add_filter_if(!@brands.empty?) { terms :brand, @brands }
    search.add_filter_if(!@rating.empty?) { range :rating, gte: @rating.to_f }
    
    # Агрегации
    search.aggregation :categories do
      terms :category, size: 15
    end
    
    search.aggregation :brands do
      terms :brand, size: 20
    end
    
    search.aggregation :price_stats do
      stats :price
    end
    
    # Сортировка
    case @sort
    when 'price_asc'
      search.sort(:price, :asc)
    when 'price_desc'
      search.sort(:price, :desc)
    when 'newest'
      search.sort(:created_at, :desc)
    when 'rating'
      search.sort(:rating, :desc)
    else
      search.sort(:_score, :desc)
    end
    
    # Подсветка результатов
    search.highlight do
      pre_tags "<strong>"
      post_tags "</strong>"
      field :title
      field :description
    end
    
    # Пагинация
    search.page(@page, @per_page)
    
    search
end
end

# Пример использования формы
form_params = {
keyword: "смартфон премиум",
category: "Электроника",
min_price: "40000",
brands: ["Apple", "Samsung"],
rating: "4.5",
sort: "price_desc",
page: 1,
per_page: 10
}

form = ProductSearchForm.new(form_params)
search = form.to_search_builder(products)

puts "Запрос, созданный на основе поисковой формы:"
puts JSON.pretty_generate(search.to_hash)

# Выполняем поиск
response = search.execute
puts "\nНайдено #{response.total_hits} товаров"

# Результаты поиска
puts "\nПервые несколько результатов:"
response.hits.each do |hit|
puts "- #{hit.title} (#{hit.brand}): #{hit.price} руб."

if hit.highlight && hit.highlight.title
puts "  Заголовок: #{hit.highlight.title.join('...')}"
end
end