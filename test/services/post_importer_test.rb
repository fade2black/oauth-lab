require "test_helper"

# INPUT-4 in docs/security-requirements.md (threat A3). URLs use IP addresses
# or localhost, which resolve without DNS; WebMock answers for the server.
class PostImporterTest < ActiveSupport::TestCase
  PUBLIC = "https://93.184.216.34"

  def assert_rejected(url)
    assert_raises(PostImporter::Error) { PostImporter.fetch(url) }
  end

  test "fetches a public text file" do
    stub_request(:get, "#{PUBLIC}/post.md")
      .to_return(body: "# Hello", headers: { "Content-Type" => "text/plain; charset=utf-8" })

    assert_equal "# Hello", PostImporter.fetch("#{PUBLIC}/post.md")
  end

  test "accepts text/markdown" do
    stub_request(:get, "#{PUBLIC}/post.md")
      .to_return(body: "*hi*", headers: { "Content-Type" => "text/markdown" })

    assert_equal "*hi*", PostImporter.fetch("#{PUBLIC}/post.md")
  end

  test "rejects plain http without making a request" do
    assert_rejected "http://93.184.216.34/post.md"
    assert_not_requested :any, /93\.184\.216\.34/
  end

  test "rejects other schemes" do
    assert_rejected "file:///etc/passwd"
    assert_rejected "ftp://93.184.216.34/post.md"
  end

  test "rejects internal addresses without making a request" do
    [
      "https://localhost/post.md",
      "https://127.0.0.1/post.md",
      "https://169.254.170.2/v4/task",       # ECS task metadata endpoint
      "https://169.254.169.254/latest/meta-data/", # EC2 instance metadata
      "https://10.0.1.5/post.md",
      "https://192.168.1.1/post.md",
      "https://[::1]/post.md",
      "https://[::ffff:127.0.0.1]/post.md"
    ].each do |url|
      assert_rejected url
    end
    assert_not_requested :any, /.*/
  end

  test "rejects a redirect to an internal address" do
    stub_request(:get, "#{PUBLIC}/post.md")
      .to_return(status: 302, headers: { "Location" => "https://169.254.170.2/v4/task" })

    assert_rejected "#{PUBLIC}/post.md"
    assert_not_requested :any, /169\.254/
  end

  test "rejects a redirect to plain http" do
    stub_request(:get, "#{PUBLIC}/post.md")
      .to_return(status: 302, headers: { "Location" => "http://93.184.216.34/other.md" })

    assert_rejected "#{PUBLIC}/post.md"
  end

  test "rejects a content type that is not text" do
    stub_request(:get, "#{PUBLIC}/page")
      .to_return(body: "<script>x</script>", headers: { "Content-Type" => "text/html" })

    assert_rejected "#{PUBLIC}/page"
  end

  test "rejects a body over 100 KB" do
    stub_request(:get, "#{PUBLIC}/big.txt")
      .to_return(body: "a" * (100.kilobytes + 1), headers: { "Content-Type" => "text/plain" })

    assert_rejected "#{PUBLIC}/big.txt"
  end

  test "rejects an error status" do
    stub_request(:get, "#{PUBLIC}/missing.md").to_return(status: 404, headers: { "Content-Type" => "text/plain" })

    assert_rejected "#{PUBLIC}/missing.md"
  end

  test "rejects a body that is not UTF-8 text" do
    stub_request(:get, "#{PUBLIC}/nul.txt")
      .to_return(body: "a\0b", headers: { "Content-Type" => "text/plain" })

    assert_rejected "#{PUBLIC}/nul.txt"
  end

  test "turns a timeout into a rejection" do
    stub_request(:get, "#{PUBLIC}/slow.md").to_timeout

    assert_rejected "#{PUBLIC}/slow.md"
  end

  test "rejects malformed and over-long URLs" do
    assert_rejected "https:///post.md"
    assert_rejected "not a url"
    assert_rejected "#{PUBLIC}/#{'a' * 2000}"
  end
end
