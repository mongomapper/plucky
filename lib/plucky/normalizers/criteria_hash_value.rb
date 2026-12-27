require 'set'

module Plucky
  module Normalizers
    class CriteriaHashValue

      # Internal: Used by normalized_value to determine if we need to run the
      # value through another criteria hash to normalize it.
      NestingOperators = Set[:$or, :$and, :$nor]

      # Internal: Operators whose value can be a Hash of comparison operators,
      # and so can be given a Range.
      RangeOperators = Set[:$not, :$elemMatch]

      def initialize(criteria_hash)
        @criteria_hash = criteria_hash
      end

      # Public: Returns value normalized for Mongo
      #
      # parent_key - The parent key if nested, otherwise same as key
      # key - The key we are currently normalizing
      # value - The value that should be normalized
      #
      # Returns value normalized for Mongo
      def call(parent_key, key, value)
        case value
          when Array, Set
            if object_id?(parent_key)
              value = value.map { |v| to_object_id(v) }
            end

            if nesting_operator?(key)
              value.map  { |v| criteria_hash_class.new(v, options).to_hash }
            elsif parent_key == key && !modifier?(key) && !value.empty?
              # we're not nested and not the value for a symbol operator
              {:$in => to_array(value)}
            else
              # we are a value for a symbol operator or nested hash
              to_array(value)
            end
          when Time
            Plucky.safe_duplication ? value.getutc : value.utc
          when String
            if object_id?(key)
              return to_object_id(value)
            end
            value
          when Hash
            value.each_with_object(value.dup) { |(k, v), hash| hash[k] = call(key, k, v) }
          when Range
            # other operators (e.g. $in, $ne) do not take comparison operators,
            # so leave the Range for the driver to reject
            range_allowed?(key) ? range_to_hash(parent_key, key, value) : value
          when Regexp
            Regexp.new(value)
          else
            value
        end
      end

      # Private: Returns value (an Array or Set) as an Array, which is the given
      # Array itself unless Plucky.safe_duplication is enabled
      def to_array(value)
        Plucky.safe_duplication ? Plucky.copy_nested(value.to_a) : value.to_a
      end

      # Private: Returns a Range as a Hash of comparison operators
      def range_to_hash(parent_key, key, range)
        hash = {}
        hash[:$gte] = range_endpoint(parent_key, key, range.begin) unless range.begin.nil?

        unless range.end.nil?
          operator = range.exclude_end? ? :$lt : :$lte
          hash[operator] = range_endpoint(parent_key, key, range.end)
        end

        # {:field => {}} only matches empty documents, but an unbounded range
        # has to match everything
        hash.empty? ? {:$nin => []} : hash
      end

      # Private: Returns the normalized endpoint of a Range. Times are copied, as
      # without Plucky.safe_duplication they are converted to UTC in place.
      def range_endpoint(parent_key, key, endpoint)
        endpoint = endpoint.dup if endpoint.is_a?(Time)
        call(parent_key, key, endpoint)
      end

      # Private: Ensures value is object id if possible
      def to_object_id(value)
        Plucky.to_object_id(value)
      end

      # Private: Returns class of provided criteria hash
      def criteria_hash_class
        @criteria_hash.class
      end

      # Private: Returns options of provided criteria hash
      def options
        @criteria_hash.options
      end

      # Private: Returns true or false if key should be converted to object id
      def object_id?(key)
        @criteria_hash.object_id?(key)
      end

      # Private: Returns true or false if key is a nesting operator
      def nesting_operator?(key)
        NestingOperators.include?(key)
      end

      # Private: Returns true or false if a Range can be the value of key
      def range_allowed?(key)
        !modifier?(key) || RangeOperators.include?(key.to_sym)
      end

      def modifier?(key)
        Plucky.modifier?(key)
      end
    end
  end
end
