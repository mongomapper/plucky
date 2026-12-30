# encoding: UTF-8
require 'set'
require 'forwardable'

module Plucky
  class Query
    include Enumerable
    extend  Forwardable

    # Private
    OptionKeys = Set[
      :select, :offset, :order, :transformer,                        # MM
      :projection, :fields, :skip, :limit, :sort, :hint, :snapshot,  # Ruby Driver
      :batch_size, :timeout, :max_scan, :return_key,    # Ruby Driver
      :show_disk_loc, :comment, :read,    # Ruby Driver
      :tag_sets, :acceptable_latency,                   # Ruby Driver
      :max_time_ms, :no_cursor_timeout, :collation, :modifiers
    ]

    attr_reader    :criteria, :options, :collection

    def_delegator  :@criteria, :simple?
    def_delegator  :@options,  :fields?
    def_delegators :to_a, :include?

    # Public
    def initialize(collection, query_options = {})
      @collection, @options, @criteria = collection, OptionsHash.new, CriteriaHash.new
      query_options.each { |key, value| self[key] = value }
    end

    def initialize_copy(original)
      super
      @criteria = @criteria.dup
      @options  = @options.dup
    end

    # Public
    def object_ids(*keys)
      return @criteria.object_ids if keys.empty?
      @criteria.object_ids = *keys
      self
    end

    # finder DSL methods to delegate to your model if you're building an ODM
    # e.g. MyModel.last needs to be equivalent to MyModel.query.last
    module DSL
      def per_page(limit=nil)
        return @per_page || 25 if limit.nil?
        @per_page = limit
        self
      end

      def paginate(opts={})
        opts      = opts.dup if Plucky.safe_duplication
        page      = opts.delete(:page)
        limit     = opts.delete(:per_page) || per_page
        total_entries = opts.delete(:total_entries)
        query     = clone.amend(opts)
        paginator = Pagination::Paginator.new(total_entries || query.count, page, limit)
        docs      = query.amend({
          :limit => paginator.limit,
          :skip  => paginator.skip,
        }).all

        Pagination::Collection.new(docs, paginator)
      end

      def find_each(opts={})
        query = clone.amend(opts)

        if block_given?
          enumerator = query.enumerator
          enumerator.each do |doc|
            yield doc
          end
          enumerator
        else
          query.enumerator
        end
      end

      def find_one(opts={})
        query = clone.amend(opts.merge(limit: -1))
        query.enumerator.first
      end

      # Returns a single document (or nil) when given a single id, and an Array
      # of documents when given several ids or any Enumerable of ids. A Hash is
      # an id (e.g. {:a => 1, :b => 2}), not an Enumerable of ids.
      def find(*ids)
        return nil if ids.empty?

        single_id_find = ids.size == 1 && !id_list?(ids[0])

        if single_id_find
          first(:_id => ids[0])
        else
          all(:_id => flatten_ids(ids))
        end
      end

      def all(opts={})
        [].tap do |docs|
          find_each(opts) {|doc| docs << doc }
        end
      end

      def last(opts={})
        clone.amend(opts).reverse.find_one
      end

      def remove(opts={}, driver_opts={})
        query = clone.amend(opts)
        query.collection.find(query.criteria_hash, driver_opts).delete_many
      end

      def count(opts={})
        query = clone.amend(opts)
        cursor = query.view
        cursor.count
      end

      def distinct(key, opts = {})
        query = clone.amend(opts)
        query.collection.find(query.criteria_hash, query.read_options).distinct(key)
      end

      def projection(*args)
        unless Plucky.safe_duplication
          return clone.tap { |query| query.options[:projection] = *args }
        end

        # The normalizer only splits a comma separated String outside of an Array
        list  = args.size == 1 && args.first.is_a?(String) && args.first.include?(',')
        value = list ? args.first : args
        clone.tap { |query| query.options[:projection] = value }
      end

      def ignore(*args)
        set_field_inclusion(args, 0)
      end

      def only(*args)
        set_field_inclusion(args, 1)
      end

      def limit(count=nil)
        clone.tap { |query| query.options[:limit] = count }
      end

      # Public: Force MongoDB to use a specific index.
      #
      # args - A String index name, a Hash index spec, or one or more field
      #        names (each ascending). nil clears the hint, and no arguments
      #        leaves it unchanged.
      #
      # Examples
      #
      #   query.hint("name_1")
      #   query.hint(:name => 1, :age => -1)
      #   query.hint(:name, :age) # same as :name => 1, :age => 1
      #   query.hint(nil)
      #
      # Returns a new Query.
      def hint(*args)
        return clone if args.empty?

        as_given = args.size == 1 && [NilClass, String, Hash].any? { |type| args.first.is_a?(type) }
        value    = as_given ? Plucky.copy_value(args.first) : Hash[args.map { |field| [field, 1] }]
        clone.tap { |query| query.options[:hint] = value }
      end

      # Public: Choose which members of a replica set the query can read from.
      #
      # preference - A Symbol mode (:primary, :primary_preferred, :secondary,
      #              :secondary_preferred or :nearest), or a Hash with a :mode
      #              and any other options the driver supports, such as
      #              :tag_sets. nil clears it, so that the read
      #              preference of the collection is used.
      #
      # Examples
      #
      #   query.read_preference(:secondary_preferred)
      #   query.read_preference(:mode => :secondary, :tag_sets => [{'dc' => 'syd'}])
      #   query.read_preference(nil)
      #
      # Returns a new Query.
      def read_preference(preference)
        value = Plucky.copy_value(preference)
        clone.tap { |query| query.options[:read] = value }
      end

      def reverse
        clone.tap do |query|
          sort = query[:sort]
          if sort.nil?
            query.options[:sort] = [[:_id, -1]]
          else
            query.options[:sort] = sort.map { |s| [s[0], -s[1]] }
          end
        end
      end

      def skip(count=nil)
        clone.tap { |query| query.options[:skip] = count }
      end

      def sort(*args)
        unless Plucky.safe_duplication
          return clone.tap { |query| query.options[:sort] = *args }
        end

        list  = args.size == 1 && args.first.is_a?(Array) && !sort_pairs?(args.first)
        value = list ? args.first : args
        clone.tap { |query| query.options[:sort] = value }
      end

      def where(hash={})
        clone.tap do |query|
          # the object ids are needed to convert the endpoints of Ranges
          criteria = CriteriaHash.new(hash, :object_ids => query.criteria.object_ids)
          query.criteria.merge!(criteria)
        end
      end

      def empty?
        count == 0
      end

      def exists?(query_options={})
        !only(:_id).find_one(query_options).nil?
      end

      alias_method :each,   :find_each
      alias_method :first,  :find_one
      alias_method :size,   :count
      alias_method :offset, :skip
      alias_method :order,  :sort
      alias_method :exist?, :exists?
      alias_method :filter, :where
      alias_method :to_a,   :all
      alias_method :fields, :projection
    end
    include DSL

    def update(document, driver_opts={})
      query = clone
      if driver_opts[:multi]
        query.collection.find(query.criteria_hash).update_many(document, driver_opts)
      else
        query.collection.find(query.criteria_hash).update_one(document, driver_opts)
      end
    end

    def insert(document_or_array, driver_opts={})
      query = clone

      if document_or_array.is_a?(Array)
        query.collection.insert_many(document_or_array, driver_opts)
      else
        query.collection.insert_one(document_or_array, driver_opts)
      end
    end

    def amend(opts={})
      opts.each { |key, value| self[key] = value }
      self
    end

    def [](key)
      key = symbolized_key(key)
      source = hash_for_key(key)
      source[key]
    end

    def []=(key, value)
      key = symbolized_key(key)
      source = hash_for_key(key)
      source[key] = value
    end

    def merge(other)
      clone.tap do |query|
        query.criteria.merge!(other.criteria)
        query.options.merge!(other.options)
      end
    end

    def to_hash
      criteria_hash.merge(options_hash)
    end

    def explain
      view.explain
    end

    def inspect
      as_nice_string = to_hash.collect do |key, value|
        " #{key}: #{value.inspect}"
      end.sort.join(",")
      "#<#{self.class}#{as_nice_string}>"
    end

    def criteria_hash
      @criteria.to_hash
    end

    def options_hash
      @options.to_hash
    end

    def view
      driver_opts = options_hash.dup
      driver_opts.delete :transformer
      driver_opts.delete :read
      driver_opts.merge!(read_options)

      @collection.find(criteria_hash, driver_opts)
    end

    def enumerator
      if transformer = options_hash[:transformer]
        Transformer.new(view, transformer).to_enum
      else
        view.to_enum
      end
    end

  protected

    # Private: The :read option in the form the driver expects, or an empty Hash
    # if there is no read preference.
    def read_options
      case read = options_hash[:read]
      when nil
        {}
      when Hash
        {:read => Mongo::ServerSelector.get(read)}
      when Symbol
        {:read => Mongo::ServerSelector.get(:mode => read)}
      else
        raise "Unexpected read options: #{read} - expected hash or symbol"
      end
    end

  private

    # Private
    def hash_for_key(key)
      options_key?(key) ? @options : @criteria
    end

    # Private
    def symbolized_key(key)
      if key.respond_to?(:to_sym)
        key.to_sym
      else
        key
      end
    end

    # Private
    def options_key?(key)
      OptionKeys.include?(key)
    end

    # Private: Is the value a list of ids, as opposed to a single id? Hashes are
    # Enumerable, but are valid (composite) ids.
    def id_list?(value)
      value.is_a?(Enumerable) && !value.is_a?(Hash)
    end

    # Private: Like Array#flatten, but for any (nested) list of ids
    def flatten_ids(ids)
      ids.flat_map { |id| id_list?(id) ? flatten_ids(id.to_a) : [id] }
    end

    # Private: Is the Array a flat list of fields and directions that makes up a
    # single sort piece (e.g. [:n, -1] or [:score, {:$meta => 'textScore'}]), as
    # opposed to a list of sort pieces (e.g. [:n.desc] or [[:n, -1], [:name, 1]])?
    #
    # [:n, :name] could be either, and is a field and its direction.
    #
    # Checked by structure, since Hash[[:n, -1]] returns {} instead of raising
    # an ArgumentError before Ruby 2.7.
    def sort_pairs?(array)
      nested = array.size == 1 && array.first.is_a?(Array) # [[[:n, -1], [:name, 1]]]
      pairs  = nested ? array.first : array.each_slice(2)
      pairs.all? { |pair| pair.is_a?(Array) && pair.size == 2 && sort_pair?(*pair) }
    end

    # Private
    def sort_pair?(field, direction)
      case field
        when nil, SymbolOperator, Array, Hash then false
        else !direction.is_a?(SymbolOperator) && !direction.is_a?(Array)
      end
    end

    # Private
    def set_field_inclusion(fields, value)
      fields_option = {}
      fields.each { |field| fields_option[symbolized_key(field)] = value }
      clone.tap { |query| query.options[:projection] = fields_option }
    end
  end
end
