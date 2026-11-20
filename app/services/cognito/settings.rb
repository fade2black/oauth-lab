module Cognito
  # Where the app finds its Cognito settings. In production OpenTofu passes
  # them as environment variables, because they change every time the user
  # pool is recreated. In development they come from the Rails credentials.
  module Settings
    module_function

    def issuer        = fetch(:issuer)        # https://cognito-idp.<region>.amazonaws.com/<pool id>
    def client_id     = fetch(:client_id)
    def client_secret = fetch(:client_secret)
    def login_domain  = fetch(:login_domain)  # https://<prefix>.auth.<region>.amazoncognito.com

    def fetch(name)
      ENV["COGNITO_#{name.upcase}"].presence ||
        Rails.application.credentials.dig(:cognito, name) ||
        raise(KeyError, "Cognito #{name} is not configured")
    end
  end
end
