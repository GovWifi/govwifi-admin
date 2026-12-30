# frozen_string_literal: true

class SuperAdmin::DashboardsController < SuperAdmin::BaseController
  def show
    metrics = SuperAdmin::DashboardMetrics.new
    attention_items = helpers.super_admin_attention_items(metrics)

    render :show, locals: { metrics:, attention_items: }
  end
end
