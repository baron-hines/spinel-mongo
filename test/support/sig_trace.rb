# Loaded beside an example by examples/run.sh when it runs through the
# gem: every method of the gem the example calls must be in sig/mongo.rbs,
# and each call must keep to its types. Fails the run otherwise.
require "mongo"
require_relative "sigs"

# What only the gem has, for BSON.decode.
GEM_ONLY = ["BSON::ByteBuffer#initialize", "BSON::Document.from_bson"].freeze

from_example = ->(location) { location && location.path.include?("examples/") }
sigs = Sigs.new
sigs.entries.each { |e| sigs.watch(e, from_example) unless e.label == "BSON.decode" }
known = sigs.entries.map(&:label)

trace = TracePoint.new(:call, :c_call) do |t| # c_call for an attr_reader
  owner = t.self.is_a?(Module) ? t.self : t.self.class
  next unless owner.to_s.match?(/\A(Mongo|BSON)\b/) && t.defined_class.to_s.match?(/\A(#<Class:)?(Mongo|BSON|#<Module)\b/)
  next unless from_example.call(caller_locations(t.event == :call ? 2 : 1, 1)&.first)
  mark = t.self.is_a?(Module) ? "." : "#"
  labels = owner.ancestors.map { |a| "#{a}#{mark}#{t.method_id}" }
  labels = ["#{owner}.#{t.method_id}"] + labels if mark == "."
  sigs.errors << "#{owner}#{mark}#{t.method_id} isn't in it, and an example calls it" if (labels & (known + GEM_ONLY)).empty?
end
trace.enable
at_exit do
  trace.disable
  failed = !sigs.report($stderr)
  exit(1) if failed
end
