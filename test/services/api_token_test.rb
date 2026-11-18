require "test_helper"

class ApiTokenTest < ActiveSupport::TestCase
  test "a token issued by Issuer verifies and returns the client_id" do
    token = ApiToken::Issuer.issue(client_id: "demo-client")

    assert_equal "demo-client", ApiToken::Verifier.verify(token)
  end

  test "rejects an alg:none forged token" do
    payload = decode_payload(ApiToken::Issuer.issue(client_id: "demo-client"))
    forged = JWT.encode(payload, nil, "none")

    assert_raises(ApiToken::Verifier::Invalid) { ApiToken::Verifier.verify(forged) }
  end

  test "rejects an RS256-to-HS256 confusion attack using the known public key" do
    payload = decode_payload(ApiToken::Issuer.issue(client_id: "demo-client"))
    forged = JWT.encode(payload, ApiToken.signing_key.public_key.to_pem, "HS256")

    assert_raises(ApiToken::Verifier::Invalid) { ApiToken::Verifier.verify(forged) }
  end

  test "rejects an expired token" do
    payload = decode_payload(ApiToken::Issuer.issue(client_id: "demo-client")).merge("exp" => 1.minute.ago.to_i)
    expired = JWT.encode(payload, ApiToken.signing_key, "RS256")

    assert_raises(ApiToken::Verifier::Invalid) { ApiToken::Verifier.verify(expired) }
  end

  test "rejects a token with the wrong audience" do
    payload = decode_payload(ApiToken::Issuer.issue(client_id: "demo-client")).merge("aud" => "someone-else")
    wrong_aud = JWT.encode(payload, ApiToken.signing_key, "RS256")

    assert_raises(ApiToken::Verifier::Invalid) { ApiToken::Verifier.verify(wrong_aud) }
  end

  test "rejects a blank token" do
    assert_raises(ApiToken::Verifier::Invalid) { ApiToken::Verifier.verify("") }
    assert_raises(ApiToken::Verifier::Invalid) { ApiToken::Verifier.verify(nil) }
  end

  private

  def decode_payload(token)
    JWT.decode(token, nil, false).first
  end
end
