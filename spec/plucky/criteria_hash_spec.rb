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
        copy[:$or].first[:n].should equal(original[:$or].first[:n])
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

    it "turns matching keys with simple values into array" do
      c1 = described_class.new(:foo => 'bar')
      c2 = described_class.new(:foo => 'baz')
      c1.merge(c2).source.should eq(:foo => {:$in => %w[bar baz]})
    end

    it "uniques matching key values" do
      c1 = described_class.new(:foo => 'bar')
      c2 = described_class.new(:foo => 'bar')
      c1.merge(c2).source.should eq(:foo => 'bar')
    end

    it "correctly merges arrays and non-arrays" do
      c1 = described_class.new(:foo => 'bar')
      c2 = described_class.new(:foo => %w[bar baz])
      c1.merge(c2).source.should eq(:foo => {:$in => %w[bar baz]})
      c2.merge(c1).source.should eq(:foo => {:$in => %w[bar baz]})
    end

    it "correctly merges two bson object ids" do
      id1 = BSON::ObjectId.new
      id2 = BSON::ObjectId.new
      c1 = described_class.new(:foo => id1)
      c2 = described_class.new(:foo => id2)
      c1.merge(c2).source.should eq(:foo => {:$in => [id1, id2]})
    end

    it "correctly merges array and an object id" do
      id1 = BSON::ObjectId.new
      id2 = BSON::ObjectId.new
      c1 = described_class.new(:foo => [id1])
      c2 = described_class.new(:foo => id2)
      c1.merge(c2).source.should eq(:foo => {:$in => [id1, id2]})
      c2.merge(c1).source.should eq(:foo => {:$in => [id1, id2]})
    end

    it "is able to merge two modifier hashes" do
      c1 = described_class.new(:$in => [1, 2])
      c2 = described_class.new(:$in => [2, 3])
      c1.merge(c2).source.should eq(:$in => [1, 2, 3])
    end

    it "is able to merge two modifier hashes with hash values" do
      c1 = described_class.new(:arr => {:$elemMatch => {:foo => 'bar'}})
      c2 = described_class.new(:arr => {:$elemMatch => {:omg => 'ponies'}})
      c1.merge(c2).source.should eq(:arr => {:$elemMatch => {:foo => 'bar', :omg => 'ponies'}})
    end

    it "merges matching keys with a single modifier" do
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

    it "merges two hashes with the same key, but different values with $in" do
      c1 = described_class.new(:foo => false)
      c2 = described_class.new(:foo => true)
      c1.merge(c2).source.should == { :foo => { :'$in' => [false, true] } }
    end

    it "merges two hashes with different keys and different values properly" do
      c1 = described_class.new(:foo => 1)
      c2 = described_class.new(:bar => 2)
      c1.merge(c2).source.should == { :foo => 1, :bar => 2 }
    end

    it "merges two sets" do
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
  end

  context "#merge!" do
    it "updates mergee" do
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
