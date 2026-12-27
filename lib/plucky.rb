# encoding: UTF-8
require 'set'
require 'mongo'
require 'plucky/extensions'
require 'plucky/criteria_hash'
require 'plucky/options_hash'
require 'plucky/query'
require 'plucky/transformer'
require 'plucky/pagination'

module Plucky
  autoload :Version, 'plucky/version'

  # Array of finder DSL methods to delegate
  Methods = Plucky::Query::DSL.instance_methods.sort.map(&:to_sym)

  # Public: Converts value to object id if possible
  #
  # value - The value to attempt converation of
  #
  # Returns BSON::ObjectId or value
  def self.to_object_id(value)
    return value if value.is_a?(BSON::ObjectId)
    return nil   if value.nil? || (value.respond_to?(:empty?) && value.empty?)

    if BSON::ObjectId.legal?(value.to_s)
      BSON::ObjectId.from_string(value.to_s)
    else
      value
    end
  end

  # Internal: Recursively copies Arrays and Hashes so that the copy can be
  # changed without affecting the original. Anything else is returned as is.
  #
  # value - The value to copy
  #
  # Returns a copy of value if it is an Array or Hash, otherwise value
  def self.copy_nested(value)
    case value
    when Array
      value.dup.map! { |v| copy_nested(v) }
    when Hash
      value.dup.tap do |copy|
        value.each { |k, v| copy[k] = copy_nested(v) }
      end
    else
      value
    end
  end

  # Internal: Returns a copy of a criteria or options value. Arrays and Hashes
  # are copied recursively, other objects are cloned if they can be.
  def self.copy_value(value)
    case value
    when Array, Hash
      copy_nested(value)
    else
      value.duplicable? ? value.clone : value
    end
  rescue TypeError
    # some objects claim to be duplicable, but are not (e.g. singletons)
    value
  end

  # Private
  ModifierString = '$'

  # Internal
  def self.modifier?(key)
    key.to_s[0, 1] == ModifierString
  end
end
