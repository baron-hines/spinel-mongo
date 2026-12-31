# Documents that must raise rather than be written, because nothing could
# read them back. Shared with the twin, oracle/bson_unencodable.rb, which
# encodes with the gem. The last three are close to those and valid.

def bson_unencodable_cases
  [
    ["bogus byte in a value", { "a" => "ab\xFFc" }],
    ["bogus byte in a key", { "ab\xFFc" => 1 }],
    ["bogus byte in an array", { "a" => ["x", "ab\xFFc"] }],
    ["bogus byte in a nested value", { "a" => { "b" => "\xFF" } }],
    ["bogus byte in a nested key", { "a" => { "\xFF" => 1 } }],
    ["bogus byte marked binary", { "a" => "\xFF".b }],
    ["character cut short", { "a" => "\xE6\xA9" }],
    ["half a surrogate pair", { "a" => "\xED\xA0\x80" }],
    ["past the last character", { "a" => "\xF4\x90\x80\x80" }],
    ["nul in a key", { "a\0b" => 1 }],
    ["nul and a bogus byte in a key", { "a\0\xFF" => 1 }],
    ["nul in a value", { "a" => "a\0b" }],
    ["characters of two to four bytes", { "\u00e9" => "\u00e9\u6a5f\u{1f682}" }],
    ["ASCII marked binary", { "a" => "abc".b }]
  ]
end
