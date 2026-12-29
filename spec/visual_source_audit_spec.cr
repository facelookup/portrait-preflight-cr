require "./spec_helper"

describe VisualSourceAudit do
  describe ".normalize_public_url" do
    it "strips tracking query parameters and normalizes host case" do
      url, host = VisualSourceAudit.normalize_public_url("https://Example.ORG/gallery/12?utm_source=test&id=42&ref=abc")
      url.should eq("https://example.org/gallery/12?id=42")
      host.should eq("example.org")
    end

    it "rejects non-http schemes and local or private hosts" do
      expect_raises(ArgumentError) { VisualSourceAudit.normalize_public_url("javascript:alert(1)") }
      expect_raises(ArgumentError) { VisualSourceAudit.normalize_public_url("http://localhost:8080/test") }
      expect_raises(ArgumentError) { VisualSourceAudit.normalize_public_url("http://127.0.0.1/image.png") }
      expect_raises(ArgumentError) { VisualSourceAudit.normalize_public_url("   ") }
    end
  end

  describe ".classify and .summarize" do
    it "separates verifiable, source-only, thumbnail-only, and unreachable states" do
      batch = [
        VisualSourceAudit::Candidate.new(0.92, "https://example.org/post/1?utm_medium=social", true, 200),
        VisualSourceAudit::Candidate.new(0.85, "https://news.example.net/article/9", false, 200),
        VisualSourceAudit::Candidate.new(0.76, nil, true, nil),
        VisualSourceAudit::Candidate.new(0.65, "https://dead.example.com/missing", true, 404),
      ]

      summary = VisualSourceAudit.summarize(batch)
      summary.total.should eq(4)
      summary.verifiable_count.should eq(1)
      summary.source_only_count.should eq(1)
      summary.thumbnail_only_count.should eq(1)
      summary.unreachable_count.should eq(1)
      summary.distinct_hosts.should eq(["example.org", "news.example.net"])
    end

    it "rejects out-of-range similarity and invalid HTTP status" do
      expect_raises(ArgumentError) { VisualSourceAudit::Candidate.new(1.5, "https://example.org/") }
      expect_raises(ArgumentError) { VisualSourceAudit::Candidate.new(-0.1, "https://example.org/") }
      expect_raises(ArgumentError) { VisualSourceAudit::Candidate.new(0.5, "https://example.org/", true, 999) }
    end
  end
end
