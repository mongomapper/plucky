require 'helper'

describe Plucky::Query do
  before do
    @chris      = Hash['_id', 'chris', 'age', 26, 'name', 'Chris']
    @steve      = Hash['_id', 'steve', 'age', 29, 'name', 'Steve']
    @john       = Hash['_id', 'john',  'age', 28, 'name', 'John']
    @collection = DB['users']
    @collection.insert_one(@chris)
    @collection.insert_one(@steve)
    @collection.insert_one(@john)
  end

  context "#initialize" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "defaults options to options hash" do
      @query.options.should be_instance_of(Plucky::OptionsHash)
    end

    it "defaults criteria to criteria hash" do
      @query.criteria.should be_instance_of(Plucky::CriteriaHash)
    end
  end

  context "#initialize_copy" do
    before do
      @original = described_class.new(@collection)
      @cloned   = @original.clone
    end

    it "duplicates options" do
      @cloned.options.should_not equal(@original.options)
    end

    it "duplicates criteria" do
      @cloned.criteria.should_not equal(@original.criteria)
    end

    it "does not share nested criteria", :safe_duplication => true do
      original = @original.where(:n.in => [1, 2], :$or => [{:n => 1}])
      [original.dup, original.clone, original.where(:foo => 'bar')].each do |copy|
        copy.criteria[:n][:$in] << 99
        copy.criteria[:$or] << {:n => 2}
        copy.criteria[:$or].first[:n] = 3
      end
      original.criteria.source.should == {:n => {:$in => [1, 2]}, :$or => [{:n => 1}]}
    end

    it "does not share sort or projection", :safe_duplication => true do
      original = @original.sort(:n.desc).only(:name)
      copy     = original.limit(2)
      copy.options[:sort]["n"] = 1
      copy.options[:projection][:n] = 1
      original.options[:sort].should == {"n" => -1}
      original.options[:projection].should == {:name => 1}
    end
  end

  context "#[]=" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "sets key on options for option" do
      subject[:skip] = 1
      subject[:skip].should == 1
    end

    it "sets key on criteria for criteria" do
      subject[:foo] = 'bar'
      subject[:foo].should == 'bar'
    end
  end

  context "#find_each" do
    it "returns a cursor" do
      cursor = described_class.new(@collection).find_each
      cursor.should be_instance_of(Enumerator)
    end

    it "works with and normalize criteria" do
      cursor = described_class.new(@collection).find_each(:id.in => ['john'])
      cursor.to_a.should == [@john]
    end

    it "works with and normalize options" do
      cursor = described_class.new(@collection).find_each(:order => :name.asc)
      cursor.to_a.should == [@chris, @john, @steve]
    end

    it "yields elements to a block if given" do
      yielded_elements = Set.new
      described_class.new(@collection).find_each { |doc| yielded_elements << doc }
      yielded_elements.should == [@chris, @john, @steve].to_set
    end

    it "is Ruby-like and returns a reset cursor if a block is given" do
      cursor = described_class.new(@collection).find_each {}
      cursor.should be_instance_of(Enumerator)
      cursor.next.should be_kind_of(Hash)
    end
  end

  context "#find_one" do
    it "works with and normalize criteria" do
      described_class.new(@collection).find_one(:id.in => ['john']).should == @john
    end

    it "works with and normalize options" do
      described_class.new(@collection).find_one(:order => :age.desc).should == @steve
    end
  end

  context "#find" do
    before do
      @query = described_class.new(@collection)
    end
    subject { @query }

    it "works with single id" do
      @query.find('chris').should == @chris
    end

    it "works with multiple ids" do
      @query.find('chris', 'john').should == [@chris, @john]
    end

    it "works with array of one id" do
      @query.find(['chris']).should == [@chris]
    end

    it "works with array of ids" do
      @query.find(['chris', 'john']).should == [@chris, @john]
    end

    it "works with set of ids" do
      @query.find(Set.new(['chris', 'john'])).should == [@chris, @john]
    end

    it "works with set of one id" do
      @query.find(Set.new(['chris'])).should == [@chris]
    end

    it "works with enumerator of ids" do
      @query.find(['chris', 'john'].each).should == [@chris, @john]
    end

    it "works with enumerator of one id" do
      @query.find(['chris'].each).should == [@chris]
    end

    it "works with range of ids" do
      docs = (1..3).map { |n| Hash['_id', n] }
      docs.each { |doc| @collection.insert_one(doc) }
      @query.find(1..2).should == docs.first(2)
    end

    it "works with empty enumerables" do
      @query.find([]).should == []
      @query.find(Set.new).should == []
    end

    it "works with nested enumerables" do
      @query.find([['chris', 'john']]).should == [@chris, @john]
      @query.find([Set.new(['chris']), 'john']).should == [@chris, @john]
      @query.find([[Set.new(['chris'])], ['john'].each]).should == [@chris, @john]
      @query.find(Set.new(['chris']), 'john').should == [@chris, @john]
    end

    context "with Hash ids" do
      before do
        @composite = Hash['_id', {'a' => 1, 'b' => 2}, 'name', 'Composite']
        @other     = Hash['_id', {'a' => 3, 'b' => 4}, 'name', 'Other']
        @collection.insert_one(@composite)
        @collection.insert_one(@other)
      end

      it "works with single id" do
        @query.find({'a' => 1, 'b' => 2}).should == @composite
        @query.find('a' => 1, 'b' => 2).should == @composite
        @query.find(:a => 1, :b => 2).should == @composite
      end

      it "works with single BSON::Document id" do
        @query.find(BSON::Document.new('a' => 1, 'b' => 2)).should == @composite
      end

      it "returns nil for single id not found" do
        @query.find({'a' => 1, 'b' => 3}).should be_nil
      end

      it "works with multiple ids" do
        @query.find({'a' => 1, 'b' => 2}, {'a' => 3, 'b' => 4}).should == [@composite, @other]
      end

      it "works with array of one id" do
        @query.find([{'a' => 1, 'b' => 2}]).should == [@composite]
      end

      it "works with array of ids" do
        @query.find([{'a' => 1, 'b' => 2}, {'a' => 3, 'b' => 4}]).should == [@composite, @other]
      end

      it "works with set of ids nested in an array" do
        ids = [Set.new([{'a' => 1, 'b' => 2}]), 'chris']
        @query.find(ids).should == [@chris, @composite]
      end
    end

    it "ignores those not found" do
      @query.find('john', 'frank').should == [@john]
    end

    it "returns nil for nil" do
      @query.find(nil).should be_nil
    end

    it "returns nil for *nil" do
      @query.find(*nil).should be_nil
    end

    it "normalizes if using object id" do
      id = @collection.insert_one(:name => 'Frank').inserted_id
      @query.object_ids([:_id])
      doc = @query.find(id.to_s)
      doc['name'].should == 'Frank'
    end
  end

  context "#per_page" do
    it "defaults to 25" do
      described_class.new(@collection).per_page.should == 25
    end

    it "is changeable and chainable" do
      query = described_class.new(@collection)
      query.per_page(10).per_page.should == 10
    end
  end

  context "#paginate" do
    before do
      @query = described_class.new(@collection).sort(:age).per_page(1)
    end
    subject { @query }

    it "defaults to page 1" do
      subject.paginate.should == [@chris]
    end

    it "works with other pages" do
      subject.paginate(:page => 2).should == [@john]
      subject.paginate(:page => 3).should == [@steve]
    end

    it "works with string page number" do
      subject.paginate(:page => '2').should == [@john]
    end

    it "allows changing per_page" do
      subject.paginate(:per_page => 2).should == [@chris, @john]
    end

    it "decorates return value" do
      docs = subject.paginate
      docs.should respond_to(:paginator)
      docs.should respond_to(:total_entries)
    end

    it "does not modify the original query" do
      subject.paginate(:name => 'John')
      subject[:page].should     be_nil
      subject[:per_page].should be_nil
      subject[:name].should     be_nil
    end

    it "deletes its keys from the options without safe_duplication" do
      opts = {:page => 2, :per_page => 1, :total_entries => 3, :name.ne => 'Foo'}
      subject.paginate(opts).should == [@john]
      opts.should == {:name.ne => 'Foo'}
      lambda { subject.paginate({:page => 2}.freeze) }.should raise_error(RuntimeError) # FrozenError (a RuntimeError) since Ruby 2.5
    end

    it "does not modify the options", :safe_duplication => true do
      opts = {:page => 2, :per_page => 1, :total_entries => 3}.freeze
      subject.paginate(opts).should == [@john]
      opts.should == {:page => 2, :per_page => 1, :total_entries => 3}
    end

    it "allows total_entries overrides" do
      docs = subject.paginate(:total_entries => 1)
      docs.total_entries.should == 1
    end

    context "with options" do
      before do
        @result = @query.sort(:age).paginate(:age.gt => 27, :per_page => 10)
      end
      subject { @result }

      it "only returns matching" do
        subject.should == [@john, @steve]
      end

      it "correctly counts matching" do
        subject.total_entries.should == 2
      end
    end
  end

  context "#view" do
    it 'returns a mongo::collection::view' do
      described_class.new(@collection).view.should be_a(Mongo::Collection::View)
    end

    it 'converts criteria into the view' do
      view = described_class.new(@collection).where(:name => "bob").view
      view.filter.should == {"name" => "bob"}
    end

    it "converts read option symbol to a server selector" do
      view = described_class.new(@collection, :read => :secondary_preferred).view
      view.read.should be_a(Mongo::ServerSelector::SecondaryPreferred)
    end

    it "converts read option hash to a server selector" do
      view = described_class.new(@collection, :read => {:mode =>:secondary_preferred}).view
      view.read.should be_a(Mongo::ServerSelector::SecondaryPreferred)
    end
  end

  context "#all" do
    it "works with no arguments" do
      docs = described_class.new(@collection).all
      docs.size.should == 3
      docs.should include(@john)
      docs.should include(@steve)
      docs.should include(@chris)
    end

    it "works with and normalize criteria" do
      docs = described_class.new(@collection).all(:id.in => ['steve'])
      docs.should == [@steve]
    end

    it "works with and normalize options" do
      docs = described_class.new(@collection).all(:order => :name.asc)
      docs.should == [@chris, @john, @steve]
    end

    it "does not modify original query object" do
      query = described_class.new(@collection)
      query.all(:name => 'Steve')
      query[:name].should be_nil
    end
  end

  context "#first" do
    it "works with and normalize criteria" do
      described_class.new(@collection).first(:age.lt => 29).should == @chris
    end

    it "works with and normalize options" do
      described_class.new(@collection).first(:age.lte => 29, :order => :name.desc).should == @steve
    end

    it "does not modify original query object" do
      query = described_class.new(@collection)
      query.first(:name => 'Steve')
      query[:name].should be_nil
    end
  end

  context "#last" do
    it "works with and normalize criteria" do
      described_class.new(@collection).last(:age.lte => 29, :order => :name.asc).should == @steve
    end

    it "works with and normalize options" do
      described_class.new(@collection).last(:age.lte => 26, :order => :name.desc).should == @chris
    end

    it "uses _id if a sort key is not specified" do
      described_class.new(@collection).last.should == [@steve, @chris, @john].sort {|a, b| a["_id"] <=> b["_id"] }.last
    end

    it "does not modify original query object" do
      query = described_class.new(@collection)
      query.last(:name => 'Steve')
      query[:name].should be_nil
    end
  end

  context "#count" do
    it "works with no arguments" do
      described_class.new(@collection).count.should == 3
    end

    it "works with and normalize criteria" do
      described_class.new(@collection).count(:age.lte => 28).should == 2
    end

    it "does not modify original query object" do
      query = described_class.new(@collection)
      query.count(:name => 'Steve')
      query[:name].should be_nil
    end

    it 'counts the result set and not the enumerator' do
      described_class.new(@collection).limit(1).count.should == 3
    end
  end

  context "#size" do
    it "works just like count without options" do
      described_class.new(@collection).size.should == 3
    end
  end

  context "#distinct" do
    before do
      # same age as John
      @mark = Hash['_id', 'mark', 'age', 28, 'name', 'Mark']
      @collection.insert_one(@mark)
    end

    it "works with just a key" do
      described_class.new(@collection).distinct(:age).sort.should == [26, 28, 29]
    end

    it "works with criteria" do
      described_class.new(@collection).distinct(:age, :age.gt => 26).sort.should == [28, 29]
    end

    it "does not modify the original query object" do
      query = described_class.new(@collection)
      query.distinct(:age, :name => 'Mark').should == [28]
      query[:name].should be_nil
    end
  end

  context "#remove" do
    it "works with no arguments" do
      lambda { described_class.new(@collection).remove }.should change { @collection.count }.by(-3)
    end

    it "works with and normalize criteria" do
      lambda { described_class.new(@collection).remove(:age.lte => 28) }.should change { @collection.count }
    end

    it "works with options" do
      lambda { described_class.new(@collection).remove({:age.lte => 28}, :w => 1) }.should change { @collection.count }
    end

    it "does not modify original query object" do
      query = described_class.new(@collection)
      query.remove(:name => 'Steve')
      query[:name].should be_nil
    end
  end

  context "#update" do
    before do
      @query = described_class.new(@collection).where('_id' => 'john')
    end

    it "works with document" do
      @query.update('$set' => {'age' => 29})
      doc = @query.first('_id' => 'john')
      doc['age'].should be(29)
    end

    it "works with document and driver options" do
      @query.update({'$set' => {'age' => 30}}, :multi => true)
      @query.each do |doc|
        doc['age'].should be(30)
      end
    end
  end

  context "#[]" do
    it "returns value if key in criteria (symbol)" do
      described_class.new(@collection, :count => 1)[:count].should == 1
    end

    it "returns value if key in criteria (string)" do
      described_class.new(@collection, :count => 1)['count'].should == 1
    end

    it "returns nil if key not in criteria" do
      described_class.new(@collection)[:count].should be_nil
    end
  end

  context "#initialize_copy without safe_duplication" do
    it "shares nested criteria" do
      original = described_class.new(@collection).where(:n.in => [1, 2], :$or => [{:n => [1]}])
      [original.dup, original.clone, original.limit(1)].each do |copy|
        copy.criteria[:n][:$in].should equal(original.criteria[:n][:$in])
        # $or clauses are rebuilt when copied, so they are not shared
        copy.criteria[:$or].first[:n].should_not equal(original.criteria[:$or].first[:n])
      end
      original.dup.criteria[:n][:$in] << 99
      original.criteria[:n].should == {:$in => [1, 2, 99]}
    end
  end

  context "#[]=" do
    before { @query = described_class.new(@collection) }

    it "sets the value of the given criteria key" do
      @query[:count] = 1
      @query[:count].should == 1
    end

    it "overwrites value if key already exists" do
      @query[:count] = 1
      @query[:count] = 2
      @query[:count].should == 2
    end

    it "normalizes value" do
      now = Time.now
      @query[:published_at] = now
      @query[:published_at].should == now.utc
    end
  end

  context "#fields" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "works" do
      subject.fields(:name).first(:id => 'john').keys.should == ['_id', 'name']
    end

    it "returns new instance of query" do
      new_query = subject.fields(:name)
      new_query.should_not equal(subject)
      subject[:fields].should be_nil
    end

    it "works with hash" do
      subject.fields(:name => 0).
        first(:id => 'john').keys.sort.
        should == ['_id', 'age']
    end

    it "does not split a comma separated string without safe_duplication" do
      subject.fields("name, n").options[:projection].should     == {"name, n" => 1}
      subject.projection("name, n").options[:projection].should == {"name, n" => 1}
    end

    [true, false].each do |enabled|
      it "works with other arguments when safe_duplication is #{enabled}", :safe_duplication => enabled do
        subject.fields([]).options[:projection].should  == {}
        subject.fields({}).options[:projection].should  == {}
        subject.fields(nil).options[:projection].should == {nil => 1}
        subject.fields('').options[:projection].should  == {'' => 1}
        subject.fields(:name).options[:projection].should       == {:name => 1}
        subject.fields(:name, :n).options[:projection].should   == {:name => 1, :n => 1}
        subject.fields([:name, :n]).options[:projection].should == {:name => 1, :n => 1}
        subject.fields(:name => 1).options[:projection].should  == {:name => 1}
        subject.fields.options[:projection].should be_nil
      end
    end

    it "works with comma separated string", :safe_duplication => true do
      subject.fields("name, n").options[:projection].should     == {"name" => 1, "n" => 1}
      subject.projection("name, n").options[:projection].should == {"name" => 1, "n" => 1}
    end
  end

  context "#ignore" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "includes a list of keys to ignore" do
      new_query = subject.ignore(:name).first(:id => 'john')
      new_query.keys.should == ['_id', 'age']
    end
  end

  context "#only" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "includes a list of keys with others excluded" do
      new_query = subject.only(:name).first(:id => 'john')
      new_query.keys.should == ['_id', 'name']
    end

  end

  context "#skip" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "works" do
      subject.skip(2).all(:order => :age).should == [@steve]
    end

    it "sets skip option" do
      subject.skip(5).options[:skip].should == 5
    end

    it "overrides existing skip" do
      subject.skip(5).skip(10).options[:skip].should == 10
    end

    it "returns nil for nil" do
      subject.skip.options[:skip].should be_nil
    end

    it "returns new instance of query" do
      new_query = subject.skip(2)
      new_query.should_not equal(subject)
      subject[:skip].should be_nil
    end

    it "aliases to offset" do
      subject.offset(5).options[:skip].should == 5
    end
  end

  context "#limit" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "works" do
      subject.limit(2).all(:order => :age).should == [@chris, @john]
    end

    it "sets limit option" do
      subject.limit(5).options[:limit].should == 5
    end

    it "overwrites existing limit" do
      subject.limit(5).limit(15).options[:limit].should == 15
    end

    it "returns new instance of query" do
      new_query = subject.limit(2)
      new_query.should_not equal(subject)
      subject[:limit].should be_nil
    end
  end

  context "#hint" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "works with a string index name" do
      subject.hint("name_1").options[:hint].should == "name_1"
    end

    it "works with a hash index spec" do
      subject.hint(:name => 1, :_id => -1).options[:hint].should == {:name => 1, :_id => -1}
    end

    it "works with one symbol" do
      subject.hint(:name).options[:hint].should == {:name => 1}
    end

    it "works with multiple symbols" do
      new_query = subject.hint(:name, :age)
      new_query.options[:hint].should == {:name => 1, :age => 1}
      new_query.options[:hint].keys.should == [:name, :age]
    end

    it "overwrites existing hint" do
      subject.hint("name_1").hint(:age => -1).options[:hint].should == {:age => -1}
    end

    it "clears the hint with nil" do
      hinted = subject.hint("name_1")
      hinted.hint(nil).options[:hint].should be_nil
      hinted.options[:hint].should == "name_1"
      subject.hint(nil).options[:hint].should be_nil
    end

    it "leaves the hint unchanged with no arguments" do
      hinted    = subject.hint("name_1")
      new_query = hinted.hint
      new_query.should_not equal(hinted)
      new_query.options[:hint].should == "name_1"
      subject.hint.options.keys.should_not include(:hint)
    end

    it "returns new instance of query" do
      new_query = subject.hint("name_1")
      new_query.should be_instance_of(described_class)
      new_query.should_not equal(subject)
      subject[:hint].should be_nil
    end

    it "preserves other options and criteria when chaining" do
      new_query = subject.where(:age => 28).limit(5).hint(:name => 1).skip(2).sort(:age)
      new_query.criteria.source.should == {:age => 28}
      new_query.options.source.should == {
        :limit => 5,
        :hint  => {:name => 1},
        :skip  => 2,
        :sort  => {'age' => 1},
      }
    end

    [true, false].each do |enabled|
      it "copies the given hash when safe_duplication is #{enabled}", :safe_duplication => enabled do
        spec      = {:name => 1}
        new_query = subject.hint(spec)
        new_query.options[:hint].should_not equal(spec)
        spec[:age] = -1
        new_query.options[:hint].should == {:name => 1}
        new_query.options[:hint][:_id] = 1
        spec.should == {:name => 1, :age => -1}
      end
    end

    it "still works as an option" do
      described_class.new(@collection, :hint => "name_1").options[:hint].should == "name_1"
      subject[:hint] = {:name => 1}
      subject.options[:hint].should == {:name => 1}
    end

    context "when executed" do
      before { @collection.indexes.create_one({:name => 1}, :name => "name_1") }

      # An index scan of name_1 returns documents ordered by name, which is not
      # the order they were inserted in.
      it "uses the index with a hash" do
        subject.hint(:name => 1).all.should == [@chris, @john, @steve]
      end

      it "uses the index with a symbol" do
        subject.hint(:name).to_a.should == [@chris, @john, @steve]
      end

      it "uses the index with an index name" do
        subject.hint("name_1").all.should == [@chris, @john, @steve]
        subject.hint("name_1").where(:age.gt => 26).all.should == [@john, @steve]
      end

      it "raises if the index does not exist" do
        ["does_not_exist_1", {:does_not_exist => 1}].each do |hint|
          query = subject.hint(hint)
          lambda { query.all }.should raise_error(Mongo::Error::OperationFailure)
          lambda { query.first }.should raise_error(Mongo::Error::OperationFailure)
        end
      end

      it "does not send a cleared hint" do
        subject.hint("does_not_exist_1").hint(nil).all.size.should == 3
      end
    end
  end

  context "#read_preference" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "works with a symbol mode" do
      new_query = subject.read_preference(:secondary_preferred)
      new_query.options[:read].should == :secondary_preferred
      new_query.view.read.should be_a(Mongo::ServerSelector::SecondaryPreferred)
    end

    it "works with a hash" do
      new_query = subject.read_preference(:mode => :secondary, :tag_sets => [{'dc' => 'syd'}])
      selector  = new_query.view.read
      selector.should be_a(Mongo::ServerSelector::Secondary)
      selector.tag_sets.should == [{'dc' => 'syd'}]
    end

    it "overwrites existing read preference" do
      new_query = subject.read_preference(:secondary).read_preference(:nearest)
      new_query.view.read.should be_a(Mongo::ServerSelector::Nearest)
    end

    it "clears the read preference with nil" do
      secondary = subject.read_preference(:secondary)
      cleared   = secondary.read_preference(nil)
      cleared.options[:read].should be_nil
      cleared.view.options.should_not have_key(:read)
      cleared.all.size.should == 3
      secondary.options[:read].should == :secondary
    end

    it "returns new instance of query" do
      new_query = subject.read_preference(:secondary)
      new_query.should be_instance_of(described_class)
      new_query.should_not equal(subject)
      subject[:read].should be_nil
    end

    it "preserves other options and criteria when chaining" do
      new_query = subject.where(:age => 28).limit(5).read_preference(:secondary).skip(2)
      new_query.criteria.source.should == {:age => 28}
      new_query.options.source.should == {:limit => 5, :read => :secondary, :skip => 2}
    end

    [true, false].each do |enabled|
      it "copies the given hash when safe_duplication is #{enabled}", :safe_duplication => enabled do
        preference = {:mode => :secondary, :tag_sets => [{'dc' => 'syd'}]}
        new_query  = subject.read_preference(preference)
        preference[:tag_sets] << {}
        preference[:mode] = :nearest
        new_query.options[:read].should == {:mode => :secondary, :tag_sets => [{'dc' => 'syd'}]}
      end
    end

    it "raises when executed with anything else" do
      query = subject.read_preference("secondary")
      lambda { query.all }.should raise_error(/Unexpected read options/)
    end

    it "can be used with all, first, count, distinct and explain" do
      query = subject.where(:age.gt => 26).sort(:age).read_preference(:primary_preferred)
      query.all.should == [@john, @steve]
      query.first.should == @john
      query.count.should == 2
      query.distinct(:age).sort.should == [28, 29]
      query.explain.should have_key('queryPlanner')
    end

    it "is used by distinct" do
      selector = Mongo::ServerSelector.get(:mode => :secondary)
      view     = @collection.find
      @collection.should_receive(:find).with({:age => 28}, {:read => selector}).and_return(view)
      subject.where(:age => 28).read_preference(:secondary).distinct(:age)
    end
  end

  context "#sort" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "works" do
      subject.sort(:age).all.should == [@chris, @john, @steve]
      subject.sort(:age.desc).all.should == [@steve, @john, @chris]
    end

    it "works with symbol operators" do
      subject.sort(:foo.asc, :bar.desc).options[:sort].should == {"foo" => 1, "bar" => -1}
    end

    it "works with string" do
      subject.sort('foo, bar desc').options[:sort].should == {"foo" => 1, "bar" => -1}
    end

    it "works with just a symbol" do
      subject.sort(:foo).options[:sort].should == {"foo" => 1}
    end

    it "works with symbol descending" do
      subject.sort(:foo.desc).options[:sort].should == {"foo" => -1}
    end

    [:sort, :order].each do |method|
      context "with a single array given to #{method}", :safe_duplication => true do
        define_singleton_method(:it_sorts) do |description, input, expected|
          it "works with #{description}" do
            subject.public_send(method, input).options[:sort].should == expected
          end
        end

        meta = {:$meta => 'textScore'}

        # a single field and direction
        it_sorts "a pair with a number",            [:n, -1],            {:n => -1}
        it_sorts "a pair with a symbol direction",  [:n, :desc],         {:n => :desc}
        it_sorts "a pair with a string direction",  [:n, 'desc'],        {:n => 'desc'}
        it_sorts "a pair with a $meta direction",   [:score, meta],      {:score => meta}
        it_sorts "a pair of symbols",               [:n, :name],         {:n => :name}
        it_sorts "a flat list of pairs",            [:n, -1, :name, 1],  {:n => -1, :name => 1}
        it_sorts "a nested list of pairs",          [[[:n, -1], [:name, 1]]], {:n => -1, :name => 1}

        # a list of sort pieces
        it_sorts "one symbol operator",             [:n.desc],              {'n' => -1}
        it_sorts "multiple symbol operators",       [:n.desc, :name.asc],   {'n' => -1, 'name' => 1}
        it_sorts "a symbol operator and a symbol",  [:n.desc, :name],       {'n' => -1, 'name' => 1}
        it_sorts "a symbol and a symbol operator",  [:n, :name.desc],       {'n' => 1, 'name' => -1}
        it_sorts "one symbol",                      [:n],                   {'n' => 1}
        it_sorts "one string",                      ['n desc'],             {'n' => -1}
        it_sorts "one array pair",                  [[:n, -1]],             {:n => -1}
        it_sorts "multiple array pairs",            [[:n, -1], [:name, 1]], {:n => -1, :name => 1}
        it_sorts "one array pair with $meta",       [[:score, meta]],       {:score => meta}
        it_sorts "one hash",                        [{:n => -1}],           {:n => -1}
        it_sorts "multiple hashes",                 [{:n => -1}, {:name => 1}], {:n => -1, :name => 1}
        it_sorts "nothing",                         [],                     {}
      end
    end

    [:sort, :order].each do |method|
      context "with a single array given to #{method}, without safe_duplication" do
        it "raises with an odd number of sort pieces" do
          [[:n.desc], [:n], ['n desc'], [:n.desc, :name, :age]].each do |input|
            lambda { subject.public_send(method, input) }.should raise_error(ArgumentError)
          end
        end

        it "uses the array as fields and directions" do
          desc, asc = :n.desc, :name.asc
          subject.public_send(method, [desc, asc]).options[:sort].should == {desc => asc}
          subject.public_send(method, [:n, -1]).options[:sort].should == {:n => -1}
          subject.public_send(method, [:n, -1, :name, 1]).options[:sort].should == {:n => -1, :name => 1}
          subject.public_send(method, []).options[:sort].should == {}
        end
      end
    end

    it "works with multiple pairs", :safe_duplication => true do
      subject.sort([:n, -1], [:name, 1]).options[:sort].should == {:n => -1, :name => 1}
    end

    it "works with a symbol and a symbol direction as separate fields", :safe_duplication => true do
      subject.sort(:n, :desc).options[:sort].should == {'n' => 1, 'desc' => 1}
    end

    it "works with hash", :safe_duplication => true do
      sort = {:n => -1}
      new_query = subject.sort(sort)
      sort[:name] = 1
      new_query.options[:sort].should == {:n => -1}
    end

    it "defaults to empty hash", :safe_duplication => true do
      subject.sort.options[:sort].should == {}
      subject.sort(nil).options[:sort].should == {}
    end

    it "works with multiple symbols" do
      subject.sort(:foo, :bar).options[:sort].should == {"foo" => 1, "bar" => 1}
    end

    it "returns new instance of query" do
      new_query = subject.sort(:name)
      new_query.should_not equal(subject)
      subject[:sort].should be_nil
    end

    it "is aliased to order" do
      subject.order(:foo).options[:sort].should       == {"foo" => 1}
      subject.order(:foo, :bar).options[:sort].should == {"foo" => 1, "bar" => 1}
    end
  end

  context "#reverse" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "works" do
      subject.sort(:age).reverse.all.should == [@steve, @john, @chris]
    end

    it "does not error if no sort provided" do
      lambda {
        subject.reverse
      }.should_not raise_error
    end

    it "reverses the sort order" do
      subject.sort('foo asc, bar desc').
        reverse.options[:sort].should == {"foo" => -1, "bar" => 1}
    end

    it "returns new instance of query" do
      sorted_query = subject.sort(:name)
      new_query = sorted_query.reverse
      new_query.should_not equal(sorted_query)
      sorted_query[:sort].should == {'name' => 1}
    end
  end

  context "#amend" do
    it "normalizes and update options" do
      described_class.new(@collection).amend(:order => :age.desc).options[:sort].should == {'age' => -1}
    end

    it "works with simple stuff" do
      described_class.new(@collection).
        amend(:foo => 'bar').
        amend(:baz => 'wick').
        criteria.source.should eq(:foo => 'bar', :baz => 'wick')
    end
  end

  context "#where" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "works" do
      subject.where(:age.lt => 29).where(:name => 'Chris').all.should == [@chris]
    end

    it "works with literal regexp" do
      subject.where(:name => /^c/i).all.should == [@chris]
    end

    it "updates criteria" do
      subject.
        where(:moo => 'cow').
        where(:foo => 'bar').
        criteria.source.should eq(:foo => 'bar', :moo => 'cow')
    end

    it "gets normalized" do
      subject.
        where(:moo => 'cow').
        where(:foo.in => ['bar']).
        criteria.source.should eq(:moo => 'cow', :foo => {:$in => ['bar']})
    end

    it "normalizes merged criteria" do
      subject.
        where(:foo => 'bar').
        where(:foo => 'baz').
        criteria.source.should eq(:foo => {:$in => %w[bar baz]})
    end

    it "keeps conditions on the same field that can not be combined" do
      query = subject.where(:age => {:$nin => [26]})
      new_query = query.where(:age => 29)
      new_query.criteria_hash.should == {:$and => [{:age => {:$nin => [26]}}, {:age => 29}]}
      new_query.all.should == [@steve]
      new_query.where(:age => {:$nin => [29]}).all.should == []
      query.criteria_hash.should == {:age => {:$nin => [26]}}
    end

    it "returns new instance of query" do
      new_query = subject.where(:name => 'John')
      new_query.should_not equal(subject)
      subject[:name].should be_nil
    end
  end

  context "#where with the same key, without and_on_key_conflict" do
    subject { described_class.new(@collection).sort(:age) }

    it "matches any of the values" do
      query = subject.where(:age => 26).where(:age => 28)
      query.criteria_hash.should == {:age => {:$in => [26, 28]}}
      query.all.should == [@chris, @john]
    end

    it "matches any of the values of arrays, $in and values" do
      subject.where(:age => [26, 28]).where(:age => [28, 29]).all.should == [@chris, @john, @steve]
      subject.where(:age.in => [26]).where(:age.in => [28]).all.should == [@chris, @john]
      subject.where(:age => [26, 28]).where(:age => 29).all.should == [@chris, @john, @steve]
    end
  end

  context "#where with the same key", :and_on_key_conflict => true do
    subject { described_class.new(@collection).sort(:age) }

    it "matches nothing with different values" do
      query = subject.where(:age => 26).where(:age => 28)
      query.criteria_hash.should == {:$and => [{:age => 26}, {:age => 28}]}
      query.all.should == []
    end

    it "matches the value when it is repeated" do
      query = subject.where(:age => 26).where(:age => 26)
      query.criteria_hash.should == {:age => 26}
      query.all.should == [@chris]
    end

    it "matches the intersection of arrays" do
      query = subject.where(:age => [26, 28]).where(:age => [28, 29])
      query.criteria_hash.should == {:$and => [{:age => {:$in => [26, 28]}}, {:age => {:$in => [28, 29]}}]}
      query.all.should == [@john]
      query.where(:age => [26, 29]).all.should == []
      query.count.should == 1
    end

    it "matches the intersection of $in and values" do
      subject.where(:age.in => [26, 28]).where(:age.in => [28, 29]).all.should == [@john]
      subject.where(:age.in => [26, 28]).where(:age => 28).all.should == [@john]
      subject.where(:age => 28).where(:age.in => [26, 28]).all.should == [@john]
      subject.where(:age => 29).where(:age => [26, 28]).all.should == []
    end

    it "matches the intersection of ranges and values" do
      subject.where(:age => 26..28).where(:age => 28).all.should == [@john]
      subject.where(:age => 26..28).where(:age => 29).all.should == []
      subject.where(:age => 26..28).where(:age => [28, 29]).where(:age.gt => 20).all.should == [@john]
    end

    it "matches array fields that contain every value" do
      both = {'_id' => 'both', 'tags' => %w[a b]}
      @collection.insert_many([both, {'_id' => 'one', 'tags' => %w[a]}])
      subject.where(:tags => 'a').where(:tags => 'b').all.should == [both]
    end

    it "works with $or" do
      query = subject.where(:$or => [{:age => 26}, {:age => 28}]).where(:age => [28, 29]).where(:age => [26, 28])
      query.all.should == [@john]
      query.where(:$or => [{:name => 'Chris'}, {:name => 'Steve'}]).all.should == []
    end

    it "converts string object ids" do
      ids = Array.new(3) { BSON::ObjectId.new }
      @collection.insert_many(ids.map { |id| {'_id' => id} })
      query = described_class.new(@collection).object_ids(:_id)
      query = query.where(:_id => ids[0, 2].map(&:to_s)).where(:_id => ids[1, 2].map(&:to_s))
      query.map { |doc| doc['_id'] }.should == [ids[1]]
    end

    it "does not modify the original query" do
      query = subject.where(:age => [26, 28])
      query.where(:age => 28)
      query.criteria_hash.should == {:age => {:$in => [26, 28]}}
    end

    it "works with filter and merge" do
      subject.filter(:age => [26, 28]).filter(:age => 28).all.should == [@john]
      subject.where(:age => [26, 28]).merge(subject.where(:age => [28, 29])).all.should == [@john]
    end

    it "still replaces the condition when setting a key or giving criteria to a finder" do
      query = subject.where(:age => 26)
      query.all(:age => 28).should == [@john]
      query[:age] = 29
      query.all.should == [@steve]
    end
  end

  context "#where with ranges" do
    subject { described_class.new(@collection).sort(:age) }

    it "includes the end of inclusive ranges" do
      subject.where(:age => 26..28).all.should == [@chris, @john]
    end

    it "does not include the end of exclusive ranges" do
      subject.where(:age => 26...28).all.should == [@chris]
    end

    if RUBY_VERSION >= '2.6'
      it "works with endless ranges" do
        subject.where(:age => Range.new(28, nil)).all.should == [@john, @steve]
      end
    end

    if RUBY_VERSION >= '2.7'
      it "works with beginless ranges" do
        subject.where(:age => Range.new(nil, 28)).all.should == [@chris, @john]
        subject.where(:age => Range.new(nil, 28, true)).all.should == [@chris]
      end

      it "combines ranges that are open on opposite sides" do
        query = subject.where(:age => Range.new(27, nil)).where(:age => Range.new(nil, 28))
        query.criteria_hash.should == {:age => {:$gte => 27, :$lte => 28}}
        query.all.should == [@john]
      end
    end

    it "matches everything with unbounded ranges" do
      @collection.insert_one('_id' => 'ageless')
      subject.where(:age => Range.new(nil, nil)).count.should == 4
      subject.where(:age => Range.new(nil, nil)).where(:age => 28).all.should == [@john]
    end

    it "works with $not" do
      subject.where(:age => {:$not => 27..28}).all.should == [@chris, @steve]
    end

    it "works with $or" do
      subject.where(:$or => [{:age => 20..26}, {:age => 29..30}]).all.should == [@chris, @steve]
    end

    it "works with time ranges" do
      from  = Time.new(2020, 1, 1, 0, 0, 0, "+05:00")
      to    = Time.new(2020, 1, 2, 0, 0, 0, "+05:00")
      first = {'_id' => 'first', 'at' => from.getutc}
      last  = {'_id' => 'last',  'at' => to.getutc}
      @collection.insert_many([first, last])

      query = subject.where(:at => from...to)
      query[:at].should == {:$gte => from, :$lt => to}
      query[:at].values.each { |time| time.should be_utc }
      query.all.should == [first]
      subject.where(:at => from..to).sort(:at).all.should == [first, last]
      from.utc_offset.should == 18000
    end

    it "works with ranges of string object ids" do
      ids = Array.new(3) { BSON::ObjectId.new }.sort
      @collection.insert_many(ids.map { |id| {'_id' => id} })
      query = described_class.new(@collection).object_ids(:_id)
      query.where(:_id => ids[0].to_s..ids[1].to_s).sort(:_id).map { |doc| doc['_id'] }.should == ids[0, 2]
    end

    it "matches the intersection of chained ranges" do
      ranges = [26..28, 27..29]
      [ranges, ranges.reverse].each do |first, second|
        query = subject.where(:age => first).where(:age => second)
        query.criteria_hash.should == {:$and => [
          {:age => {:$gte => first.begin,  :$lte => first.end}},
          {:age => {:$gte => second.begin, :$lte => second.end}},
        ]}
        query.all.should == [@john]
      end
    end

    it "matches the intersection of more than two chained ranges" do
      query = subject.where(:age => 20..28).where(:age => 26..29).where(:age => 28..40)
      query.all.should == [@john]
    end

    it "matches nothing with chained ranges that do not overlap" do
      subject.where(:age => 26..27).where(:age => 28..29).all.should == []
    end

    it "matches both chained ranges and symbol operators" do
      subject.where(:age => 26..29).where(:age.gte => 28).all.should == [@john, @steve]
      subject.where(:age.gte => 20).where(:age => 28..29).all.should == [@john, @steve]
      subject.where(:age => 26..29).where(:age.lt => 28).all.should == [@chris]
      subject.where(:age => 26..29).where(:age.in => [28, 40]).all.should == [@john]
    end

    it "matches both chained ranges and plain values" do
      subject.where(:age => 26..28).where(:age => 28).all.should == [@john]
      subject.where(:age => 26..28).where(:age => 29).all.should == []
    end
  end

  context "#where with caller owned values, without safe_duplication" do
    subject { described_class.new(@collection) }

    it "converts the given time to utc" do
      time = Time.new(2020, 1, 1, 0, 0, 0, "+05:00")
      subject.where(:at => time)
      time.should be_utc
    end

    it "raises with a frozen time" do
      time = Time.new(2020, 1, 1, 0, 0, 0, "+05:00").freeze
      lambda { subject.where(:at => time) }.should raise_error(RuntimeError) # FrozenError (a RuntimeError) since Ruby 2.5
    end

    it "stores the given array" do
      array   = [1, 2]
      queries = [subject.where(:n.in => array), subject.where(:n => array)]
      array << 3
      queries.each { |query| query[:n].should == {:$in => [1, 2, 3]} }
    end
  end

  context "#where with caller owned values", :safe_duplication => true do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "does not change or store the given time" do
      time  = Time.new(2020, 1, 1, 0, 0, 0, "+05:00").freeze
      query = subject.where(:at => time)
      query[:at].should be_utc
      query[:at].should == time
      query[:at].should_not equal(time)
      time.utc_offset.should == 18000
    end

    it "is not affected by later changes to the given array" do
      array   = [1, 2]
      queries = [subject.where(:n.in => array), subject.where(:n => array)]
      array << 3
      queries.each { |query| query[:n].should == {:$in => [1, 2]} }
    end
  end

  context "#filter" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "works the same as where" do
      subject.filter(:age.lt => 29).filter(:name => 'Chris').all.should == [@chris]
    end
  end

  context "#empty?" do
    it "returns true if empty" do
      @collection.drop
      described_class.new(@collection).should be_empty
    end

    it "returns false if not empty" do
      described_class.new(@collection).should_not be_empty
    end
  end

  context "#exists?" do
    it "returns true if found" do
      described_class.new(@collection).exists?(:name => 'John').should be(true)
    end

    it "returns false if not found" do
      described_class.new(@collection).exists?(:name => 'Billy Bob').should be(false)
    end
  end

  context "#exist?" do
    it "returns true if found" do
      described_class.new(@collection).exist?(:name => 'John').should be(true)
    end

    it "returns false if not found" do
      described_class.new(@collection).exist?(:name => 'Billy Bob').should be(false)
    end
  end

  context "#include?" do
    it "returns true if included" do
      described_class.new(@collection).include?(@john).should be(true)
    end

    it "returns false if not included" do
      described_class.new(@collection).include?(['_id', 'frankyboy']).should be(false)
    end
  end

  context "#to_a" do
    it "returns all documents the query matches" do
      described_class.new(@collection).sort(:name).to_a.
        should == [@chris, @john, @steve]

      described_class.new(@collection).where(:name => 'John').sort(:name).to_a.
        should == [@john]
    end
  end

  context "#each" do
    it "iterates through matching documents" do
      docs = []
      described_class.new(@collection).sort(:name).each do |doc|
        docs << doc
      end
      docs.should == [@chris, @john, @steve]
    end

    it "returns a working enumerator" do
      query = described_class.new(@collection)
      query.each.methods.map(&:to_sym).include?(:group_by).should be(true)
      query.each.next.should be_instance_of(BSON::Document)
    end
  end

  context "enumerables" do
    it "works" do
      query = described_class.new(@collection).sort(:name)
      query.map { |doc| doc['name'] }.should == %w(Chris John Steve)
      query.collect { |doc| doc['name'] }.should == %w(Chris John Steve)
      query.detect { |doc| doc['name'] == 'John' }.should == @john
      query.min { |a, b| a['age'] <=> b['age'] }.should == @chris
    end
  end

  context "#object_ids" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "sets criteria's object_ids" do
      subject.criteria.should_receive(:object_ids=).with([:foo, :bar])
      subject.object_ids(:foo, :bar)
    end

    it "returns current object ids if keys argument is empty" do
      subject.object_ids(:foo, :bar)
      subject.object_ids.should == [:foo, :bar]
    end
  end

  context "#merge" do
    it "overwrites options" do
      query1 = described_class.new(@collection, :skip => 5, :limit => 5)
      query2 = described_class.new(@collection, :skip => 10, :limit => 10)
      new_query = query1.merge(query2)
      new_query.options[:skip].should == 10
      new_query.options[:limit].should == 10
    end

    it "merges criteria" do
      query1 = described_class.new(@collection, :foo => 'bar')
      query2 = described_class.new(@collection, :foo => 'baz', :fent => 'wick')
      new_query = query1.merge(query2)
      new_query.criteria[:fent].should == 'wick'
      new_query.criteria[:foo].should == {:$in => %w[bar baz]}
    end

    it "keeps conditions on the same field that can not be combined" do
      query1 = described_class.new(@collection, :foo => {:$nin => [1]})
      query2 = described_class.new(@collection, :foo => 4)
      query1.merge(query2).criteria_hash.should == {:$and => [{:foo => {:$nin => [1]}}, {:foo => 4}]}
      query1.criteria_hash.should == {:foo => {:$nin => [1]}}
      query2.criteria_hash.should == {:foo => 4}
    end

    it "does not affect either of the merged queries" do
      query1 = described_class.new(@collection, :foo => 'bar', :limit => 5)
      query2 = described_class.new(@collection, :foo => 'baz', :limit => 10)
      new_query = query1.merge(query2)
      query1[:foo].should   == 'bar'
      query1[:limit].should == 5
      query2[:foo].should   == 'baz'
      query2[:limit].should == 10
    end
  end

  context "Criteria/option auto-detection" do
    it "knows :conditions are criteria" do
      query = described_class.new(@collection, :conditions => {:foo => 'bar'})
      query.criteria.source.should eq(:foo => 'bar')
      query.options.keys.should_not include(:conditions)
    end

    {
      :projection => {'foo' => 1},
      :sort       => {'foo' => 1},
      :hint       => '',
      :skip       => 0,
      :limit      => 0,
      :batch_size => 0,
      :timeout    => 0,
    }.each do |option, value|
      it "knows #{option} is an option" do
        query = described_class.new(@collection, option => value)
        query.options[option].should == value
        query.criteria.keys.should_not include(option)
      end
    end

    it "knows select is an option and remove it from options" do
      query = described_class.new(@collection, :select => 'foo')
      query.options[:projection].should == {'foo' => 1}
      query.criteria.keys.should_not include(:select)
      query.options.keys.should_not  include(:select)
    end

    it "knows order is an option and remove it from options" do
      query = described_class.new(@collection, :order => 'foo')
      query.options[:sort].should == {'foo' => 1}
      query.criteria.keys.should_not include(:order)
      query.options.keys.should_not  include(:order)
    end

    it "knows offset is an option and remove it from options" do
      query = described_class.new(@collection, :offset => 0)
      query.options[:skip].should == 0
      query.criteria.keys.should_not include(:offset)
      query.options.keys.should_not  include(:offset)
    end

    it "works with full range of things" do
      query = described_class.new(@collection, {
        :foo    => 'bar',
        :baz    => true,
        :sort   => {"foo" => 1},
        :fields => ['foo', 'baz'],
        :limit  => 10,
        :skip   => 10,
      })
      query.criteria.source.should eq(:foo => 'bar', :baz => true)
      query.options.source.should eq({
        :sort   => {"foo" => 1},
        :projection => {'foo' => 1, 'baz' => 1},
        :limit  => 10,
        :skip   => 10,
      })
    end
  end

  it "inspects pretty" do
    inspect = described_class.new(@collection, :baz => 'wick', :foo => 'bar').inspect
    inspect.should == '#<Plucky::Query baz: "wick", foo: "bar">'
  end

  it "delegates simple? to criteria" do
    query = described_class.new(@collection)
    query.criteria.should_receive(:simple?)
    query.simple?
  end

  it "delegates fields? to options" do
    query = described_class.new(@collection)
    query.options.should_receive(:fields?)
    query.fields?
  end

  context "#explain" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "works" do
      explain = subject.where(:age.lt => 28).explain

      if explain['cursor']
        explain['cursor'].should == 'BasicCursor'
        explain['nscanned'].should == 3
      elsif explain['executionStats']
        explain['executionStats']['executionSuccess'].should == true
        explain['executionStats']['totalDocsExamined'].should == 3
      end
    end
  end

  context "Transforming documents" do
    before do
      transformer = lambda { |doc| @user_class.new(doc['_id'], doc['name'], doc['age']) }
      @user_class = Struct.new(:id, :name, :age)
      @query = described_class.new(@collection, :transformer => transformer)
    end

    it "works with find_one" do
      result = @query.find_one('_id' => 'john')
      result.should be_instance_of(@user_class)
    end

    it "works with find_each" do
      results = @query.find_each
      results.each do |result|
        result.should be_instance_of(@user_class)
      end
    end

    it "works with block form of find_each" do
      results = []
      @query.find_each do |doc|
        results << doc
      end
      results.each do |result|
        result.should be_instance_of(@user_class)
      end
    end
  end

  describe "insert" do
    before  { @query = described_class.new(@collection) }
    subject { @query }

    it "should be able to insert one doc" do
      subject.insert({ foo: 'bar' })
      subject.count({ foo: 'bar' }).should == 1
    end

    it "should be able to insert multiple" do
      subject.insert([{ foo: 'bar' }, { baz: 'quxx' }])
      subject.count({ foo: 'bar' }).should == 1
      subject.count({ baz: 'quxx' }).should == 1
    end
  end
end
