# frozen_string_literal: true

require_relative 'lib/easy_elastic/version'

Gem::Specification.new do |spec|
  spec.name          = 'easy_elastic'
  spec.version       = EasyElastic::VERSION
  spec.authors       = ['Edward Skalibog']
  spec.email         = ['skalibog@gmail.com']

  spec.summary       = 'Ruby gem for easy interaction with Elasticsearch API'
  spec.description   = 'This gem provides a simple and intuitive interface for interacting with the Elasticsearch API, making it easier to perform common operations such as indexing, searching, and managing indices.'
  spec.homepage      = 'https://github.com/skalibog/easy_elastic'
  spec.license       = 'MIT'

  spec.required_ruby_version = '>= 2.7.0'

  spec.metadata = {
    'homepage_uri' => spec.homepage,
    'source_code_uri' => 'https://github.com/skalibog/easy_elastic',
    'changelog_uri' => 'https://github.com/skalibog/easy_elastic/blob/main/CHANGELOG.md',
    'documentation_uri' => 'https://github.com/skalibog/easy_elastic/blob/main/README.md',
    'bug_tracker_uri' => 'https://github.com/skalibog/easy_elastic/issues',
    'rubygems_mfa_required' => 'true'
  }

  # Specify which files should be added to the gem when it is released.
  # The `git ls-files -z` loads the files in the RubyGem that have been added into git.
  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    `git ls-files -z`.split("\x0").reject { |f| f.match(%r{^(test|spec|features)/}) }
  end

  spec.bindir        = 'bin'
  spec.executables   = spec.files.grep(%r{^bin/}) { |f| File.basename(f) }
  spec.require_paths = ['lib']

  # Dependencies
  spec.add_dependency 'faraday', '~> 2.0'
  spec.add_dependency 'multi_json', '~> 1.15'

  # Development dependencies
  spec.add_development_dependency 'rake', '~> 13.0'
  spec.add_development_dependency 'rspec', '~> 3.12'
  spec.add_development_dependency 'rubocop', '~> 1.74'
  spec.add_development_dependency 'simplecov', '~> 0.22.0'
  spec.add_development_dependency 'webmock', '~> 3.18'
  spec.add_development_dependency 'bundler-audit', '~> 0.9'
  spec.add_development_dependency 'reek', '~> 6.5'
  spec.add_development_dependency 'rubycritic', '~> 4.9'
  spec.add_development_dependency 'fasterer', '~> 0.11'
end
