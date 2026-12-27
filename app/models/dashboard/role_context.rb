# frozen_string_literal: true

module Dashboard
  class RoleContext
    ROLE_LABELS = {
      Membership::Permissions::ADMINISTRATOR => "Administrator",
      Membership::Permissions::MANAGE_LOCATIONS => "Manage locations",
      Membership::Permissions::VIEW_ONLY => "View only",
    }.freeze

    ROLE_DESCRIPTIONS = {
      Membership::Permissions::ADMINISTRATOR => "Full organisation access: locations, IPs, certificates, team members, MOU and logs.",
      Membership::Permissions::MANAGE_LOCATIONS => "Can manage locations, IPs and certificates, and view team members and logs.",
      Membership::Permissions::VIEW_ONLY => "Read-only visibility of locations, IPs, team members and logs.",
    }.freeze

    attr_reader :user, :organisation

    def initialize(user:, organisation:, preview_role: nil)
      @user = user
      @organisation = organisation
      @requested_preview_role = preview_role.presence
    end

    def actual_role
      @actual_role ||= if user.is_super_admin?
                         Membership::Permissions::ADMINISTRATOR
                       else
                         membership = user.membership_for(organisation)
                         membership&.permission_level || Membership::Permissions::VIEW_ONLY
                       end
    end

    def can_preview_roles?
      Rails.env.development? || user.is_super_admin?
    end

    def effective_role
      if can_preview_roles? && Membership::Permissions::ALL.include?(@requested_preview_role)
        @requested_preview_role
      else
        actual_role
      end
    end

    def previewing?
      can_preview_roles? &&
        Membership::Permissions::ALL.include?(@requested_preview_role) &&
        @requested_preview_role != actual_role
    end

    def can_manage_locations?
      effective_role != Membership::Permissions::VIEW_ONLY
    end

    def can_manage_team?
      effective_role == Membership::Permissions::ADMINISTRATOR
    end

    def can_manage_certificates?
      can_manage_locations? && organisation.cba_enabled?
    end

    def can_manage_mou?
      can_manage_team?
    end

    def view_only?
      effective_role == Membership::Permissions::VIEW_ONLY
    end

    def label
      ROLE_LABELS.fetch(effective_role)
    end

    def actual_label
      ROLE_LABELS.fetch(actual_role)
    end

    def description
      ROLE_DESCRIPTIONS.fetch(effective_role)
    end

    def available_roles
      Membership::Permissions::ALL.map do |role|
        { value: role, label: ROLE_LABELS.fetch(role), active: role == effective_role }
      end
    end
  end
end
