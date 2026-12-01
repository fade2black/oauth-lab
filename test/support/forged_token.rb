require "base64"
require "json"
require "openssl"

module ForgedToken
  def self.hs256(payload, key, header = {})
    encoded_header = Base64.urlsafe_encode64({ alg: "HS256" }.merge(header).to_json, padding: false)
    body           = Base64.urlsafe_encode64(payload.to_json, padding: false)
    signature      = OpenSSL::HMAC.digest("SHA256", key, "#{encoded_header}.#{body}")
    "#{encoded_header}.#{body}.#{Base64.urlsafe_encode64(signature, padding: false)}"
  end
end
