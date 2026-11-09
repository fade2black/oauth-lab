# Keep session data on the server (in Rails.cache).
# The browser's cookie holds only a random session ID.
Rails.application.config.session_store :cache_store,
  key: "_oauth_lab_session",
  expire_after: 1.hour, # session ends after 1 hour without activity
  same_site: :lax       # cookie sent on normal navigations (needed for the OAuth redirect back), not on cross-site background requests
