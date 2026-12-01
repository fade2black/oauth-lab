ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest" # blocks all real HTTP requests in tests
require_relative "support/forged_token"
require_relative "support/fake_cognito"

# Tests never read the real, encrypted credentials: they run with these fake
# values instead, so they need no master key (CI does not have it) and can
# never leak a real secret. The JWT signing key is generated for each run.
Rails.application.credentials = ActiveSupport::OrderedOptions[
  cognito: ActiveSupport::OrderedOptions[
    issuer: "https://cognito-idp.eu-central-1.amazonaws.com/eu-central-1_test",
    client_id: "test-client-id",
    client_secret: "test-client-secret",
    login_domain: "https://litepress-test.auth.eu-central-1.amazoncognito.com"
  ],
  jwt: ActiveSupport::OrderedOptions[
    private_key: OpenSSL::PKey::RSA.generate(2048).to_pem
  ]
]

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Add more helper methods to be used by all tests here...
  end
end
