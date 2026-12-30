# The mongo gem's error classes that spinel-mongo raises, with the gem's
# messages, plus ProtocolError for a reply the driver can't read, which
# the gem has no class for, and Mongo::Auth::Unauthorized, which the gem
# keeps outside Mongo::Error. Later layers add theirs here.
#
# OperationFailure and BulkWriteError build their messages from a reply
# the way the gem's Mongo::Error::Parser does, so a program sees the
# gem's text: "[59:CommandNotFound]: no such command: 'nope'".
module Mongo
  class Error < StandardError
    # A reply whose declared length is over the limit, checked as soon
    # as its first four bytes arrive.
    class MaxMessageSize < Error
      MESSAGE = "Message exceeds allowed max message size."

      def initialize(max_size)
        super(MESSAGE + " The max is " + max_size.to_s + ".")
      end
    end

    # A reply with an op code other than OP_MSG's.
    class UnsupportedMessageType < Error
    end

    # A reply that breaks the OP_MSG framing: a length that can't hold
    # the header, a section past the end of the message, an unknown
    # section kind or required flag, or a flag the driver never asks for.
    # The byte stream can't be trusted after one, so the connection is
    # closed.
    class ProtocolError < Error
    end

    # A reply to another request than the one just sent. The connection
    # is closed, since the stream is out of step.
    class UnexpectedResponse < Error
      def initialize(expected_response_to, response_to)
        super("Unexpected response. Got response for request ID " + response_to.to_s +
              " but expected response for request ID " + expected_response_to.to_s)
      end
    end

    # A server older than the driver supports.
    class UnsupportedFeatures < Error
    end

    # Nothing to talk to: the connect was refused or timed out, or the
    # handshake failed. The gem raises this after its 30 seconds of server
    # selection; this driver raises it at once.
    class NoServerAvailable < Error
    end

    # The connection broke: the server closed it, or a write failed.
    class SocketError < Error
    end

    class TimeoutError < Error
    end

    # No reply within socket_timeout. The connection is closed, so a late
    # reply can't be read as the answer to the next command.
    class SocketTimeoutError < TimeoutError
    end

    # A reply that says the command failed: ok isn't 1, or it carries
    # write errors or a write concern error. code and code_name are the
    # server's, or nil when it sent none.
    class OperationFailure < Error
      def initialize(message, code, code_name, server_message, document)
        super(message)
        @code = code
        @code_name = code_name
        @server_message = server_message
        @document = document
      end

      def code
        @code
      end

      def code_name
        @code_name
      end

      # The server's own text, without the [code:codeName] prefix.
      def server_message
        @server_message
      end

      # The whole reply.
      def document
        @document
      end

      # Whether a reply is a failure, by the gem's rule: ok isn't 1, or
      # there are messages to report even though it is.
      def self.failure?(reply)
        reply["ok"] != 1 || OperationFailure.server_text(reply) != ""
      end

      def self.from_reply(reply)
        text = OperationFailure.server_text(reply)
        code = nil
        code_name = nil
        if reply["ok"] != 1
          code = reply["code"]
          code_name = reply["codeName"]
        end
        wce = reply["writeConcernError"]
        if code.nil? && code_name.nil? && wce.is_a?(Hash)
          code = wce["code"]
          code_name = wce["codeName"]
        end
        errors = reply["writeErrors"]
        if code.nil? && code_name.nil? && errors.is_a?(Array) && errors.length > 0
          codes = []
          errors.each do |e|
            codes.push(e["code"]) if e.is_a?(Hash) && !e["code"].nil?
          end
          if codes.length > 0 && codes.uniq.length == 1
            code = codes[0]
            errors.each do |e|
              code_name = e["codeName"] if code_name.nil? && e.is_a?(Hash)
            end
          end
        end
        OperationFailure.new(OperationFailure.build_message(code, code_name, text),
                             code, code_name, text, reply)
      end

      # The gem's Parser#build_message.
      def self.build_message(code, code_name, text)
        if !code_name.nil? && !code.nil?
          "[" + code.to_s + ":" + code_name.to_s + "]: " + text
        elsif !code_name.nil?
          "[" + code_name.to_s + "]: " + text
        elsif !code.nil?
          "[" + code.to_s + "]: " + text
        else
          text
        end
      end

      # The gem's Parser message: $err, err, errmsg, each write error's
      # errmsg, then the write concern error's, joined with ", ".
      def self.server_text(reply)
        parts = []
        ["$err", "err", "errmsg"].each do |k|
          v = reply[k]
          parts.push(v) if v.is_a?(String)
        end
        errors = reply["writeErrors"]
        if errors.is_a?(Array)
          errors.each do |e|
            parts.push(e["errmsg"]) if e.is_a?(Hash) && e["errmsg"].is_a?(String)
          end
        end
        wce = reply["writeConcernError"]
        parts.push(wce["errmsg"]) if wce.is_a?(Hash) && wce["errmsg"].is_a?(String)
        text = ""
        parts.each do |part|
          # The gem's Parser#append, which joins once the text is longer
          # than one character.
          text = text.length > 1 ? text + ", " + part : text + part
        end
        text
      end
    end

    # Write errors from a write of many documents. result is the reply,
    # with writeErrors and the counts.
    class BulkWriteError < Error
      def initialize(result)
        super(BulkWriteError.build_message(result))
        @result = result
      end

      def result
        @result
      end

      # The gem's BulkWriteError message: up to ten "[code]: errmsg"
      # fragments, "..." past ten, and "Multiple errors: " before more
      # than one.
      def self.build_message(result)
        errors = result["writeErrors"]
        return "Mongo::Error::BulkWriteError" unless errors.is_a?(Array)
        fragment = ""
        cut_short = false
        i = 0
        while i < errors.length && i < 10
          e = errors[i]
          fragment = fragment + "; " if fragment.length > 0
          if e.is_a?(Hash)
            fragment = fragment + "[" + e["code"].to_s + "]: " + e["errmsg"].to_s
          end
          if fragment.length > 3000
            cut_short = i < (errors.length < 9 ? errors.length : 9)
            break
          end
          i += 1
        end
        fragment = fragment + "..." if errors.length > 10 || cut_short
        fragment = "Multiple errors: " + fragment if errors.length > 1
        fragment
      end
    end

    # A document larger than the server's maxBsonObjectSize, refused
    # before anything is sent.
    # A connection string the driver can't read, with the gem's message:
    # the string with its credentials hidden, what is wrong, the format
    # when the gem gives it, and the manual's page.
    class InvalidURI < Error
      FORMAT = "mongodb://[username:password@]host1[:port1][,host2[:port2],...[,hostN[:portN]]][/[database][?options]]"
      HELP = "https://www.mongodb.com/docs/manual/reference/connection-string/"

      def initialize(uri, details, format = "")
        message = "Bad URI: " + InvalidURI.redact(uri) + "\n" + details + "\n"
        message += "MongoDB URI must be in the following format: " + format + "\n" unless format == ""
        super(message + "Please see the following URL for more information: " + HELP + "\n")
      end

      # The string with anything between the scheme and the last @ before
      # the first /, ? or # replaced by <credentials>, as the gem's
      # Mongo::URI.redact does.
      def self.redact(string)
        lower = string.downcase
        scheme = ""
        scheme = "mongodb://" if lower.start_with?("mongodb://")
        scheme = "mongodb+srv://" if lower.start_with?("mongodb+srv://")
        return string if scheme == ""
        rest = string[scheme.length, string.length - scheme.length]
        stop = rest.length
        ["/", "?", "#"].each do |c|
          i = rest.index(c)
          stop = i if !i.nil? && i < stop
        end
        at = rest[0, stop].rindex("@")
        return string if at.nil?
        string[0, scheme.length] + "<credentials>@" + rest[at + 1, rest.length - at - 1]
      end
    end

    # The SRV lookup of a mongodb+srv string found no servers.
    class NoSRVRecords < Error
    end

    # An SRV record names a server outside the string's domain.
    class MismatchedDomain < Error
    end

    # The TXT record of a mongodb+srv string's host can't be used.
    class InvalidTXTRecord < Error
    end

    class MaxBSONSize < Error
      MESSAGE = "The document exceeds maximum allowed BSON size"

      def initialize(msg = MESSAGE)
        super(msg)
      end
    end

    # The gem's base for authentication errors. It is a RuntimeError, not
    # a Mongo::Error, so `rescue Mongo::Error` doesn't catch it.
    class AuthError < RuntimeError
    end

    # A SCRAM reply that breaks the conversation: a malformed payload, or
    # no done: true after the last step.
    class InvalidServerAuthResponse < AuthError
    end

    # The server's nonce doesn't extend the one the client sent.
    class InvalidNonce < Error
      def initialize(nonce, rnonce)
        super("Expected server rnonce '" + rnonce + "' to start with client nonce '" + nonce + "'.")
        @nonce = nonce
        @rnonce = rnonce
      end

      def nonce
        @nonce
      end

      def rnonce
        @rnonce
      end
    end

    # The server's final message proves it doesn't know the password.
    class InvalidSignature < Error
      def initialize(verifier, server_signature)
        super("Expected server verifier '" + verifier + "' to match '" + server_signature + "'.")
        @verifier = verifier
        @server_signature = server_signature
      end

      def verifier
        @verifier
      end

      def server_signature
        @server_signature
      end
    end

    class InsufficientIterationCount < Error
      def self.message(required_count, given_count)
        "This auth mechanism requires an iteration count of " + required_count.to_s +
          ", but the server only requested " + given_count.to_s
      end
    end

    class MissingScramServerSignature < Error
      def initialize(msg = "Server signaled completion of SCRAM conversation without providing ServerSignature")
        super(msg)
      end
    end
  end

  module Auth
    # Credentials the driver can't use, found before connecting.
    class InvalidConfiguration < Mongo::Error::AuthError
    end

    # An auth_mech other than :scram256 and :scram, the two this driver
    # has. The gem's message lists its own mechanisms; this one lists
    # these two.
    class InvalidMechanism < InvalidConfiguration
      def initialize(mechanism)
        super(mechanism + " is invalid, please use one of the following mechanisms: :scram, :scram256")
      end
    end

    # The server refused the credentials, or a SCRAM step failed on its
    # side. code is the server's, or nil.
    class Unauthorized < Mongo::Error::AuthError
      def initialize(message, code)
        super(message)
        @code = code
      end

      def code
        @code
      end

      # The gem's message, without the "used server" part:
      # "User app (mechanism: scram256) is not authorized to access
      # railyard (auth source: admin, used mechanism: SCRAM-SHA-256):
      # [18:AuthenticationFailed]: Authentication failed." The gem names
      # the mechanism twice, by its own symbol and by SCRAM's name, and so
      # it does when it negotiated the mechanism, since it fills in the
      # user's then.
      def self.build_message(user, database, auth_source, used, detail)
        msg = "User " + user + " (mechanism: " + (used == "SCRAM-SHA-1" ? "scram" : "scram256") + ")"
        msg = msg + " is not authorized to access " + database + " (auth source: " + auth_source +
              ", used mechanism: " + used + ")"
        msg = msg + ": " + detail if detail != ""
        msg
      end
    end
  end
end
