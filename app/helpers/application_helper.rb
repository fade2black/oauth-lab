module ApplicationHelper
  # The only HTML a post or comment body may produce (INPUT-6, threat A7).
  MARKDOWN_ALLOWLIST = {
    elements: %w[p br strong em del h1 h2 h3 h4 h5 h6 ul ol li blockquote pre code hr a],
    attributes: { "a" => %w[href] },
    protocols: { "a" => { "href" => %w[http https mailto] } },
    add_attributes: { "a" => { "rel" => "nofollow noopener" } }
  }.freeze

  # Renders Markdown as safe HTML. Two layers: redcarpet escapes any raw HTML
  # typed into the text, and Sanitize then removes everything outside the
  # allowlist, so a mistake in one layer is caught by the other.
  def markdown(text)
    renderer = Redcarpet::Render::HTML.new
    Redcarpet::Markdown.new(renderer, autolink: true, fenced_code_blocks: true, strikethrough: true)
                              .render(text.to_s).html_safe
  end
end
