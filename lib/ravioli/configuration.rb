# frozen_string_literal: true

require "active_support/all"
require "ostruct"

module Ravioli
  class Configuration < OpenStruct
    # Positional, not a keyword: a keyword would turn `new(thing: 1)` into keyword arguments.
    def initialize(attributes = {}, key_path = nil)
      super({})
      @key_path = key_path
      append(attributes)
    end

    # Convert a hash to accessors and nested {Ravioli::Configuration} instances.
    #
    # @param [Hash, #each] key-value pairs to be converted to accessors
    def append(attributes = {})
      return unless attributes.respond_to?(:each)
      attributes.each do |key, value|
        self[key.to_sym] = cast(key.to_sym, value)
      end
    end

    def dig(*keys, safe: false)
      return safe(*keys) if safe

      fetch_env_key_for(keys) do
        keys.inject(self) do |value, key|
          value = value.try(:[], key)
          break if value.blank?
          value
        end
      end
    end

    def dig!(*keys)
      fetch(*keys) { raise KeyMissingError.new("Could not find value at key path #{keys.inspect}") }
    end

    def delete(key)
      delete_field(key.to_sym) { nil }
    end

    def fetch(*keys)
      dig(*keys) || yield
    end

    # Freezes nested configurations, arrays, hashes and strings too. Other objects (like a client
    # assigned during a build) are left alone, since freezing them could break them.
    def freeze
      table.each_value { |value| deep_freeze(value) }
      super
    end

    def pretty_print(printer = nil)
      table.pretty_print(printer)
    end

    def safe(*keys)
      fetch(*keys) { build(keys) }
    end

    private

    attr_reader :key_path

    def build(keys, attributes = {})
      child = self.class.new(attributes, key_path_for(keys))
      child.freeze if frozen?
      child
    end

    def cast(key, value)
      if value.is_a?(Hash)
        original_value = dig(*Array(key))
        transform = ->(value) { value.is_a?(self.class) ? value.table.deep_transform_values(&transform) : value }
        original_value = original_value.table.deep_transform_values(&transform) if original_value.is_a?(self.class)
        value = original_value.deep_merge(value.deep_symbolize_keys) if original_value.is_a?(Hash)
        build(key, value)
      else
        fetch_env_key_for(key) {
          if value.is_a?(Array)
            value.each_with_index.map { |subvalue, index| cast(Array(key) + [index], subvalue) }
          else
            value
          end
        }
      end
    end

    def deep_freeze(value)
      case value
      when Configuration, String then value.freeze
      when Array then value.each { |item| deep_freeze(item) }.freeze
      when Hash then value.each_value { |item| deep_freeze(item) }.freeze
      end
    end

    def fetch_env_key_for(keys, &block)
      env_key = key_path_for(keys).join("_").upcase
      ENV.fetch(env_key, &block)
    end

    def key_path_for(keys)
      Array(key_path) + Array(keys)
    end

    # Ruby 3's OStruct doesn't protect the `class` method ... which is dumb. Let's protect all
    # public instance methods; this will just prevent reader attrs from being written. Things are
    # still accessible via hash notation, e.g. `Rails.config[:class]`
    def is_method_protected!(name)
      return true if singleton_class.method_defined?(name)
      super
    end

    # rubocop:disable Style/MissingRespondToMissing
    def method_missing(method, *args, &block)
      return super unless args.empty?

      # Return proper booleans from query methods
      return send(method.to_s.chomp("?")).present? if method.to_s.ends_with?("?")

      # Try to find a matching ENV key
      fetch_env_key_for(method) { super(method, *args, &block) }
    end
    # rubocop:enable Style/MissingRespondToMissing
    # rubocop:enable Style/MethodMissingSuper
  end

  class KeyMissingError < StandardError; end
end
