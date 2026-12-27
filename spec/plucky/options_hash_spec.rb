require 'helper'

describe Plucky::OptionsHash do
  describe "#initialize_copy" do
    before do
      @original = described_class.new(:projection => {:name => true}, :sort => :name, :limit => 10)
      @cloned   = @original.clone
    end

    it "duplicates source hash" do
      @cloned.source.should_not equal(@original.source)
    end

    it "clones duplicable? values" do
      @cloned[:projection].should_not equal(@original[:projection])
      @cloned[:sort].should_not equal(@original[:sort])
    end

    it "duplicates nested arrays and hashes", :safe_duplication => true do
      original = described_class.new(:projection => {:tags => {:$slice => [0, 1]}})
      cloned   = original.clone
      cloned[:projection][:tags][:$slice] << 2
      original[:projection].should == {:tags => {:$slice => [0, 1]}}
    end
  end

  describe "#initialize_copy without safe_duplication", :safe_duplication => false do
    it "shares nested arrays and hashes" do
      original = described_class.new(:projection => {:tags => {:$slice => [0, 1]}})
      cloned   = original.clone
      cloned[:projection][:tags].should equal(original[:projection][:tags])
    end
  end

  describe "#fields?" do
    it "returns true if fields have been selected" do
      described_class.new(:fields => :name).fields?.should be(true)
    end

    it "returns false if no fields have been selected" do
      described_class.new.fields?.should be(false)
    end
  end

  describe "#merge" do
    before do
      @o1 = described_class.new(:skip => 5, :sort => :name)
      @o2 = described_class.new(:limit => 10, :skip => 15)
      @merged = @o1.merge(@o2)
    end

    it "overrides options in first with options in second" do
      @merged.should == described_class.new(:limit => 10, :skip => 15, :sort => :name)
    end

    it "returns new instance and not change either of the merged" do
      @o1[:skip].should == 5
      @o2[:sort].should be_nil
      @merged.should_not equal(@o1)
      @merged.should_not equal(@o2)
    end
  end

  describe "#merge!" do
    before do
      @o1 = described_class.new(:skip => 5, :sort => :name)
      @o2 = described_class.new(:limit => 10, :skip => 15)
      @merged = @o1.merge!(@o2)
    end

    it "overrides options in first with options in second" do
      @merged.should == described_class.new(:limit => 10, :skip => 15, :sort => :name)
    end

    it "just updates the first" do
      @merged.should equal(@o1)
    end
  end
end
