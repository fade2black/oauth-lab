def check(client_secret, client)
  # ruleid: timing-unsafe-compare
  client_secret == client.secret_digest
  # ruleid: timing-unsafe-compare
  digest(client_secret) == client.secret_digest
  # ruleid: timing-unsafe-compare
  params[:state] != oauth["state"]
  # ruleid: timing-unsafe-compare
  claims["nonce"].eql?(nonce)
  # ruleid: timing-unsafe-compare
  expected == provided_token
  # ruleid: timing-unsafe-compare
  claims["secret"] == "hunter2"
  # ruleid: timing-unsafe-compare
  params[:secret_key] == stored_key
  # ruleid: timing-unsafe-compare
  provided == ENV["AWS_SECRET_ACCESS_KEY"]
  # ok: timing-unsafe-compare
  ActiveSupport::SecurityUtils.secure_compare(digest(client_secret), client.secret_digest)
  # ruleid: timing-unsafe-compare
  claims["token_use"] == "id"
  # ok: timing-unsafe-compare
  post.status == "published"
end
