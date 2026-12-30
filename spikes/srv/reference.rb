# lookup.rb again, through Ruby's Resolv::DNS, which the mongo gem uses.
# CRuby only.
require "resolv"

options = ARGV[0] == "-" ? nil : { nameserver_port: [[ARGV[0], ARGV[1].to_i]], search: [], ndots: 1 }
resolver = Resolv::DNS.new(options)
resolver.timeouts = ARGV[2].to_f
ARGV.drop(3).each do |asked|
  type, name = asked.split(":", 2)
  puts "#{type} #{name}"
  begin
    lines =
      if type == "srv"
        resolver.getresources(name, Resolv::DNS::Resource::IN::SRV)
                .map { |r| "  #{r.priority} #{r.weight} #{r.target}:#{r.port}" }
      else
        resolver.getresources(name, Resolv::DNS::Resource::IN::TXT).map { |r| "  #{r.strings.join.inspect}" }
      end
    puts lines.sort
    puts "  (none)" if lines.empty?
  rescue Resolv::ResolvError
    puts "  failed"
  end
end
