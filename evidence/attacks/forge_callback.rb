# Tests the alarms in docs/hardening.md, "When an alarm sends an email".
# Each round starts a real login to get a valid state, then calls
# /auth/callback with that state and a fake code. Cognito refuses the code,
# so the app logs "Token exchange failed" and answers 401.
# 15 rounds (the default) fire litepress-failed-logins (10 in a minute).
# 20 or more rounds also fire litepress-unauthorized (20 in a minute).
# Expected output: one "401 Token exchange failed" line per round.
# Usage: ruby evidence/attacks/forge_callback.rb [rounds]

require "net/http"
require "uri"

BASE   = URI("https://litepress.bayram.link")
ROUNDS = (ARGV[0] || 15).to_i

def cookies_from(response, cookies_hash)
  Array(response.get_fields("set-cookie")).each do |line|
    name, value = line.split(";").first.split("=", 2)
    cookies_hash[name] = value
  end
end

Net::HTTP.start(BASE.host, BASE.port, use_ssl: true) do |http|
  ROUNDS.times do |round|
    cookies_hash = {}

    # 1. Home page: session cookie and CSRF token
    home = http.get("/")
    cookies_from(home, cookies_hash)
    token = home.body[/name="csrf-token" content="([^"]+)"/, 1]

    # 2. Start a login: the app answers with a redirect to Cognito that carries state
    login = Net::HTTP::Post.new("/login")
    login["Cookie"] = cookies_hash.map { |k, v| "#{k}=#{v}" }.join("; ")
    login.set_form_data("authenticity_token" => token)
    started = http.request(login)
    cookies_from(started, cookies_hash)
    state = URI.decode_www_form(URI(started["location"]).query).to_h["state"]

    # 3. Callback with the valid state and a fake code
    callback = Net::HTTP::Get.new("/auth/callback?#{URI.encode_www_form(state: state, code: "fake")}")
    callback["Cookie"] = cookies_hash.map { |k, v| "#{k}=#{v}" }.join("; ")
    result = http.request(callback)

    puts "#{round + 1}: #{result.code} #{result.body.strip}"
  end
end
