require "net/http"

module Cognito
  # Reads Cognito's OpenID Connect discovery document and its public signing keys.
  class Discovery
    class << self
      def config
        Rails.cache.fetch("cognito:discovery", expires_in: 24.hours) do
          document = fetch_json("#{Settings.issuer}/.well-known/openid-configuration")

          # The issuer must be exactly our user pool. Otherwise the app would
          # trust tokens from someone else's pool.
          unless document["issuer"] == Settings.issuer
            raise "Unexpected issuer in discovery document: #{document["issuer"]}"
          end

          document
        end
      end

      def jwks
        Rails.cache.fetch("cognito:jwks", expires_in: 24.hours) do
          fetch_json(config.fetch("jwks_uri"))
        end
      end

      private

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
