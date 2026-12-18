# frozen_string_literal: true

require "spec_helper"
require "ravioli/configuration"

RSpec.describe Ravioli::Configuration do
  let(:settings) { {thing: {other_thing: {third_thing: true}}} }
  let(:configuration) { described_class.new(settings) }

  describe "#==" do
    it "returns `true` for configurations with equivalent hashes" do
      expect(described_class.new(thing: 1, other_thing: true)).to eq(described_class.new("thing" => 1, "other_thing" => true))
    end

    it "returns `false` for configurations with non-equivalent hashes" do
      expect(described_class.new(thing: 1, other_thing: true)).not_to eq(described_class.new(thing: 2, other_thing: true))
    end
  end

  describe ".new" do
    let(:attributes) { {key_path: "/tmp/thing", thing: 1} }

    it "keeps a config key named key_path" do
      configuration = described_class.new(attributes)
      expect(configuration.to_h).to eq(key_path: "/tmp/thing", thing: 1)
      expect(configuration.dig(:key_path)).to eq("/tmp/thing")
    end

    it "leaves the caller's hash alone" do
      described_class.new(attributes)
      expect(attributes).to eq(key_path: "/tmp/thing", thing: 1)
    end

    it "keeps a nested config key named key_path" do
      configuration = described_class.new(thing: {key_path: "/tmp/thing"})
      expect(configuration.thing[:key_path]).to eq("/tmp/thing")
      expect(configuration.thing.send(:key_path)).to eq(%i[thing])
    end
  end

  describe "#append" do
    let(:configuration) { described_class.new }

    it "writes basic values directly to the config" do
      configuration.append(thing: 1, other_thing: true)
      expect(configuration.thing).to eq(1)
      expect(configuration.other_thing).to eq(true)
    end

    it "builds nested sub-hashes" do
      configuration.append(thing: {other_thing: {third_thing: true}})
      expect(configuration.thing.other_thing.third_thing).to eq(true)
    end

    it "ensures nested sub-hashes keep track of their keypaths" do
      configuration.append(thing: {other_thing: {third_thing: true}})
      expect(configuration.thing.other_thing.send(:key_path)).to eq(%i[thing other_thing])
    end
  end

  describe "#delete" do
    let(:configuration) { described_class.new(thing: 1, other_thing: true) }

    it "removes the key and returns its value" do
      expect(configuration.delete(:thing)).to eq(1)
      expect(configuration.to_h).to eq(other_thing: true)
    end

    it "removes the reader method" do
      configuration.delete(:thing)
      expect(configuration).not_to respond_to(:thing)
    end

    it "accepts string keys" do
      configuration.delete("thing")
      expect(configuration.to_h).to eq(other_thing: true)
    end

    it "returns nil for a missing key" do
      expect(configuration.delete(:missing)).to be_nil
    end
  end

  describe "#dig" do
    it "returns values it finds" do
      expect(configuration.dig(:thing, :other_thing)).to eq(build(third_thing: true))
    end

    it "returns nil when it can't find something" do
      expect(configuration.dig(:non, :existant, :thing)).to be_nil
    end

    it "returns a blank config file when it can't find something and is passed a truthy `safe:` keyword" do
      dug = configuration.dig(:non, :existant, :thing, safe: true)
      expect(dug).to be_instance_of(described_class)
      expect(dug).to eq(empty)
    end
  end

  describe "#dig!" do
    it "returns values it finds" do
      expect(configuration.dig!(:thing, :other_thing)).to eq(build(third_thing: true))
    end

    it "raises a KeyMissingError when it can't find something" do
      expect { configuration.dig!(:non, :existant, :thing) }.to raise_error(Ravioli::KeyMissingError)
    end
  end

  describe "#fetch" do
    it "returns values it finds" do
      expect(configuration.fetch(:thing, :other_thing) { {fourth_thing: false} }).to eq(build(third_thing: true))
    end

    it "returns the result of the fallback block when it can't find something" do
      expect(configuration.fetch(:non, :existant, :thing) { {fourth_thing: false} }).to eq({fourth_thing: false})
    end
  end

  describe "#freeze" do
    before do
      configuration.freeze
    end

    it "prevents `append` actions" do
      expect { configuration.append(foo: :bar) }.to raise_error(FrozenError)
    end

    it "prevents direct assignment" do
      expect { configuration.foo = :bar }.to raise_error(FrozenError)
    end

    it "prevents hash-style assigment" do
      expect { configuration[:foo] = :bar }.to raise_error(FrozenError)
    end
  end

  describe "#freeze on nested values" do
    let(:client) { Object.new }
    let(:settings) { {thing: {other_thing: {third_thing: true}, name: +"name", list: [+"a", {b: +"c"}]}} }

    before do
      configuration.thing.client = client
      configuration.thing.raw = {d: +"e"}
      configuration.freeze
    end

    it "prevents assignment and appends on nested configurations" do
      expect { configuration.thing.foo = :bar }.to raise_error(FrozenError)
      expect { configuration.thing.other_thing.append(foo: :bar) }.to raise_error(FrozenError)
    end

    it "freezes strings" do
      expect { configuration.thing.name << "!" }.to raise_error(FrozenError)
    end

    it "freezes arrays and the configurations inside them" do
      expect { configuration.thing.list << "b" }.to raise_error(FrozenError)
      expect { configuration.thing.list.last.c = :d }.to raise_error(FrozenError)
    end

    it "freezes assigned hashes and their values" do
      expect { configuration.thing.raw[:e] = "f" }.to raise_error(FrozenError)
      expect { configuration.thing.raw[:d] << "!" }.to raise_error(FrozenError)
    end

    it "leaves other objects alone" do
      expect(configuration.thing.client).not_to be_frozen
    end

    it "still allows writes to a dup" do
      copy = configuration.dup
      thing = copy.thing.dup
      thing.foo = :bar
      copy.thing = thing

      expect(copy.thing.foo).to eq(:bar)
      expect(configuration.thing.foo).to be_nil
    end
  end

  describe "#pretty_print" do
    it "delegates to the hash table" do
      expect(configuration.pretty_inspect).to eq(settings.pretty_inspect)
    end
  end

  describe "#safe" do
    it "returns values it finds" do
      expect(configuration.safe(:thing, :other_thing)).to eq(build(third_thing: true))
    end

    it "returns an empty config object when it can't find something" do
      dug = configuration.safe(:non, :existant, :thing)
      expect(dug).to be_instance_of(described_class)
      expect(dug).to eq(empty)
    end
  end

  describe "when environmental overrides are present" do
    around do |example|
      ENV["THING_OTHER_THING_THIRD_THING"] = nil
      example.run
      ENV["THING_OTHER_THING_THIRD_THING"] = nil
    end

    describe "#dig" do
      it "returns the ENV override from a root-level config" do
        expect {
          ENV["THING_OTHER_THING_THIRD_THING"] = "false"
        }.to change {
          configuration.dig(:thing, :other_thing, :third_thing)
        }.from(true).to("false")
      end

      it "returns the ENV override from a child config" do
        expect {
          ENV["THING_OTHER_THING_THIRD_THING"] = "false"
        }.to change {
          configuration.thing.dig(:other_thing, :third_thing)
        }.from(true).to("false")
      end
    end

    describe "direct accessors" do
      it "return the ENV override from the accessor" do
        expect {
          ENV["THING_OTHER_THING_THIRD_THING"] = "false"
        }.to change {
          described_class.new(settings).thing.other_thing.third_thing
        }.from(true).to("false")
      end
    end
  end
end
