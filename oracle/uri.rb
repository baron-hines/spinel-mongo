# Twin of test/uri_test.rb through the mongo gem's Mongo::URI. The gem's
# warnings for options it drops go to its logger, which is silenced. Its
# DNS resolver answers from the same script.
require "mongo"
require_relative "../test/support/uri_cases"

Mongo::Logger.logger.level = Logger::FATAL

class Resolv::DNS
  def getresources(name, type)
    if type == Resource::IN::SRV
      srv_answers(name).map { |target, port| Resource::IN::SRV.new(0, 0, port, Name.create(target)).tap { |r| r.instance_variable_set(:@ttl, 60) } }
    else
      txt_answers(name).map { |text| Resource::IN::TXT.new(text) }
    end
  end
end

uri_cases.each do |s|
  puts s
  begin
    u = Mongo::URI.get(s)
    c = u.credentials
    uri_print(u.servers, c[:user], c[:password], u.database, u.uri_options)
  rescue Mongo::Error::InvalidURI => e
    uri_print_error(e)
  end
end

srv_uri_cases.each do |s|
  puts s
  begin
    u = Mongo::URI.get(s)
    c = u.credentials
    uri_print(u.servers, c[:user], c[:password], u.database, u.uri_options)
    # Its keys are symbols and strings side by side until the client reads
    # them into one of these.
    srv_uri_print_client(Mongo::Options::Redacted.new(u.client_options))
  rescue Mongo::Error => e
    uri_print_error(e)
  end
end
