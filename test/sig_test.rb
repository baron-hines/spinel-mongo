# Checks sig/mongo.rbs against the driver. Dual-runtime: both count the
# methods it types, and CRuby, where a class can be asked by name, runs
# test/support/sig_check.rb, which calls each one through a pretend mongod
# and holds the arguments, the results and the blocks to the types.
#
# It can't find a type that is wider than it need be and still true
# (Numeric for Integer), or the wrong type inside a Hash or an Array that
# is typed as holding anything. That the examples call no method without
# a signature is checked by examples/run.sh, which has a mongod.
#
# Usage: ruby test/sig_test.rb       (from the repo root)
methods = 0
File.read("sig/mongo.rbs").split("\n").each do |line|
  methods += 1 if line.strip.start_with?("def ")
end
puts methods.to_s + " methods"

if RUBY_ENGINE == "ruby"
  exit 1 unless system("ruby", File.join(__dir__, "support", "sig_check.rb"))
end
