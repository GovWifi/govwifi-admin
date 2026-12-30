# frozen_string_literal: true

module Dashboard
  class CbaHealthComponent < ViewComponent::Base
    def initialize(metrics:, link_text: "Review CBA organisations", link_href: nil, link_no_visited: false)
      super()
      @metrics = metrics
      @link_text = link_text
      @link_href = link_href
      @link_no_visited = link_no_visited
    end

    def enabled_count
      @metrics.cba_enabled_organisations_count
    end

    def valid_count
      @metrics.valid_certificates.size
    end

    def expiring_soon_count
      @metrics.expiring_soon_certificates.size
    end

    def expired_count
      @metrics.expired_certificates.size
    end

    def orphaned_count
      @metrics.orphaned_certificates.size
    end

    def pending_count
      @metrics.pending_certificates.size
    end

    def any_issues?
      expired_count.positive? || orphaned_count.positive?
    end

    def any_warnings?
      expiring_soon_count.positive? || pending_count.positive? || orphaned_count.positive?
    end

    def chip_count_label(count)
      count.zero? ? "—" : number_with_delimiter(count)
    end

    def render_cba_tag(text, colour)
      content_tag(:strong, text, class: "govuk-tag govuk-tag--#{colour}")
    end
  end
end
