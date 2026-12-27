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

  class << self
    # Public: Should Plucky avoid changing, or sharing, the objects it is given?
    # Defaults to false, which keeps the behavior of previous versions.
    #
    # When true:
    #
    # * Times given as criteria are converted to UTC as a new Time, instead of
    #   changing the caller's Time in place (which raises if it is frozen).
    # * Arrays given as criteria are copied, instead of storing the caller's
    #   Array.
    # * dup and clone of queries, criteria and options (and so every chained
    #   query method) also copy nested Arrays and Hashes and the object ids,
    #   instead of sharing them with the original.
    # * paginate leaves the options Hash it is given alone, instead of deleting
    #   :page, :per_page and :total_entries from it.
    # * fields/projection split a comma separated String ("name, age"), and
    #   sort/order accept a single Array of sort pieces ([:name.desc, :age]).
    #
    # The value is read each time it is needed, so it can be changed at any time.
    # It is global, and is best set once, when the application boots.
    #
    # Examples
    #
    #   Plucky.safe_duplication        # => false
    #   Plucky.safe_duplication = true
    #
    attr_accessor :safe_duplication

    # Public: Should conditions on the same key always be ANDed when criteria are
    # merged (e.g. by chaining where), like ActiveRecord does?
    # Defaults to true. Set it to false to restore the behavior of previous
    # versions.
    #
    # When false, plain values and $in on the same key are combined into a single
    # $in, which matches any of the values (OR).
    #
    # When true:
    #
    # * Plain values and $in on the same key are kept as separate clauses of a
    #   top level $and, so that all of them have to match.
    # * The same goes for different documents and different $elemMatch, instead
    #   of combining their fields into a single document or $elemMatch, and for
    #   the same $regex with different $options.
    #
    # Conditions that mean the same when combined, such as $gt with $lt or two
    # $nin, still are. Setting a key (query[:a] = 1) or giving criteria to a
    # finder (query.all(:a => 1)) still replaces the condition on that key.
    #
    # The value is read each time criteria are merged, so it can be changed at any
    # time, but does not affect criteria that are already merged. It is global,
    # and is best set once, when the application boots.
    #
    # Examples
    #
    #   Plucky.and_on_key_conflict         # => true
    #   query.where(:a => 1).where(:a => 2).criteria_hash
    #   # => {:$and => [{:a => 1}, {:a => 2}]}
    #
    #   Plucky.and_on_key_conflict = false # restore the previous behavior
    #   query.where(:a => 1).where(:a => 2).criteria_hash
    #   # => {:a => {:$in => [1, 2]}}
    #
    attr_accessor :and_on_key_conflict
  end
  self.safe_duplication = false
  self.and_on_key_conflict = true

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
