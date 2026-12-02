require "test_helper"

class SecurityHeadersTest < ActionDispatch::IntegrationTest
  include FakeCognito

  test "pages for a logged-in user are not stored by the browser" do
    get root_path
    assert_not_includes response.headers["Cache-Control"], "no-store" # anonymous pages may be cached

    log_in_as("alice")
    get root_path
    assert_includes response.headers["Cache-Control"], "no-store" # PT-9, CWE-525
  end

  test "every page sends the security headers" do
    get root_path

    assert_equal "same-origin", response.headers["Referrer-Policy"] # attack 2
    assert_equal "DENY", response.headers["X-Frame-Options"]         # attack 9, old browsers

    csp = response.headers["Content-Security-Policy"]
    assert_includes csp, "frame-ancestors 'none'" # attack 9
    assert_includes csp, "script-src 'self'"
    assert_includes csp, "object-src 'none'"
  end
end
