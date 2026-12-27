source 'https://rubygems.org'
gemspec

gem 'rake'

if RUBY_VERSION >= '3.4'
  # the bson gem depends on the bigdecimal gem, which has been extracted as a bundled gem since Ruby 3.4.
  # https://jira.mongodb.org/browse/RUBY-3535
  gem 'bigdecimal'
end

if RUBY_VERSION >= '4.0'
  # the mongo gem depends on the logger gem, which has been extracted as a bundled gem since Ruby 4.0.
  # https://jira.mongodb.org/browse/RUBY-3746
  gem 'logger'
end

# CI sets this to test against MongoDB versions the latest mongo driver no longer supports.
mongo_driver_version = ENV['MONGO_DRIVER_VERSION'].to_s
gem 'mongo', mongo_driver_version unless mongo_driver_version.empty?

group(:test) do
  gem 'rspec'
  gem 'log_buddy'

  if RUBY_ENGINE == "ruby" && RUBY_VERSION >= '2.3'
    platforms :mri do
      gem 'byebug'
    end
  end
end

group(:guard) do
  gem 'guard'
  gem 'guard-rspec'
  gem 'guard-bundler'
  gem 'rb-fsevent'
end
