require "net/http"

module Entra
  # Reads Entra's OpenID Connect discovery document and Entra's public signing keys.
  class Discovery
    class << self
      # The discovery document: endpoints, issuer, jwks_uri.
      def config
        Rails.cache.fetch("entra:discovery", expires_in: 24.hours) do
          document = fetch_json(discovery_url)

          # The issuer must be exactly our tenant's issuer.
          # Otherwise our app would trust tokens from a different tenant.
          unless document["issuer"] == expected_issuer
            raise "Unexpected issuer in discovery document: #{document["issuer"]}"
          end

          document
        end
      end

      # Entra's public keys (JWKS), used to verify token signatures in step 7.
      def jwks
        Rails.cache.fetch("entra:jwks", expires_in: 24.hours) do
          fetch_json(config.fetch("jwks_uri"))
        end
      end

      def expected_issuer
        "https://login.microsoftonline.com/#{tenant_id}/v2.0"
      end

      private

      def tenant_id
        Rails.application.credentials.dig(:entra, :tenant_id)
      end

      def discovery_url
        "#{expected_issuer}/.well-known/openid-configuration"
      end

      def fetch_json(url)
        uri = URI(url)
        raise "Refusing to fetch over plain HTTP: #{url}" unless uri.scheme == "https"

        response = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                                   open_timeout: 5, read_timeout: 5) do |http|
          http.get(uri.request_uri)
        end
        raise "Fetching #{url} failed with HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

        JSON.parse(response.body)
      end
    end
  end
end
