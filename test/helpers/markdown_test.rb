require "test_helper"

# INPUT-6 in docs/security-requirements.md (threat A7).
class MarkdownTest < ActionView::TestCase
  tests ApplicationHelper

  test "renders ordinary Markdown" do
    html = markdown("# Title\n\n**bold**, *italic*, `code`\n\n- one\n- two")

    assert_includes html, "<h1>Title</h1>"
    assert_includes html, "<strong>bold</strong>"
    assert_includes html, "<em>italic</em>"
    assert_includes html, "<code>code</code>"
    assert_includes html, "<li>one</li>"
  end

  test "keeps a normal link and marks it nofollow" do
    html = markdown("[site](https://example.com)")

    assert_includes html, 'href="https://example.com"'
    assert_includes html, 'rel="nofollow noopener"'
  end

  test "never outputs a script element" do
    assert_not_includes markdown("<script>alert(1)</script>"), "<script"
    assert_not_includes markdown("<SCRIPT SRC=https://evil.example/x.js></SCRIPT>").downcase, "<script"
  end

  test "never outputs event-handler attributes" do
    [
      '<img src=x onerror="alert(1)">',
      '<a href="https://example.com" onclick="alert(1)">x</a>',
      '<svg onload="alert(1)">'
    ].each do |payload|
      html = Nokogiri::HTML5.fragment(markdown(payload))
      handlers = html.css("*").flat_map { |node| node.attribute_nodes.map(&:name) }.grep(/\Aon/i)
      assert_empty handlers, "event handler survived for #{payload}"
    end
  end

  test "drops javascript and data links, however they are written" do
    [
      "[x](javascript:alert(1))",
      "[x](JaVaScRiPt:alert(1))",
      "[x](&#106;avascript:alert(1))",
      "[x](data:text/html;base64,PHNjcmlwdD5hbGVydCgxKTwvc2NyaXB0Pg==)",
      '<a href="javascript:alert(1)">x</a>'
    ].each do |payload|
      hrefs = Nokogiri::HTML5.fragment(markdown(payload)).css("a").map { |a| a["href"].to_s }
      assert hrefs.none? { |href| href.match?(/\A\s*(javascript|data):/i) }, "dangerous link survived for #{payload}"
    end
  end

  test "removes elements outside the allowlist" do
    html = markdown('<iframe src="https://evil.example"></iframe><style>body{}</style><form><input></form>')

    %w[<iframe <style <form <input].each { |tag| assert_not_includes html, tag }
  end
end

class MarkdownPageTest < ActionDispatch::IntegrationTest
  include FakeCognito

  test "the post page renders bodies and comments through the safe Markdown helper" do
    author = User.create!(sub: "bob", iss: issuer, roles: %w[reader author], name: "Bob")
    post_record = Post.create!(title: "T", body: "**bold** <script>alert(1)</script>", author: author, status: "published")
    post_record.comments.create!(user: author, body: "_nice_ <img src=x onerror=alert(1)>")

    get post_path(post_record)

    assert_response :success
    assert_select ".post-body strong", "bold"
    assert_select ".comment-body em", "nice"
    assert_select "main script", count: 0
    assert_select "main img", count: 0
  end
end
