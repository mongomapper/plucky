# encoding: UTF-8
require 'set'
require 'plucky/normalizers/criteria_hash_value'
require 'plucky/normalizers/criteria_hash_key'

module Plucky
  class CriteriaHash
    # Private: The Hash that stores query criteria
    attr_reader :source

    # Private: The Hash that stores options
    attr_reader :options

    # Internal: Used to determine if criteria keys match simple id lookup.
    SimpleIdQueryKeys = [:_id].to_set

    # Internal: Used to determine if criteria keys match simple id and type
    # lookup (for single collection inheritance).
    SimpleIdAndTypeQueryKeys = [:_id, :_type].to_set

    # Internal: Used to quickly check if it is possible that the
    # criteria hash is simple.
    SimpleQueryMaxSize = [SimpleIdQueryKeys.size, SimpleIdAndTypeQueryKeys.size].max

    # Public
    def initialize(hash={}, options={})
      @source, @options = {}, options
      hash.each { |key, value| self[key] = value }
    end

    def initialize_copy(original)
      super
      if Plucky.safe_duplication
        @options = Plucky.copy_nested(@options)
        @source  = @source.dup
        # the memoized default normalizer uses the object ids of the original
        @value_normalizer = nil
        @source.each do |key, value|
          self[key] = Plucky.copy_value(value) if value.duplicable?
        end
      else
        @options = @options.dup
        @source  = @source.dup
        @source.each do |key, value|
          self[key] = value.clone if value.duplicable?
        end
      end
    end

    # Public
    def [](key)
      @source[key]
    end

    # Public
    # The contents of this make me sad...need to clean it up
    def []=(key, value)
      normalized_key = normalized_key(key)

      if key.is_a?(SymbolOperator)
        operator = :"$#{key.operator}"
        normalized_value = normalized_value(normalized_key, operator, value)
        @source[normalized_key] ||= {}
        @source[normalized_key][operator] = normalized_value
      else
        if key == :conditions
          value.each { |k, v| self[k] = v }
        else
          normalized_value = normalized_value(normalized_key, normalized_key, value)
          @source[normalized_key] = normalized_value
        end
      end
    end

    # Public
    def keys
      @source.keys
    end

    # Public
    def ==(other)
      @source == other.source
    end

    # Public
    def to_hash
      @source
    end

    # Public: Combines two sets of criteria so that both have to match. Neither
    # self nor other is modified.
    #
    # Conditions on the same key are combined in place when that is possible,
    # otherwise both are kept as separate clauses of a top level $and. If
    # Plucky.and_on_key_conflict is false, plain values and $in on the same key
    # are combined into a single $in instead, which matches any of the values.
    def merge(other)
      self.class.new hash_merge(@source, other.source)
    end

    # Public: Same as merge, but updates self.
    def merge!(other)
      merged = merge(other).to_hash
      # start from scratch, as merging can move conditions into $and
      @source = {}
      merged.each { |key, value| self[key] = value }
      self
    end

    # Public: The definition of simple is querying by only _id or _id and _type.
    # If this is the case, you can use IdentityMap in library to not perform
    # query and instead just return from map.
    #
    # Returns true or false
    def simple?
      return false if keys.size > SimpleQueryMaxSize
      key_set = keys.to_set
      key_set == SimpleIdQueryKeys || key_set == SimpleIdAndTypeQueryKeys
    end

    def object_id?(key)
      object_ids.include?(key.to_sym)
    end

    # Private
    def object_ids
      @options[:object_ids] ||= []
    end

    # Private
    def object_ids=(value)
      raise ArgumentError unless value.is_a?(Array)
      @options[:object_ids] = value.flatten
    end

    private

    # Private
    def hash_merge(oldhash, newhash)
      conflicts = []
      merged = oldhash.merge(newhash) do |key, oldval, newval|
        next oldval if oldval == newval
        combine(key, oldval, newval) || begin
          conflicts << {key => oldval} << {key => newval}
          nil
        end
      end

      conflicts.each { |clause| merged.delete(clause.keys.first) }
      add_and_clauses(merged, conflicts)
    end

    # Private: Adds clauses to the $and of hash, along with $or if there already
    # is an $or in there, and drops conditions which $and makes redundant.
    def add_and_clauses(hash, clauses)
      clauses = (hash[:$and] || []) | clauses
      return hash if clauses.empty?

      if hash.key?(:$or) && clauses.any? { |clause| clause.key?(:$or) }
        clauses |= [{:$or => hash[:$or]}]
      end

      hash.reject { |key, value|
        key == :$and || clauses.include?({key => value})
      }.merge(:$and => clauses)
    end

    # Private: Combines two different values for the same key.
    #
    # Returns the combined value, or nil if they have to be kept separate.
    def combine(key, oldval, newval)
      return combine_operator(key, oldval, newval) if Plucky.modifier?(key)

      old_is_hash = oldval.is_a?(Hash)
      new_is_hash = newval.is_a?(Hash)

      if operators?(oldval) && operators?(newval)
        combine_operators(oldval, newval)
      elsif Plucky.and_on_key_conflict
        nil
      elsif old_is_hash && new_is_hash
        combine_documents(oldval, newval)
      elsif old_is_hash
        combine_with_in(oldval, newval)
      elsif new_is_hash
        combine_with_in(newval, oldval)
      else
        array(oldval) | array(newval)
      end
    end

    # Private: Combines two values of the same operator.
    def combine_operator(operator, oldval, newval)
      case operator.to_sym
      when :$in
        array(oldval) | array(newval) unless Plucky.and_on_key_conflict
      when :$nin, :$nor, :$and
        array(oldval) | array(newval)
      when :$all
        # an empty $all matches nothing, so it can not be part of a union
        array(oldval) | array(newval) unless oldval == [] || newval == []
      when :$elemMatch
        combine_documents(oldval, newval) unless Plucky.and_on_key_conflict
      end
    end

    # Private: Combines two hashes of operators for the same field.
    def combine_operators(oldhash, newhash)
      oldhash = symbolize_keys(oldhash)
      newhash = symbolize_keys(newhash)
      return if Plucky.and_on_key_conflict && regex_options_differ?(oldhash, newhash)

      oldhash.merge(newhash) do |operator, oldval, newval|
        next oldval if oldval == newval
        combine_operator(operator, oldval, newval) || (return nil)
      end
    end

    # Private: $options change the meaning of $regex, so the $options of one
    # $regex can not be added to another, even if the $regex are the same.
    def regex_options_differ?(oldhash, newhash)
      [oldhash, newhash].all? { |hash| hash.key?(:$regex) } && oldhash[:$options] != newhash[:$options]
    end

    # Private: Combines a hash with a plain value, which only works for $in.
    def combine_with_in(hash, value)
      return unless operators?(hash)
      hash = symbolize_keys(hash)
      hash.merge(:$in => array(hash[:$in]) | array(value)) if hash.key?(:$in)
    end

    # Private: Combines two hashes which have no fields in common.
    def combine_documents(oldhash, newhash)
      return if operators?(oldhash) || operators?(newhash)
      return if (oldhash.keys.map(&:to_s) & newhash.keys.map(&:to_s)).any?
      oldhash.merge(newhash)
    end

    # Private
    def operators?(value)
      value.is_a?(Hash) && value.keys.any? { |key| Plucky.modifier?(key) }
    end

    # Private
    def symbolize_keys(hash)
      hash.each_with_object({}) { |(key, value), result| result[key.to_sym] = value }
    end

    # Private: Array(BSON::ObjectId) returns the byte array or what not instead
    # of the object id. This makes sure it is an array of object ids, not the
    # guts of the object id.
    def array(value)
      case value
      when nil, BSON::ObjectId
        [value]
      else
        Array(value)
      end
    end

    # Private
    def normalized_key(key)
      key_normalizer.call(key)
    end

    # Private
    def key_normalizer
      @key_normalizer ||= @options.fetch(:key_normalizer) {
        Normalizers::CriteriaHashKey.new
      }
    end

    # Private
    def normalized_value(parent_key, key, value)
      value_normalizer.call(parent_key, key, value)
    end

    # Private
    def value_normalizer
      @value_normalizer ||= @options.fetch(:value_normalizer) {
        Normalizers::CriteriaHashValue.new(self)
      }
    end
  end
end
