module ApplicationHelper
  SITE_URL = "https://setdaily.app"
  SITE_NAME = "Set Daily"

  PRERENDERED = Rails.root.join("app/assets/builds/prerendered.json")
  CHUNKS = Rails.root.join("app/assets/builds/chunks.json")
  MODE_MODULES = {
    "puzzle" => "app/javascript/puzzle/PuzzleGame.tsx",
    "daily" => "app/javascript/daily/DailyGame.tsx",
    "solo" => "app/javascript/solitaire/SolitaireGame.tsx",
    "multiplayer" => "app/javascript/components/MultiplayerGame.tsx"
  }.freeze

  # The page's script, with an import map from each chunk's built name to its
  # fingerprinted one and preloads for the chunks this page needs first.
  def javascript_entry_tags
    game = controller_name == "home" && MODE_MODULES.key?(action_name)
    entry = game ? "application" : "site"
    @@chunks = nil unless Rails.env.production?
    @@chunks ||= CHUNKS.exist? ? JSON.parse(CHUNKS.read) : { "chunks" => [], "entries" => {}, "imports" => {} }
    prefix = Rails.application.config.assets.prefix
    paths = @@chunks["chunks"].index_with { |chunk| asset_path(chunk) }
    imports = paths.transform_keys { |chunk| "#{prefix}/#{chunk}" }

    wanted = ["app/javascript/#{entry}.ts"]
    wanted << MODE_MODULES[action_name] if game
    preloads = wanted.flat_map { |mod| chunk_tree(@@chunks["entries"][mod]) }.uniq & paths.keys

    safe_join([
      tag.script({ imports: imports }.to_json.html_safe, type: "importmap", nonce: content_security_policy_nonce),
      *preloads.map { |chunk| tag.link(rel: "modulepreload", href: paths[chunk]) },
      javascript_include_tag(entry, type: "module", preload_links_header: false)
    ], "\n")
  end

  def chunk_tree(file, seen = [])
    return seen if file.nil? || seen.include?(file)

    seen << file
    @@chunks["imports"].fetch(file, []).each { |dep| chunk_tree(dep, seen) }
    seen
  end

  # The game's header as HTML, rendered from the same React component at
  # build time (script/prerender.tsx), so it paints with the page instead of
  # popping in when the script runs. React replaces it with the live one in
  # the same frame. Empty when the build hasn't made it (e.g. tests).
  def prerendered(name)
    @@prerendered = nil unless Rails.env.production?
    @@prerendered ||= PRERENDERED.exist? ? JSON.parse(PRERENDERED.read) : {}
    (@@prerendered[name.to_s] || "").html_safe
  end

  # "Daily Deal | Set Daily". The home page names no page of its own, so its
  # title is the site's name. Must match TITLES in components/App.tsx.
  def page_title
    page = content_for(:title).presence
    page ? "#{page} | #{SITE_NAME}" : SITE_NAME
  end

  def page_description
    content_for(:description).presence || page_title
  end

  def canonical_url
    content_for(:canonical).presence || "#{SITE_URL}#{request.path}"
  end

  # Link previews may describe a shared result instead of the page itself.
  def social_title
    content_for(:social_title).presence || page_title
  end

  def social_description
    content_for(:social_description).presence || page_description
  end

  def social_url
    content_for(:social_url).presence || canonical_url
  end

  def social_image_url
    content_for(:social_image).presence || "#{SITE_URL}/og-image.png"
  end

  def social_image_alt
    content_for(:social_image_alt).presence || SITE_NAME
  end
end
