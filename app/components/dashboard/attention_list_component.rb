# frozen_string_literal: true

module Dashboard
  class AttentionListComponent < ViewComponent::Base
    def initialize(items:)
      super()
      @items = items
    end
  end
end
