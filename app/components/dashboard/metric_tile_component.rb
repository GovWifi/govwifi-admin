# frozen_string_literal: true

module Dashboard
  class MetricTileComponent < ViewComponent::Base
    def initialize(label:, value:, hint: nil, tag_text: nil, tag_colour: "grey", href: nil, link_text: nil)
      super()
      @label = label
      @value = value
      @hint = hint
      @tag_text = tag_text
      @tag_colour = tag_colour
      @href = href
      @link_text = link_text
    end
  end
end
