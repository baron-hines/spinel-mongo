# sig/mongo.rbs, for checking real calls against it. CRuby only, with the
# rbs gem that comes with Ruby.
require "bigdecimal"
require "rbs"
require "rbs/test"

class Sigs
  FILE = File.expand_path("../../sig/mongo.rbs", __dir__)

  # One method: the class or module it is on, and its type.
  Entry = Struct.new(:owner, :singleton, :name, :definition) do
    def label
      "#{owner}#{singleton ? '.' : '#'}#{name}"
    end

    def type
      definition.method_types.first
    end

    def positionals
      type.type.required_positionals + type.type.optional_positionals
    end
  end

  attr_reader :entries, :errors, :seen

  def initialize
    loader = RBS::EnvironmentLoader.new
    loader.add(library: "bigdecimal")
    loader.add(path: Pathname(FILE))
    @builder = RBS::DefinitionBuilder.new(env: RBS::Environment.from_loader(loader).resolve_type_names)
    @entries = []
    @errors = []
    @seen = Hash.new { |h, k| h[k] = [] } # the calls of each method, by label
    _, _, decls = RBS::Parser.parse_signature(File.read(FILE))
    decls.each { |d| read(d, "") }
  end

  def read(decl, outer)
    owner = outer + decl.name.to_s
    decl.members.each do |m|
      if m.is_a?(RBS::AST::Members::MethodDefinition)
        name = RBS::TypeName.parse("::" + owner)
        definition = m.singleton? ? @builder.build_singleton(name) : @builder.build_instance(name)
        @entries << Entry.new(owner, m.singleton?, m.name, definition.methods.fetch(m.name))
      else
        read(m, owner + "::")
      end
    end
  end

  # Whether value is of type.
  def match?(value, type)
    RBS::Test::TypeCheck.new(self_class: Object, builder: @builder, sample_size: nil, unchecked_classes: []).value(value, type)
  end

  # Checks each call of an entry's method from here on: its arguments,
  # what it returns, and whether it takes a block and what it yields.
  # from, if given, says which callers count.
  def watch(entry, from = nil)
    sigs = self
    target = Object.const_get(entry.owner)
    target = target.singleton_class if entry.singleton
    name = entry.name
    target.prepend(Module.new do
      define_method(name) do |*args, &block|
        next super(*args, &block) if from && !from.call(caller_locations(1, 1).first)
        yields = []
        counted = block && proc do |*a|
          yields << RBS::Test::ArgumentsReturn.return(arguments: a, value: nil)
          block.call(*a)
        end
        result = super(*args, &counted)
        sigs.called(entry, args, result, yields, !block.nil?)
        result
      end
      ruby2_keywords(name)
    end)
  end

  def called(entry, args, result, yields, block)
    call = RBS::Test::CallTrace.new(method_name: entry.name, block_calls: yields, block_given: block,
                                    method_call: RBS::Test::ArgumentsReturn.return(arguments: args, value: result))
    check = RBS::Test::TypeCheck.new(self_class: Object, builder: @builder, sample_size: nil, unchecked_classes: [])
    check.overloaded_call(entry.definition, entry.label, call, errors: []).each do |e|
      @errors << RBS::Test::Errors.to_string(e)
    end
    @seen[entry.label] << [args, result]
  end

  # Prints what is wrong, and says whether nothing is.
  def report(out)
    out.puts @errors.uniq.map { |e| "sig/mongo.rbs: " + e }
    @errors.empty?
  end
end
