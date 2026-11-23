require "test_helper"

# INPUT-1 and INPUT-2 in docs/security-requirements.md (threat A6).
class SearchTest < ActionDispatch::IntegrationTest
  include FakeCognito

  setup do
    @author = User.create!(sub: "bob", iss: issuer, roles: [ "author" ], name: "Bob")
  end

  def create_post(title, body: "text", status: "published")
    Post.create!(title: title, body: body, author: @author, status: status)
  end

  def result_titles
    css_select("tbody tr td:first-child").map { |cell| cell.text.strip }
  end

  test "anyone can search, matching the title or the body" do
    create_post("Rails tips")
    create_post("Other", body: "all about rails")
    create_post("Unrelated")

    get search_path, params: { q: "RAILS" }

    assert_response :success
    assert_equal [ "Other", "Rails tips" ].sort, result_titles.sort
  end

  test "a draft never appears, not even to its own author" do
    create_post("Secret rails draft", status: "draft")
    log_in_as("bob")

    get search_path, params: { q: "rails" }

    assert_response :success
    assert_empty result_titles
    assert_select "p", text: "No posts found."
  end

  test "an injection payload is treated as plain text" do
    create_post("Rails tips")
    create_post("Secret", status: "draft")

    get search_path, params: { q: "' OR 1=1 --" }

    assert_response :success
    assert_empty result_titles
  end

  test "a percent sign matches only a literal percent sign" do
    create_post("100% sure")
    create_post("Plain title")

    get search_path, params: { q: "%" }

    assert_equal [ "100% sure" ], result_titles
  end

  test "an underscore matches only a literal underscore" do
    create_post("snake_case")
    create_post("snakeXcase")

    get search_path, params: { q: "e_c" }

    assert_equal [ "snake_case" ], result_titles
  end

  test "at most 10 results are shown, newest first" do
    11.times { |i| create_post("rails #{i}").update!(created_at: i.hours.ago) }

    get search_path, params: { q: "rails" }

    assert_equal (0..9).map { |i| "rails #{i}" }, result_titles
  end

  test "text over 100 characters is rejected" do
    create_post("a" * 101)

    get search_path, params: { q: "a" * 101 }

    assert_response :unprocessable_content
    assert_empty result_titles
  end

  test "an empty query shows the form and no results" do
    create_post("Rails tips")

    get search_path

    assert_response :success
    assert_select "input[name=q]"
    assert_select "table", count: 0
  end

  test "a query sent as an array is treated as empty" do
    create_post("Rails tips")

    get search_path, params: { q: [ "rails" ] }

    assert_response :success
    assert_select "table", count: 0
  end
end
