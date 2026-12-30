# frozen_string_literal: true

require "rails_helper"

describe Dashboard::CbaHealthComponent, type: :component do
  let(:metrics) do
    double(
      cba_enabled_organisations_count: 3,
      valid_certificates: Array.new(valid_count, instance_double(Certificate)),
      expiring_soon_certificates: Array.new(expiring_soon_count, instance_double(Certificate)),
      expired_certificates: Array.new(expired_count, instance_double(Certificate)),
      orphaned_certificates: Array.new(orphaned_count, instance_double(Certificate)),
      pending_certificates: Array.new(pending_count, instance_double(Certificate)),
    )
  end

  context "with no certificates" do
    let(:valid_count) { 0 }
    let(:expiring_soon_count) { 0 }
    let(:expired_count) { 0 }
    let(:orphaned_count) { 0 }
    let(:pending_count) { 0 }

    it "renders a heading and an all-valid status" do
      render_inline(described_class.new(metrics: metrics))
      expect(page).to have_css("h2.govuk-heading-m", text: "Certificate-Based Authentication (CBA)")
      expect(page).to have_css("strong.govuk-tag", text: "All certificates valid.")
      expect(page).not_to have_css("strong.govuk-tag", text: "Expired")
    end
  end

  context "with a mix of certificate states" do
    let(:valid_count) { 10 }
    let(:expiring_soon_count) { 2 }
    let(:expired_count) { 1 }
    let(:orphaned_count) { 0 }
    let(:pending_count) { 3 }

    before do
      render_inline(described_class.new(metrics: metrics))
    end

    it "shows the count for each certificate state" do
      expect(page).to have_css("strong.govuk-tag", text: "10")
      expect(page).to have_css("strong.govuk-tag", text: "2")
      expect(page).to have_css("strong.govuk-tag", text: "1")
      expect(page).to have_css("strong.govuk-tag", text: "3")
    end

    it "omits rows with a zero count" do
      expect(page).not_to have_css("govuk-tag", text: "Missing parent org")
    end

    it "renders an urgent status when certificates are expired" do
      expect(page).to have_css("div.govuk-inset-text", text: "Action required")
    end

    it "renders the review link when supplied" do
      render_inline(described_class.new(
                      metrics: metrics,
                      link_text: "Review CBA organisations",
                      link_href: "https://govwifi.example/organisations",
                      link_no_visited: true,
                    ))
      expect(page).to have_link("Review CBA organisations", href: "https://govwifi.example/organisations")
    end
  end
end
