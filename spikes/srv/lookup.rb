# Looks up names given as TYPE:NAME and prints what they answer.
# Usage: lookup HOST PORT TIMEOUT TYPE:NAME...   (HOST - reads /etc/resolv.conf)
require "mongo/srv"

hosts = ARGV[0] == "-" ? Mongo::Srv::Resolver.nameservers : [ARGV[0]]
resolver = Mongo::Srv::Resolver.new(ARGV[2].to_f, hosts, ARGV[1].to_i)
ARGV.drop(3).each do |asked|
  type, name = asked.split(":", 2)
  puts "#{type} #{name}"
  begin
    lines = [""]
    lines.clear
    if type == "srv"
      resolver.srv(name).each { |r| lines << "  #{r.priority} #{r.weight} #{r.target}:#{r.port}" }
    else
      resolver.txt(name).each { |text| lines << "  #{text.inspect}" }
    end
    lines.sort.each { |line| puts line }
    puts "  (none)" if lines.empty?
  rescue Mongo::Srv::DNSError => e
    # Resolv::DNS answers a failed lookup with no records. So does this, but
    # it says why.
    puts "  (none)"
    warn "#{asked}: #{e.message}"
  end
end
