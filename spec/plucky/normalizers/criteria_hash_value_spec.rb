require 'helper'

describe Plucky::Normalizers::CriteriaHashValue do
  let(:criteria_hash) { Plucky::CriteriaHash.new }

  subject {
    described_class.new(criteria_hash)
  }

  context "with a string" do
    it "leaves string values for string keys alone" do
      subject.call(:foo, :foo, 'bar').should eq('bar')
    end

    context "that is actually an object id" do
      it "converts string values to object ids for object id keys" do
        criteria_hash.object_ids = [:_id]
        id = BSON::ObjectId.new
        subject.call(:_id, :_id, id.to_s).should eq(id)
      end
    end
  end

  context "with a time" do
    it "converts times to utc" do
      time = Time.now
      actual = time
      expected = time.utc
      result = subject.call(:foo, :foo, actual)
      result.should be_utc
      result.should eq(expected)
    end

    it "leaves utc times alone" do
      time = Time.now
      actual = time.utc
      expected = time.utc
      result = subject.call(:foo, :foo, actual)
      result.should be_utc
      result.should eq(expected)
    end
  end

  context "with a non-utc time", :safe_duplication => true do
    let(:time) { Time.new(2020, 1, 1, 0, 0, 0, "+05:00") }

    it "does not change the original" do
      result = subject.call(:foo, :foo, time)
      result.should be_utc
      result.should eq(time)
      result.should_not equal(time)
      time.utc_offset.should == 18000
    end

    it "works with frozen times" do
      result = subject.call(:foo, :foo, time.freeze)
      result.should be_utc
      result.should eq(time)
    end

    it "does not change times in nested clauses" do
      result = subject.call(:$or, :$or, [{:at => time}])
      result.first[:at].should be_utc
      result.should eq([{:at => time}])
      time.utc_offset.should == 18000
    end

    it "does not change times in arrays" do
      subject.call(:foo, :foo, [time]).should eq({:$in => [time]})
      time.utc_offset.should == 18000
    end
  end

  context "with a non-utc time, without safe_duplication" do
    let(:time) { Time.new(2020, 1, 1, 0, 0, 0, "+05:00") }

    it "converts the original to utc" do
      subject.call(:foo, :foo, time).should equal(time)
      time.should be_utc
    end

    it "raises with frozen times" do
      lambda { subject.call(:foo, :foo, time.freeze) }.should raise_error(RuntimeError) # FrozenError (a RuntimeError) since Ruby 2.5
    end

    it "converts times in nested clauses" do
      subject.call(:$or, :$or, [{:at => time}]).first[:at].should equal(time)
      time.should be_utc
    end
  end

  context "with an array, without safe_duplication" do
    it "stores the original array" do
      actual = [[1, 2]]
      subject.call(:foo, :foo, actual)[:$in].should equal(actual)
      subject.call(:foo, :$in, actual).should equal(actual)
    end
  end

  context "with an array" do
    it "does not store the original array", :safe_duplication => true do
      actual = [1, 2]
      in_result       = subject.call(:foo, :foo, actual)
      operator_result = subject.call(:foo, :$in, actual)
      actual << 3
      in_result.should eq({:$in => [1, 2]})
      operator_result.should eq([1, 2])
    end

    it "does not store original arrays nested in the array", :safe_duplication => true do
      actual = [[1, 2]]
      result = subject.call(:foo, :$in, actual)
      actual.first << 3
      result.should eq([[1, 2]])
    end

    it "defaults to $in" do
      actual = [1,2,3]
      expected = {:$in => [1,2,3]}
      subject.call(:foo, :foo, actual).should eq(expected)
    end

    it "does not double up $in" do
      actual = [1, 2, 3]
      expected = [1, 2, 3]
      subject.call(:$in, :$in, actual).should eq(expected)
    end

    it "uses existing modifier if present" do
      actual = {'$all' => [1,2,3]}
      expected = {'$all' => [1,2,3]}
      subject.call(:foo, :foo, actual).should eq(expected)

      actual = {'$any' => [1,2,3]}
      expected = {'$any' => [1,2,3]}
      subject.call(:foo, :foo, actual).should eq(expected)
    end

    it "does not turn value to $in with an empty array value" do
      actual = []
      expected = []
      subject.call(:foo, :foo, actual).should eq(expected)
    end

    it "does not turn value to $in with $or key" do
      actual = [{:numbers => 1}, {:numbers => 2}]
      expected = [{:numbers => 1}, {:numbers => 2}]
      subject.call(:$or, :$or, actual).should eq(expected)
    end

    it "does not turn value to $in with $and key" do
      actual = [{:numbers => 1}, {:numbers => 2}]
      expected = [{:numbers => 1}, {:numbers => 2}]
      subject.call(:$and, :$and, actual).should eq(expected)
    end

    it "does not turn value to $in with $nor key" do
      actual = [{:numbers => 1}, {:numbers => 2}]
      expected = [{:numbers => 1}, {:numbers => 2}]
      subject.call(:$nor, :$nor, actual).should eq(expected)
    end

    it "defaults to $in even with ObjectId keys" do
      actual = [1,2,3]
      expected = {:$in => [1,2,3]}
      criteria_hash.object_ids = [:mistake_id]
      subject.call(:mistake_id, :mistake_id, actual).should eq(expected)
    end
  end

  context "with a set" do
    it "defaults to $in and convert to array" do
      actual = [1,2,3].to_set
      expected = {:$in => [1,2,3]}
      subject.call(:numbers, :numbers, actual).should eq(expected)
    end

    it "uses existing modifier if present and convert to array" do
      actual = {'$all' => [1,2,3].to_set}
      expected = {'$all' => [1,2,3]}
      subject.call(:foo, :foo, actual).should eq(expected)

      actual = {'$any' => [1,2,3].to_set}
      expected = {'$any' => [1,2,3]}
      subject.call(:foo, :foo, actual).should eq(expected)
    end
  end

  context "with a range" do
    it "converts inclusive ranges to $gte and $lte" do
      subject.call(:foo, :foo, 1..3).should eq({:$gte => 1, :$lte => 3})
    end

    it "converts exclusive ranges to $gte and $lt" do
      subject.call(:foo, :foo, 1...3).should eq({:$gte => 1, :$lt => 3})
    end

    it "works with endpoints that can not be iterated" do
      subject.call(:foo, :foo, 1.5..3.5).should eq({:$gte => 1.5, :$lte => 3.5})
    end

    # The literals for these ranges are syntax errors on older rubies
    if RUBY_VERSION >= '2.6'
      it "only converts the beginning of endless ranges" do
        subject.call(:foo, :foo, Range.new(1, nil)).should eq({:$gte => 1})
        subject.call(:foo, :foo, Range.new(1, nil, true)).should eq({:$gte => 1})
      end
    end

    if RUBY_VERSION >= '2.7'
      it "only converts the end of beginless ranges" do
        subject.call(:foo, :foo, Range.new(nil, 3)).should eq({:$lte => 3})
        subject.call(:foo, :foo, Range.new(nil, 3, true)).should eq({:$lt => 3})
      end
    end

    # nil..nil has always been a valid range
    it "converts unbounded ranges to a condition that matches everything" do
      subject.call(:foo, :foo, Range.new(nil, nil)).should eq({:$nin => []})
      subject.call(:foo, :foo, Range.new(nil, nil, true)).should eq({:$nin => []})
    end

    [false, true].each do |enabled|
      it "converts times to utc without changing them when safe_duplication is #{enabled}", :safe_duplication => enabled do
        from  = Time.new(2020, 1, 1, 0, 0, 0, "+05:00")
        to    = Time.new(2020, 1, 2, 0, 0, 0, "+05:00").freeze
        range = from..to

        result = subject.call(:foo, :foo, range)
        result.should eq({:$gte => from, :$lte => to})
        result.values.each { |time| time.should be_utc }

        range.should eq(from..to)
        from.utc_offset.should == 18000
        to.utc_offset.should == 18000
      end
    end

    context "with string object ids" do
      let(:ids)   { [BSON::ObjectId.new, BSON::ObjectId.new].sort }
      let(:range) { ids.first.to_s..ids.last.to_s }

      it "converts them for object id keys" do
        criteria_hash.object_ids = [:_id]
        subject.call(:_id, :_id, range).should eq({:$gte => ids.first, :$lte => ids.last})
      end

      it "leaves them alone for other keys" do
        subject.call(:_id, :_id, range).should eq({:$gte => ids.first.to_s, :$lte => ids.last.to_s})
      end
    end

    it "converts ranges in nested clauses" do
      subject.call(:$or, :$or, [{:foo => 1..3}]).should eq([{:foo => {:$gte => 1, :$lte => 3}}])
      subject.call(:foo, :foo, {:$elemMatch => {:bar => 1..3}}).
        should eq({:$elemMatch => {:bar => {:$gte => 1, :$lte => 3}}})
    end

    [:$not, '$not', :$elemMatch, '$elemMatch'].each do |operator|
      it "converts ranges given to #{operator.inspect}" do
        subject.call(:foo, :foo, {operator => 1..3}).should eq({operator => {:$gte => 1, :$lte => 3}})
      end
    end

    [:$in, :$nin, :$ne, :$gte, '$in'].each do |operator|
      it "leaves ranges given to #{operator.inspect} alone" do
        subject.call(:foo, :foo, {operator => 1..3}).should eq({operator => 1..3})
      end
    end
  end

  context "with string object ids for string keys" do
    let(:object_id) { BSON::ObjectId.new }

    it "leaves string ids as strings" do
      subject.call(:_id, :_id, object_id.to_s).should eq(object_id.to_s)
      subject.call(:room_id, :room_id, object_id.to_s).should eq(object_id.to_s)
    end
  end

  context "with string object ids for object id keys" do
    let(:object_id) { BSON::ObjectId.new }

    before do
      criteria_hash.object_ids = [:_id, :room_id]
    end

    it "converts strings to object ids" do
      subject.call(:_id, :_id, object_id.to_s).should eq(object_id)
      subject.call(:room_id, :room_id, object_id.to_s).should eq(object_id)
    end

    context "nested with modifier" do
      let(:oid1) { BSON::ObjectId.new }
      let(:oid2) { BSON::ObjectId.new }
      let(:oids) { [oid1.to_s, oid2.to_s] }

      it "converts strings to object ids" do
        actual = {:$in => oids}
        expected = {:$in => [oid1, oid2]}
        subject.call(:_id, :_id, actual).should eq(expected)
      end

      it "does not modify original array of string ids" do
        subject.call(:_id, :_id, {:$in => oids})
        oids.should == [oid1.to_s, oid2.to_s]
      end
    end
  end

  context "nested clauses" do
    it "knows constant array of operators that take nested queries" do
      described_class::NestingOperators.should == Set[:$or, :$and, :$nor]
    end

    described_class::NestingOperators.each do |operator|
      context "with #{operator}" do
        it "works with symbol operators" do
          nested1     = {:age.gt   => 12, :age.lt => 20}
          translated1 = {:age      => {:$gt  => 12, :$lt  => 20 }}
          nested2     = {:type.nin => ['friend', 'enemy']}
          translated2 = {:type     => {:$nin => ['friend', 'enemy']}}
          value       = [nested1, nested2]
          expected    = [translated1, translated2]

          subject.call(operator, operator, value).should eq(expected)
        end

        it "honors criteria hash options" do
          nested     = [{:post_id  => '4f5ead6378fca23a13000001'}]
          translated = [{:post_id  => BSON::ObjectId.from_string('4f5ead6378fca23a13000001')}]
          given      = {operator.to_s => [nested]}

          criteria_hash.object_ids = [:post_id]
          subject.call(operator, operator, nested).should eq(translated)
        end
      end
    end

    context "doubly nested" do
      it "works with symbol operators" do
        nested1     = {:age.gt   => 12, :age.lt => 20}
        translated1 = {:age      => {:$gt => 12, :$lt => 20}}
        nested2     = {:type.nin => ['friend', 'enemy']}
        translated2 = {:type     => {:$nin => ['friend', 'enemy']}}
        nested3     = {'$and'    => [nested2]}
        translated3 = {:$and     => [translated2]}
        expected    = [translated1, translated3]

        subject.call(:$or, :$or, [nested1, nested3]).should eq(expected)
      end
    end
  end
end
