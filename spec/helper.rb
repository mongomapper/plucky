$:.unshift(File.expand_path('../../lib', __FILE__))

require 'rubygems'
require 'bundler'

Bundler.require(:default, :test)

require 'plucky'

require 'fileutils'
require 'logger'
require 'pp'

if RUBY_ENGINE == "ruby" && RUBY_VERSION >= '2.3'
  require 'byebug'
end

log_dir = File.expand_path('../../log', __FILE__)
FileUtils.mkdir_p(log_dir)
Log = Logger.new(File.join(log_dir, 'test.log'))

LogBuddy.init :logger => Log

port = ENV.fetch "BOXEN_MONGODB_PORT", 27017
connection = Mongo::Client.new(["127.0.0.1:#{port.to_i}"], :logger => Log)
DB = connection.use('test').database

RSpec.configure do |config|
  config.filter_run :focused => true
  config.alias_example_to :fit, :focused => true
  config.alias_example_to :xit, :pending => true
  config.run_all_when_everything_filtered = true

  config.expect_with(:rspec) { |c| c.syntax = :should }
  config.mock_with(:rspec) { |c| c.syntax = :should }

  # Tag examples or groups with :safe_duplication => true (or false) to set the
  # flag. Untagged examples use the default. It is always restored, so that an
  # example can not leak it into others.
  config.around(:each) do |example|
    original = Plucky.safe_duplication
    begin
      Plucky.safe_duplication = example.metadata[:safe_duplication] if example.metadata.key?(:safe_duplication)
      example.run
    ensure
      Plucky.safe_duplication = original
    end
  end

  config.before(:suite) do
    DB.collections.reject { |collection|
      collection.name =~ /system\./
    }.each { |collection| collection.indexes.drop_all}
  end

  config.before(:each) do
    DB.collections.reject { |collection|
      collection.name =~ /system\./
    }.map(&:drop)
  end
end

operators = %w{gt lt gte lte ne in nin mod all size exists}
operators.delete('size') if RUBY_VERSION >= '1.9.1'
SymbolOperators = operators
