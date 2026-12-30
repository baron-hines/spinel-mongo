# Checks sig/mongo.rbs against the driver: every method it types exists
# where it says, with as many required and optional arguments, and every
# class it names is one. Dual-runtime: both list the methods, and CRuby,
# where a class can be asked by name, does the checking.
#
# Usage: ruby test/sig_test.rb       (from the repo root)

# One method of the signatures.
class SigMethod
  attr_reader :owner, :name, :singleton, :required, :optional

  def initialize(owner, name, singleton, required, optional)
    @owner = owner
    @name = name
    @singleton = singleton
    @required = required
    @optional = optional
  end

  def label
    @owner + (@singleton ? "." : "#") + @name
  end

  def arguments
    @required.to_s + " required, " + @optional.to_s + " optional"
  end
end

# The arguments between the first "(" and its ")", split at the commas
# that are in no bracket of their own.
def sig_arguments(signature)
  list = []
  depth = 0
  text = ""
  signature.each_char do |c|
    depth -= 1 if c == ")" || c == "]"
    break if depth == 0 && c == ")"
    if c == "," && depth == 1
      list.push(text)
      text = ""
    elsif depth > 0
      text += c
    end
    depth += 1 if c == "(" || c == "["
  end
  list.push(text) if text.strip != ""
  list
end

lines = []
File.read("sig/mongo.rbs").split("\n").each do |line|
  code = line.strip
  lines.push(code) unless code == "" || code.start_with?("#")
end

methods = []
scope = []
lines.each do |code|
  if code.start_with?("module ") || code.start_with?("class ")
    scope.push(code.split(" ")[1].to_s)
  elsif code == "end"
    scope.pop
  elsif code.start_with?("def ")
    colon = code.index(": ")
    name = code[4, colon - 4].to_s
    singleton = name.start_with?("self.")
    name = name[5, name.length - 5].to_s if singleton
    optional = 0
    arguments = sig_arguments(code[colon + 2, code.length - colon - 2].to_s)
    arguments.each { |a| optional += 1 if a.strip.start_with?("?") }
    methods.push(SigMethod.new(scope.join("::"), name, singleton, arguments.length - optional, optional))
  else
    puts "not read: " + code
    exit 1
  end
end
methods.each { |m| puts m.label + ": " + m.arguments }
puts methods.length.to_s + " methods"

if RUBY_ENGINE == "ruby"
  $LOAD_PATH.unshift(File.expand_path("..", __dir__))
  require "bigdecimal"
  require "mongo/client"

  wrong = []
  methods.each do |m|
    owner = Object.const_get(m.owner)
    found = m.singleton ? owner.method(m.name) : owner.instance_method(m.name)
    kinds = found.parameters.map(&:first)
    has = "#{kinds.count(:req)} required, #{kinds.count(:opt)} optional"
    wrong << "#{m.label} takes #{has}, not #{m.arguments}" if has != m.arguments
  rescue NameError
    wrong << "#{m.label} isn't in the driver"
  end
  lines.join("\n").scan(/\b[A-Z]\w*(?:::[A-Z]\w*)+/).uniq.each do |name|
    wrong << "#{name} isn't in the driver" unless Object.const_defined?(name)
  end
  puts wrong
  exit 1 if wrong.any?
end
