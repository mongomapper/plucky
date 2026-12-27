require 'helper'

describe Plucky::CriteriaHash do
  context "#initialize_copy" do
    before do
      @original = described_class.new({
        :comments => {:_id => 1}, :tags => ['mongo', 'ruby'],
      }, :object_ids => [:_id])
      @cloned   = @original.clone
    end

    it "duplicates source hash" do
      @cloned.source.should_not equal(@original.source)
    end

    it "duplicates options hash" do
      @cloned.options.should_not equal(@original.options)
    end

    it "clones duplicable? values" do
      @cloned[:comments].should_not equal(@original[:comments])
      @cloned[:tags].should_not equal(@original[:tags])
    end

    it "duplicates object ids", :safe_duplication => true do
      @cloned.object_ids << :room_id
      @original.object_ids.should == [:_id]
    end

    it "normalizes with its own object ids", :safe_duplication => true do
      id = BSON::ObjectId.new
      @original[:_id] = id.to_s # memoizes the normalizer
      cloned = @original.clone
      cloned.object_ids = [:room_id]
      cloned[:room_id] = id.to_s
      cloned[:room_id].should == id
    end

    it "duplicates deeply nested arrays and hashes", :safe_duplication => true do
      original = described_class.new(:a => {:$elemMatch => {:b => {:$in => [[1], 2]}}})
      cloned   = original.clone
      cloned[:a][:$elemMatch][:b][:$in][0] << 99
      cloned[:a][:$elemMatch][:c] = 1
      original.source.should == {:a => {:$elemMatch => {:b => {:$in => [[1], 2]}}}}
    end

    it "does not change normalized values", :safe_duplication => true do
      original = described_class.new({
        :n.in => [1, 2], :tags => ['a'], :empty => [], :none => nil, :sym => :foo,
        :num => 1, :name => /a/i, :at => Time.now, :_id => BSON::ObjectId.new.to_s,
        :$or  => [{:n => [1]}, {:$and => [{:n.gt => 1}, {:m => 2}]}],
        :$and => [{:n => 1}],
      }, :object_ids => [:_id])
      original.clone.source.should == original.source
    end

    it "leaves objects that cannot be cloned alone", :safe_duplication => true do
      uncloneable = Class.new {
        def initialize_copy(other)
          raise TypeError, "can't clone"
        end
      }.new
      original = described_class.new(:foo => uncloneable, :bar => {:$in => [uncloneable]})
      cloned   = original.clone
      cloned[:foo].should equal(uncloneable)
      cloned[:bar][:$in].first.should equal(uncloneable)
    end
  end

  context "#initialize_copy without safe_duplication" do
    it "shares object ids" do
      original = described_class.new({}, :object_ids => [:_id])
      cloned   = original.clone
      cloned.object_ids.should equal(original.object_ids)
      cloned.object_ids << :room_id
      original.object_ids.should == [:_id, :room_id]
    end

    it "keeps normalizing with the object ids of the original" do
      id = BSON::ObjectId.new
      original = described_class.new({:_id => id.to_s}, :object_ids => [:_id])
      cloned   = original.clone
      cloned.object_ids = [:room_id]
      cloned[:room_id]  = id.to_s
      cloned[:room_id].should == id.to_s
    end

    it "shares nested arrays and hashes" do
      original = described_class.new(:n => {:$in => [1]}, :$or => [{:n => [1]}])
      [original.dup, original.clone].each do |copy|
        copy[:n][:$in].should equal(original[:n][:$in])
        # $or clauses are rebuilt when copied, so they are not shared
        copy[:$or].first[:n].should_not equal(original[:$or].first[:n])
      end
    end

    it "raises for objects that cannot be cloned" do
      uncloneable = Class.new {
        def initialize_copy(other)
          raise TypeError, "can't clone"
        end
      }.new
      original = described_class.new(:foo => uncloneable)
      lambda { original.clone }.should raise_error(TypeError, "can't clone")
    end
  end

  context "#object_ids=" do
    it "works with array" do
      criteria = described_class.new
      criteria.object_ids = [:_id]
      criteria.object_ids.should == [:_id]
    end

    it "flattens multi-dimensional array" do
      criteria = described_class.new
      criteria.object_ids = [[:_id]]
      criteria.object_ids.should == [:_id]
    end

    it "raises argument error if not array" do
      lambda { described_class.new.object_ids = {} }.should raise_error(ArgumentError)
      lambda { described_class.new.object_ids = nil }.should raise_error(ArgumentError)
      lambda { described_class.new.object_ids = 'foo' }.should raise_error(ArgumentError)
    end
  end

  context "#[]=" do
    context "with key and value" do
      let(:key_normalizer)   { lambda { |*args| :normalized_key    } }
      let(:value_normalizer) { lambda { |*args| 'normalized_value' } }

      it "sets normalized key to normalized value in source" do
        criteria = described_class.new({}, :value_normalizer => value_normalizer, :key_normalizer => key_normalizer)
        criteria[:foo] = 'bar'
        criteria.source[:normalized_key].should eq('normalized_value')
      end
    end

    context "with conditions" do
      it "sets each of conditions keys in source" do
        criteria = described_class.new
        criteria[:conditions] = {:_id => 'john', :foo => 'bar'}
        criteria.source[:_id].should eq('john')
        criteria.source[:foo].should eq('bar')
      end
    end

    context "with symbol operators" do
      it "sets nests key with operator and value" do
        criteria = described_class.new
        criteria[:age.gt] = 20
        criteria[:age.lt] = 10
        criteria.source[:age].should eq({:$gt => 20, :$lt => 10})
      end
    end
  end

  context "#merge" do
    it "works when no keys match" do
      c1 = described_class.new(:foo => 'bar')
      c2 = described_class.new(:baz => 'wick')
      c1.merge(c2).source.should eq(:foo => 'bar', :baz => 'wick')
    end

    it "turns matching keys with simple values into array", :and_on_key_conflict => false do
      c1 = described_class.new(:foo => 'bar')
      c2 = described_class.new(:foo => 'baz')
      c1.merge(c2).source.should eq(:foo => {:$in => %w[bar baz]})
    end

    it "uniques matching key values" do
      c1 = described_class.new(:foo => 'bar')
      c2 = described_class.new(:foo => 'bar')
      c1.merge(c2).source.should eq(:foo => 'bar')
    end

    it "correctly merges arrays and non-arrays", :and_on_key_conflict => false do
      c1 = described_class.new(:foo => 'bar')
      c2 = described_class.new(:foo => %w[bar baz])
      c1.merge(c2).source.should eq(:foo => {:$in => %w[bar baz]})
      c2.merge(c1).source.should eq(:foo => {:$in => %w[bar baz]})
    end

    it "correctly merges two bson object ids", :and_on_key_conflict => false do
      id1 = BSON::ObjectId.new
      id2 = BSON::ObjectId.new
      c1 = described_class.new(:foo => id1)
      c2 = described_class.new(:foo => id2)
      c1.merge(c2).source.should eq(:foo => {:$in => [id1, id2]})
    end

    it "correctly merges array and an object id", :and_on_key_conflict => false do
      id1 = BSON::ObjectId.new
      id2 = BSON::ObjectId.new
      c1 = described_class.new(:foo => [id1])
      c2 = described_class.new(:foo => id2)
      c1.merge(c2).source.should eq(:foo => {:$in => [id1, id2]})
      c2.merge(c1).source.should eq(:foo => {:$in => [id1, id2]})
    end

    it "is able to merge two modifier hashes", :and_on_key_conflict => false do
      c1 = described_class.new(:$in => [1, 2])
      c2 = described_class.new(:$in => [2, 3])
      c1.merge(c2).source.should eq(:$in => [1, 2, 3])
    end

    it "is able to merge two modifier hashes with hash values", :and_on_key_conflict => false do
      c1 = described_class.new(:arr => {:$elemMatch => {:foo => 'bar'}})
      c2 = described_class.new(:arr => {:$elemMatch => {:omg => 'ponies'}})
      c1.merge(c2).source.should eq(:arr => {:$elemMatch => {:foo => 'bar', :omg => 'ponies'}})
    end

    it "merges matching keys with a single modifier", :and_on_key_conflict => false do
      c1 = described_class.new(:foo => {:$in => [1, 2, 3]})
      c2 = described_class.new(:foo => {:$in => [1, 4, 5]})
      c1.merge(c2).source.should eq(:foo => {:$in => [1, 2, 3, 4, 5]})
    end

    it "merges matching keys with multiple modifiers" do
      c1 = described_class.new(:foo => {:$in => [1, 2, 3]})
      c2 = described_class.new(:foo => {:$all => [1, 4, 5]})
      c1.merge(c2).source.should eq(:foo => {:$in => [1, 2, 3], :$all => [1, 4, 5]})
    end

    it "does not update mergee" do
      c1 = described_class.new(:foo => 'bar')
      c2 = described_class.new(:foo => 'baz')
      c1.merge(c2).should_not equal(c1)
      c1[:foo].should == 'bar'
    end

    it "merges two hashes with the same key, but nil values as nil" do
      c1 = described_class.new(:foo => nil)
      c2 = described_class.new(:foo => nil)
      c1.merge(c2).source.should == { :foo => nil }
    end

    it "merges two hashes with the same key, but false values as false" do
      c1 = described_class.new(:foo => false)
      c2 = described_class.new(:foo => false)
      c1.merge(c2).source.should == { :foo => false }
    end

    it "merges two hashes with the same key, but different values with $in", :and_on_key_conflict => false do
      c1 = described_class.new(:foo => false)
      c2 = described_class.new(:foo => true)
      c1.merge(c2).source.should == { :foo => { :'$in' => [false, true] } }
    end

    it "merges two hashes with different keys and different values properly" do
      c1 = described_class.new(:foo => 1)
      c2 = described_class.new(:bar => 2)
      c1.merge(c2).source.should == { :foo => 1, :bar => 2 }
    end

    it "merges two sets", :and_on_key_conflict => false do
      c1 = described_class.new(:foo => Set.new([1, 2]))
      c2 = described_class.new(:foo => Set.new([2, 3]))
      c1.merge(c2).source.should == { :foo => { :'$in' => [1,2,3] } }
    end

    context "given multiple $or clauses" do
      before do
        @c1 = described_class.new(:$or => [{:a => 1}, {:b => 2}])
        @c2 = described_class.new(:$or => [{:a => 3}, {:b => 4}])
        @c3 = described_class.new(:$or => [{:a => 4}, {:b => 4}])
      end

      it "merges two $ors into a compound $and" do
        merged = @c1.merge(@c2)
        merged[:$and].should == [
          {:$or => [{:a => 1}, {:b => 2}]},
          {:$or => [{:a => 3}, {:b => 4}]}
        ]
      end

      it "merges an $and and a $or into a compound $and" do
        merged = @c1.merge(@c2).merge(@c3)
        merged[:$and].should == [
          {:$or => [{:a => 1}, {:b => 2}]},
          {:$or => [{:a => 3}, {:b => 4}]},
          {:$or => [{:a => 4}, {:b => 4}]}
        ]
      end

      it "merges an $or and an $and into a compound $and" do
        merged = @c3.merge @c1.merge(@c2)
        merged[:$and].should == [
          {:$or => [{:a => 1}, {:b => 2}]},
          {:$or => [{:a => 3}, {:b => 4}]},
          {:$or => [{:a => 4}, {:b => 4}]}
        ]
      end
    end

    context "with conditions on the same field", :and_on_key_conflict => false do
      def merge(*conditions)
        conditions.map { |c| described_class.new(:foo => c) }.inject(:merge).source
      end

      def both(*conditions)
        {:$and => conditions.map { |c| {:foo => c} }}
      end

      {
        "$nin and a value"           => [{:$nin => %w[a]}, 'c'],
        "$nin and nil"               => [{:$nin => %w[a]}, nil],
        "$nin and false"             => [{:$nin => %w[a]}, false],
        "$ne and a value"            => [{:$ne => 1}, 2],
        "$gt and a value"            => [{:$gt => 1}, 2],
        "$all and a value"           => [{:$all => [1, 2]}, 3],
        "$eq and a value"            => [{:$eq => 1}, 2],
        "$not and a value"           => [{:$not => {:$gt => 1}}, 0],
        "different $gt"              => [{:$gt => 1}, {:$gt => 5}],
        "different $ne"              => [{:$ne => 1}, {:$ne => 2}],
        "different $eq"              => [{:$eq => 1}, {:$eq => 2}],
        "different $regex"           => [{:$regex => 'a'}, {:$regex => 'b', :$options => 'i'}],
        "different $not"             => [{:$not => {:$gt => 5}}, {:$not => {:$lt => 1}}],
        "partly conflicting ranges"  => [{:$gt => 1, :$lt => 9}, {:$gt => 5}],
        "an empty $all"              => [{:$all => []}, {:$all => [1]}],
        "$elemMatch on same field"   => [{:$elemMatch => {:a => 1}}, {:$elemMatch => {:a => 2}}],
        "$elemMatch with operators"  => [{:$elemMatch => {:$gt => 5}}, {:$elemMatch => {:$lt => 1}}],
        "a document and a value"     => [{:a => 1}, 2],
        "conflicting documents"      => [{:a => 1}, {:a => 2}],
      }.each do |description, (one, two)|
        it "keeps both conditions for #{description}" do
          merge(one, two).should == both(one, two)
          merge(two, one).should == both(two, one)
        end
      end

      it "unions $nin" do
        merge({:$nin => [1, 2]}, {:$nin => [2, 3]}).should == {:foo => {:$nin => [1, 2, 3]}}
      end

      it "unions $all" do
        merge({:$all => [1, 2]}, {:$all => [2, 3]}).should == {:foo => {:$all => [1, 2, 3]}}
      end

      it "keeps different operators side by side" do
        merge({:$gt => 1}, {:$lte => 5}).should == {:foo => {:$gt => 1, :$lte => 5}}
        merge({:$in => [1, 2]}, {:$nin => [2]}).should == {:foo => {:$in => [1, 2], :$nin => [2]}}
        merge({:$gt => 1}, {:$ne => 5}).should == {:foo => {:$gt => 1, :$ne => 5}}
      end

      it "does not repeat identical operators" do
        merge({:$gt => 1, :$lt => 5}, {:$gt => 1}).should == {:foo => {:$gt => 1, :$lt => 5}}
      end

      it "adds values to $in and keeps the other operators" do
        merge({:$gt => 0, :$in => [1]}, 2).should == {:foo => {:$gt => 0, :$in => [1, 2]}}
      end

      it "combines string and symbol operators" do
        merge({'$nin' => [1]}, {:$nin => [2]}).should == {:foo => {:$nin => [1, 2]}}
        merge({'$in' => [1]}, 2).should == {:foo => {:$in => [1, 2]}}
        merge({'$nin' => [1]}, 2).should == both({'$nin' => [1]}, 2)
      end

      it "works with repeated merges" do
        merge({:$nin => [1]}, 4, {:$gt => 2}, {:$gt => 3}).should ==
          both({:$nin => [1]}, 4, {:$gt => 2}, {:$gt => 3})
      end

      it "works when followed by a condition on another field" do
        c1 = described_class.new(:foo => {:$nin => [1]})
        c2 = described_class.new(:foo => 4)
        c3 = described_class.new(:bar => 5)
        c1.merge(c2).merge(c3).source.should == {:bar => 5}.merge(both({:$nin => [1]}, 4))
      end

      it "does not repeat conditions that were merged before" do
        c1 = described_class.new(:foo => {:$nin => [1]})
        merged = c1.merge(described_class.new(:foo => 4))
        c1.merge(merged).should == merged
        merged.merge(c1).should == merged
        merged.merge(merged).should == merged
      end
    end

    context "with top level operators" do
      it "appends to an existing $and" do
        c1 = described_class.new(:$and => [{:a => 1}], :foo => {:$nin => [1]})
        c2 = described_class.new(:foo => 4)
        c1.merge(c2).source.should == {:$and => [{:a => 1}, {:foo => {:$nin => [1]}}, {:foo => 4}]}
        c2.merge(c1).source.should == {:$and => [{:a => 1}, {:foo => 4}, {:foo => {:$nin => [1]}}]}
      end

      it "concatenates $and" do
        c1 = described_class.new(:$and => [{:a => 1}])
        c2 = described_class.new(:$and => [{:b => 2}])
        c1.merge(c2).source.should == {:$and => [{:a => 1}, {:b => 2}]}
      end

      it "concatenates $nor" do
        c1 = described_class.new(:$nor => [{:a => 1}])
        c2 = described_class.new(:$nor => [{:b => 2}])
        c1.merge(c2).source.should == {:$nor => [{:a => 1}, {:b => 2}]}
      end

      it "keeps $or next to conflicting conditions" do
        c1 = described_class.new(:$or => [{:a => 1}, {:b => 2}], :foo => {:$nin => [1]})
        c2 = described_class.new(:foo => 4)
        c1.merge(c2).source.should == {
          :$or  => [{:a => 1}, {:b => 2}],
          :$and => [{:foo => {:$nin => [1]}}, {:foo => 4}],
        }
      end
    end

    it "does not modify either side", :and_on_key_conflict => false do
      build = lambda do
        [
          described_class.new(:a => {:$nin => [1]}, :b => [1], :c => [], :$or => [{:x => 1}], :$and => [{:y => 1}]),
          described_class.new(:a => 4, :b => 2, :c => 3, :$or => [{:x => 2}], :$and => [{:$or => [{:z => 1}]}]),
        ]
      end
      c1, c2 = build.call
      c1.merge(c2)
      c2.merge(c1)
      [c1, c2].map(&:source).should == build.call.map(&:source)
    end

    it "matches the documents matched by both sides", :and_on_key_conflict => false do
      collection = DB['criteria']
      collection.insert_many([
        nil, 0, 1, 2, 3, 4, 5, [], [1], [1, 2], [1, 5], [0, 5], [2, 3, 4],
      ].each_with_index.map { |foo, i| {:_id => i, :foo => foo} })
      ids = lambda { |criteria| collection.find(criteria.to_hash).map { |doc| doc['_id'] }.sort }

      # values and $in are only combined with other operators, as they are ORed
      # with each other
      operators = [
        {:$nin => [1]}, {:$nin => [2, 4]}, {:$ne => 1}, {:$ne => 3}, {:$gt => 1}, {:$gt => 3}, {:$lt => 3},
        {:$all => [1]}, {:$all => [1, 5]}, {:$all => []}, {:$eq => 1}, {:$eq => 2}, {:$not => {:$gt => 3}},
        {:$not => {:$lt => 2}}, {:$elemMatch => {:$gt => 3}}, {:$elemMatch => {:$lt => 2}}, {:$exists => true},
      ]
      pairs = operators.product(operators + [nil, 1, 4, [1, 2]])

      (pairs + pairs.map(&:reverse)).each do |pair|
        c1, c2 = pair.map { |condition| described_class.new(:foo => condition) }
        [pair, ids.call(c1.merge(c2))].should == [pair, ids.call(c1) & ids.call(c2)]
      end
    end
  end

  context "#merge with conditions on the same field, with and_on_key_conflict", :and_on_key_conflict => true do
    def merge(*conditions)
      conditions.map { |c| described_class.new(:foo => c) }.inject(:merge).source
    end

    def both(*conditions)
      {:$and => conditions.map { |c| {:foo => c} }}
    end

    id1, id2 = BSON::ObjectId.new, BSON::ObjectId.new

    {
      "values"                              => [1, 2],
      "true and false"                      => [true, false],
      "nil and a value"                     => [nil, 1],
      "object ids"                          => [id1, id2],
      "regexes"                             => [/a/, /b/],
      "$in"                                 => [{:$in => [1, 2]}, {:$in => [2, 3]}],
      "$in without common values"           => [{:$in => [1]}, {:$in => [2]}],
      "an empty $in"                        => [{:$in => []}, {:$in => [1]}],
      "$in and a value it includes"         => [{:$in => [1, 2]}, 1],
      "$in and a value it does not include" => [{:$in => [1, 2]}, 3],
      "$in and nil"                         => [{:$in => [1, 2]}, nil],
      "$in and an object id"                => [{:$in => [id1]}, id2],
      "$in with other operators"            => [{:$in => [1, 2], :$gt => 0}, {:$in => [2, 3]}],
      "a value and $in with others"         => [{:$in => [1, 2], :$gt => 0}, 2],
      "string and symbol operators"         => [{'$in' => [1]}, {:$in => [2]}],
      "an empty array and a value"          => [[], 1],
      "a range and a value"                 => [{:$gte => 1, :$lte => 3}, 2],
      "$nin and a value"                    => [{:$nin => [1]}, 2],
      "documents without common fields"     => [{:a => 1}, {:b => 2}],
      "a document and a value"              => [{:a => 1}, 2],
      "a document and $in"                  => [{:a => 1}, {:$in => [2]}],
      "$elemMatch without common fields"    => [{:$elemMatch => {:a => 1}}, {:$elemMatch => {:b => 2}}],
      "the same $regex, other $options"     => [{:$regex => 'a'}, {:$regex => 'a', :$options => 'i'}],
    }.each do |description, (one, two)|
      it "keeps both conditions for #{description}" do
        merge(one, two).should == both(one, two)
        merge(two, one).should == both(two, one)
      end
    end

    it "keeps both conditions for arrays, sets and symbol operators" do
      expected = both({:$in => [1, 2]}, {:$in => [2, 3]})
      merge([1, 2], [2, 3]).should == expected
      merge(Set[1, 2], Set[2, 3]).should == expected
      c1 = described_class.new(:foo.in => [1, 2])
      c2 = described_class.new(:foo.in => [2, 3])
      c1.merge(c2).source.should == expected
      c1.merge(described_class.new(:foo => 2)).source.should == both({:$in => [1, 2]}, 2)
    end

    it "keeps identical conditions as a single condition" do
      [1, nil, false, [1, 2], [], {:$in => [1]}, {:a => 1}, {:$regex => 'a', :$options => 'i'}].each do |condition|
        merge(condition, condition).should == described_class.new(:foo => condition).source
      end
    end

    it "still combines operators when that means the same" do
      merge({:$nin => [1, 2]}, {:$nin => [2, 3]}).should == {:foo => {:$nin => [1, 2, 3]}}
      merge({:$all => [1, 2]}, {:$all => [2, 3]}).should == {:foo => {:$all => [1, 2, 3]}}
      merge({:$gt => 1}, {:$lte => 5}).should == {:foo => {:$gt => 1, :$lte => 5}}
      merge({:$in => [1, 2]}, {:$nin => [2]}).should == {:foo => {:$in => [1, 2], :$nin => [2]}}
      merge({:$regex => 'a'}, {:$options => 'i'}).should == {:foo => {:$regex => 'a', :$options => 'i'}}
    end

    it "keeps every condition of repeated merges" do
      # the third does not conflict with a top level condition, so it can stay
      merge(1, 2, 3).should == {:foo => 3}.merge(both(1, 2))
      merge(1, 2, 3, 4).should == both(1, 2, 3, 4)
      merge([1, 2], [2, 3], 2, {:$gt => 1}).should == both({:$in => [1, 2]}, {:$in => [2, 3]}, 2, {:$gt => 1})
    end

    it "does not repeat conditions that were merged before" do
      merge(1, 2, 1).should == both(1, 2)
      c1     = described_class.new(:foo => 1)
      merged = c1.merge(described_class.new(:foo => 2))
      c1.merge(merged).should == merged
      merged.merge(c1).should == merged
      merged.merge(merged).should == merged
    end

    it "does not affect conditions on other fields" do
      c1 = described_class.new(:foo => 1, :bar => 1)
      c2 = described_class.new(:foo => 2, :baz => [2])
      c1.merge(c2).source.should == {:bar => 1, :baz => {:$in => [2]}}.merge(both(1, 2))
    end

    it "appends to an existing $and" do
      c1 = described_class.new(:$and => [{:a => 1}], :foo => 1)
      c2 = described_class.new(:$and => [{:b => 1}], :foo => 2)
      c1.merge(c2).source.should == {:$and => [{:a => 1}, {:b => 1}, {:foo => 1}, {:foo => 2}]}
    end

    it "keeps a single $or next to $and" do
      c1 = described_class.new(:$or => [{:a => 1}, {:b => 2}], :foo => 1)
      c2 = described_class.new(:foo => 2)
      c1.merge(c2).source.should == {:$or => [{:a => 1}, {:b => 2}]}.merge(both(1, 2))
    end

    it "moves multiple $or to $and" do
      c1 = described_class.new(:$or => [{:a => 1}], :foo => 1)
      c2 = described_class.new(:$or => [{:a => 2}], :foo => 2)
      c1.merge(c2).source.should == {:$and => [{:$or => [{:a => 1}]}, {:$or => [{:a => 2}]}, {:foo => 1}, {:foo => 2}]}
    end

    it "concatenates $nor" do
      c1 = described_class.new(:$nor => [{:a => 1}])
      c2 = described_class.new(:$nor => [{:a => 2}])
      c1.merge(c2).source.should == {:$nor => [{:a => 1}, {:a => 2}]}
    end

    it "does not modify either side" do
      build = lambda do
        [
          described_class.new(:a => 1, :b => [1], :c => {:$in => [1], :$gt => 0}, :$or => [{:x => 1}], :$and => [{:y => 1}]),
          described_class.new(:a => 2, :b => [2], :c => 3, :$or => [{:x => 2}], :$and => [{:y => 2}]),
        ]
      end
      c1, c2 = build.call
      c1.merge(c2)
      c2.merge(c1)
      c1.dup.merge!(c2)
      [c1, c2].map(&:source).should == build.call.map(&:source)
    end

    it "updates self with merge! and converts object ids" do
      c1 = described_class.new({:_id => id1.to_s}, :object_ids => [:_id])
      c1.merge!(described_class.new(:_id => [id1.to_s, id2.to_s])).should equal(c1)
      c1.source.should == {:$and => [{:_id => id1}, {:_id => {:$in => [id1, id2]}}]}
      c1.should_not be_simple
    end

    it "matches the documents matched by every side" do
      collection = DB['criteria']
      collection.insert_many([
        nil, 0, 1, 2, 3, 4, 5, [], [1], [1, 2], [1, 5], [0, 5], [2, 3, 4], 'a', 'A', %w[a A],
        {:a => 1}, {:b => 2}, {:a => 1, :b => 2}, [{:a => 1}, {:b => 2}], [{:a => 1, :b => 2}],
      ].each_with_index.map { |foo, i| {:_id => i, :foo => foo} } + [{:_id => 100}])
      ids = lambda { |criteria| collection.find(criteria.to_hash).map { |doc| doc['_id'] }.sort }

      conditions = [
        nil, 1, 2, 5, 'a', /a/i, [], [1, 2], [2, 3], [nil, 1], {:$in => []}, {:$in => [1, 5], :$gt => 1},
        1..3, 2...5, {:$gt => 1}, {:$lt => 3}, {:$eq => 1}, {:$ne => 1}, {:$nin => [1]}, {:$nin => [2, 4]},
        {:$all => [1]}, {:$all => [1, 5]}, {:$all => []}, {:$exists => true}, {:$not => {:$gt => 3}},
        {:$regex => 'a'}, {:$regex => 'a', :$options => 'i'}, {:a => 1}, {:b => 2}, {:a => 1, :b => 2},
        {:$elemMatch => {:$gt => 3}}, {:$elemMatch => {:a => 1}}, {:$elemMatch => {:b => 2}},
      ].map { |condition| described_class.new(:foo => condition) }
      matching = conditions.map { |criteria| [criteria, ids.call(criteria)] }

      matching.product(matching) do |(c1, ids1), (c2, ids2)|
        [c1, c2, ids.call(c1.merge(c2))].should == [c1, c2, ids1 & ids2]
      end

      # every combination of three is a lot of queries, so use some of each
      some = matching.each_slice(3).map(&:first)
      some.product(some, some) do |(c1, ids1), (c2, ids2), (c3, ids3)|
        expected = [c1, c2, c3, ids1 & ids2 & ids3]
        [c1, c2, c3, ids.call(c1.merge(c2).merge(c3))].should == expected
        [c1, c2, c3, ids.call(c1.merge(c2.merge(c3)))].should == expected
      end
    end
  end

  context "#merge!" do
    it "replaces conditions moved to $and" do
      c1 = described_class.new(:foo => {:$nin => [1]})
      c1.merge!(described_class.new(:foo => 4))
      c1.source.should == {:$and => [{:foo => {:$nin => [1]}}, {:foo => 4}]}
    end

    it "does not modify the other side when converting object ids" do
      id = BSON::ObjectId.new
      c1 = described_class.new({}, :object_ids => [:_id])
      c2 = described_class.new(:_id => {:$nin => [id.to_s]})
      c1.merge!(c2)
      c1[:_id].should == {:$nin => [id]}
      c2[:_id].should == {:$nin => [id.to_s]}
    end

    it "converts object ids of conditions moved to $and" do
      id1, id2 = BSON::ObjectId.new, BSON::ObjectId.new
      c1 = described_class.new({:_id => {:$nin => [id1.to_s]}}, :object_ids => [:_id])
      c1.merge!(described_class.new(:_id => id2.to_s))
      c1.source.should == {:$and => [{:_id => {:$nin => [id1]}}, {:_id => id2}]}
    end

    it "updates mergee", :and_on_key_conflict => false do
      c1 = described_class.new(:foo => 'bar')
      c2 = described_class.new(:foo => 'baz')
      c1.merge!(c2).should equal(c1)
      c1[:foo].should == {:$in => ['bar', 'baz']}
    end
  end

  context "#simple?" do
    it "returns true if only filtering by _id" do
      described_class.new(:_id => 'id').should be_simple
    end

    it "returns true if only filtering by Sci" do
      described_class.new(:_id => 'id', :_type => 'Foo').should be_simple
      described_class.new(:_type => 'Foo', :_id => 'id').should be_simple # reverse order
    end

    it "returns false if querying by more than max number of simple keys" do
      described_class.new(:one => 1, :two => 2, :three => 3).should_not be_simple
    end

    it "returns false if querying by anthing other than _id/Sci" do
      described_class.new(:foo => 'bar').should_not be_simple
    end

    it "returns false if querying only by _type" do
      described_class.new(:_type => 'Foo').should_not be_simple
    end
  end
end
