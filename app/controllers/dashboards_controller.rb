# frozen_string_literal: true

class DashboardsController < ApplicationController
  def show
    @role_context = Dashboard::RoleContext.new(
      user: current_user,
      organisation: current_organisation,
      preview_role: params[:preview_role],
    )
    @metrics = Dashboard::OrganisationMetrics.new(
      organisation: current_organisation,
      include_member_users: @role_context.can_manage_team?,
    )
    @attention_items = helpers.dashboard_attention_items(@metrics, @role_context)
  end
end
