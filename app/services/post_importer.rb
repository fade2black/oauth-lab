# Fetches the text for a new post from a URL an author supplied (INPUT-3,
# INPUT-4, threat A3). The ssrf_filter gem resolves the hostname, refuses
# loopback, private, link-local, and other non-public addresses, connects to
# the address it checked (so DNS rebinding fails), and checks every redirect
# again. This class adds the scheme, content-type, size, and time limits.
class PostImporter
  class Error < StandardError; end

  MAX_URL_LENGTH = 2000
  MAX_BYTES = 100.kilobytes
  TIME_LIMIT = 5 # seconds
  CONTENT_TYPES = %w[text/plain text/markdown].freeze

  # Everything a hostile or broken remote server can make the fetch raise.
  FAILURES = [
    SsrfFilter::Error, URI::Error, SocketError, SystemCallError, IOError,
    Timeout::Error, OpenSSL::SSL::SSLError, Net::ProtocolError, Net::HTTPBadResponse
  ].freeze

  # Returns the fetched text, or raises PostImporter::Error.
  def self.fetch(url)
    raise Error, "URL is longer than #{MAX_URL_LENGTH} characters" if url.length > MAX_URL_LENGTH
    raise Error, "URL has no host" if URI(url).host.blank?

    # The whole fetch, redirects included, gets TIME_LIMIT seconds.
    body = +""
    response = Timeout.timeout(TIME_LIMIT) do
      SsrfFilter.get(url, scheme_whitelist: %w[https], max_redirects: 3) do |res|
        body = +"" # each redirect hop starts empty
        # The body arrives piece by piece. Stop as soon as it passes the limit,
        # so a huge file is never held in memory.
        res.read_body do |chunk|
          body << chunk
          raise Error, "body is larger than #{MAX_BYTES} bytes" if body.bytesize > MAX_BYTES
        end
      end
    end

    raise Error, "server answered #{response.code}" unless response.is_a?(Net::HTTPSuccess)
    raise Error, "content type #{response.content_type.inspect} is not text" unless CONTENT_TYPES.include?(response.content_type)

    text = body.force_encoding(Encoding::UTF_8)
    # PostgreSQL text columns reject NUL bytes, and the body must be real text.
    raise Error, "body is not UTF-8 text" unless text.valid_encoding? && !text.include?("\0")

    text
  rescue *FAILURES => e
    raise Error, "#{e.class}: #{e.message}"
  end
end
