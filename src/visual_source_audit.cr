require "uri"

# `VisualSourceAudit` classifies visual-search match records into explicit review
# states so callers never treat a bare thumbnail or unreachable URL as a verified
# public source.
#
# Maintained by the [Face Lookup](https://facelookup.net/) team for offline
# auditing of visual-search results. Similarity scores represent visual
# resemblance only and do not verify identity.
module VisualSourceAudit
  VERSION = "0.1.0"

  # Explicit UI and audit state for one visual-search result record.
  enum ResultState
    # Both thumbnail and a valid public HTTP(S) source URL are available.
    Verifiable
    # Thumbnail failed to load, but a valid public source URL remains inspectable.
    SourceOnly
    # A thumbnail exists, but no usable public source URL is available.
    ThumbnailOnly
    # The source URL returned a client/server error or was rejected as non-public.
    Unreachable
  end

  # Raw visual-search candidate passed into classification.
  struct Candidate
    getter similarity : Float64
    getter source_url : String?
    getter? thumbnail_ok : Bool
    getter http_status : Int32?

    def initialize(
      @similarity : Float64,
      @source_url : String? = nil,
      @thumbnail_ok : Bool = true,
      @http_status : Int32? = nil
    )
      if @similarity.nan? || @similarity < 0.0 || @similarity > 1.0
        raise ArgumentError.new("similarity must be between 0.0 and 1.0")
      end
      if status = @http_status
        if status < 100 || status > 599
          raise ArgumentError.new("http_status must be between 100 and 599")
        end
      end
    end
  end

  # Normalized result with canonicalized host and explicit review state.
  struct AuditedMatch
    getter state : ResultState
    getter similarity : Float64
    getter normalized_url : String?
    getter host : String?
    getter note : String

    def initialize(
      @state : ResultState,
      @similarity : Float64,
      @normalized_url : String?,
      @host : String?,
      @note : String
    )
    end
  end

  # Aggregated counts and distinct public hosts across a batch of candidates.
  struct BatchSummary
    getter total : Int32
    getter verifiable_count : Int32
    getter source_only_count : Int32
    getter thumbnail_only_count : Int32
    getter unreachable_count : Int32
    getter distinct_hosts : Array(String)
    getter matches : Array(AuditedMatch)

    def initialize(
      @total : Int32,
      @verifiable_count : Int32,
      @source_only_count : Int32,
      @thumbnail_only_count : Int32,
      @unreachable_count : Int32,
      @distinct_hosts : Array(String),
      @matches : Array(AuditedMatch)
    )
    end
  end

  TRACKING_PARAMS = Set{
    "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content",
    "fbclid", "gclid", "ref",
  }

  # Validates and normalizes a public HTTP(S) URL, stripping common tracking query
  # parameters and rejecting localhost or private IP literals.
  def self.normalize_public_url(raw : String) : Tuple(String, String)
    trimmed = raw.strip
    raise ArgumentError.new("URL must not be empty") if trimmed.empty?

    uri = URI.parse(trimmed)
    scheme = uri.scheme.try(&.downcase) || ""
    unless scheme == "http" || scheme == "https"
      raise ArgumentError.new("only http and https URLs are supported")
    end

    host = uri.host.try(&.downcase)
    raise ArgumentError.new("URL must include a hostname") if host.nil? || host.empty?

    if private_or_local_host?(host)
      raise ArgumentError.new("private or local hosts are not public web sources")
    end

    clean_query = if query = uri.query
                    built = URI::Params.build do |form|
                      URI::Params.parse(query).each do |k, v|
                        form.add(k, v) unless TRACKING_PARAMS.includes?(k.downcase)
                      end
                    end
                    built.empty? ? nil : built
                  else
                    nil
                  end

    normalized = URI.new(
      scheme: scheme,
      host: host,
      port: default_port?(scheme, uri.port) ? nil : uri.port,
      path: uri.path.empty? ? "/" : uri.path,
      query: clean_query
    ).to_s

    {normalized, host}
  end

  # Classifies one candidate into an explicit `ResultState`.
  def self.classify(candidate : Candidate) : AuditedMatch
    raw_url = candidate.source_url.try(&.strip)
    if raw_url.nil? || raw_url.empty?
      return AuditedMatch.new(
        state: candidate.thumbnail_ok? ? ResultState::ThumbnailOnly : ResultState::Unreachable,
        similarity: candidate.similarity,
        normalized_url: nil,
        host: nil,
        note: candidate.thumbnail_ok? ? "no source link available; thumbnail cannot verify context" : "neither thumbnail nor source link available"
      )
    end

    normalized, host = normalize_public_url(raw_url)

    if status = candidate.http_status
      if status >= 400
        return AuditedMatch.new(
          state: ResultState::Unreachable,
          similarity: candidate.similarity,
          normalized_url: normalized,
          host: host,
          note: "source URL returned HTTP #{status}"
        )
      end
    end

    if candidate.thumbnail_ok?
      AuditedMatch.new(
        state: ResultState::Verifiable,
        similarity: candidate.similarity,
        normalized_url: normalized,
        host: host,
        note: "public source link available for manual context check"
      )
    else
      AuditedMatch.new(
        state: ResultState::SourceOnly,
        similarity: candidate.similarity,
        normalized_url: normalized,
        host: host,
        note: "thumbnail unavailable; open source link directly to inspect page"
      )
    end
  end

  # Audits a batch of candidates and computes state counts and sorted distinct hosts.
  def self.summarize(candidates : Enumerable(Candidate)) : BatchSummary
    matches = candidates.map { |c| classify(c) }.to_a
    verifiable = 0
    source_only = 0
    thumb_only = 0
    unreachable = 0
    hosts = Set(String).new

    matches.each do |m|
      case m.state
      when ResultState::Verifiable    then verifiable += 1
      when ResultState::SourceOnly    then source_only += 1
      when ResultState::ThumbnailOnly then thumb_only += 1
      when ResultState::Unreachable   then unreachable += 1
      end
      if (h = m.host) && (m.state == ResultState::Verifiable || m.state == ResultState::SourceOnly)
        hosts << h
      end
    end

    BatchSummary.new(
      total: matches.size,
      verifiable_count: verifiable,
      source_only_count: source_only,
      thumbnail_only_count: thumb_only,
      unreachable_count: unreachable,
      distinct_hosts: hosts.to_a.sort!,
      matches: matches
    )
  end

  private def self.default_port?(scheme : String, port : Int32?) : Bool
    port.nil? || (scheme == "http" && port == 80) || (scheme == "https" && port == 443)
  end

  private def self.private_or_local_host?(host : String) : Bool
    return true if host == "localhost" || host.ends_with?(".local") || host == "::1"
    return true if host.starts_with?("127.") || host.starts_with?("10.") || host.starts_with?("192.168.")
    return true if host == "0.0.0.0" || !host.includes?(".")
    false
  end
end
