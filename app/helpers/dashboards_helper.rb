# frozen_string_literal: true

module DashboardsHelper
  def dashboard_role_tag_colour(role)
    case role
    when Membership::Permissions::ADMINISTRATOR then "blue"
    when Membership::Permissions::MANAGE_LOCATIONS then "teal"
    else "grey"
    end
  end

  def dashboard_success_rate_tag(rate)
    return govuk_tag(text: "No traffic", colour: "grey") if rate.nil?

    colour = if rate >= 95
               "green"
             elsif rate >= 80
               "yellow"
             else
               "red"
             end
    govuk_tag(text: "#{rate}%", colour:)
  end

  def dashboard_ip_status_tag(status)
    case status
    when :active
      govuk_tag(text: "Receiving traffic", colour: "green")
    when :pending
      govuk_tag(text: "Pending 6am activation", colour: "blue")
    when :inactive
      govuk_tag(text: "Inactive (10+ days)", colour: "yellow")
    else
      govuk_tag(text: "Never used", colour: "grey")
    end
  end

  def dashboard_certificate_status_tag(certificate, metrics)
    if certificate.expired?
      govuk_tag(text: "Expired", colour: "red")
    elsif certificate.not_yet_valid?
      govuk_tag(text: "Not yet valid", colour: "yellow")
    elsif certificate.nearly_expired?(Dashboard::OrganisationMetrics::CERT_EXPIRING_URGENT_DAYS)
      govuk_tag(text: "Expires within 14 days", colour: "red")
    elsif certificate.nearly_expired?(Dashboard::OrganisationMetrics::CERT_EXPIRING_SOON_DAYS)
      govuk_tag(text: "Expires within 30 days", colour: "orange")
    elsif !metrics.certificate_has_parent?(certificate)
      govuk_tag(text: "Missing parent", colour: "orange")
    elsif certificate.created_at&.today?
      govuk_tag(text: "Active 6am tomorrow", colour: "blue")
    else
      govuk_tag(text: "Valid", colour: "green")
    end
  end

  def dashboard_logs_ip_path(ip_address, success: nil)
    params = { ip: ip_address, filter_option: LogSearchForm::IP_FILTER_OPTION }
    params[:success] = success unless success.nil?
    logs_path(log_search_form: params)
  end

  def dashboard_logs_location_path(location, success: nil)
    params = { location_id: location.id, filter_option: LogSearchForm::LOCATION_FILTER_OPTION }
    params[:success] = success unless success.nil?
    logs_path(log_search_form: params)
  end

  def dashboard_logs_username_path(username)
    logs_path(log_search_form: { username:, filter_option: LogSearchForm::USERNAME_FILTER_OPTION })
  end

  def dashboard_logs_mac_path(mac)
    logs_path(log_search_form: { mac:, filter_option: LogSearchForm::MAC_FILTER_OPTION })
  end

  def dashboard_attention_items(metrics, role_context)
    items = []

    add_mou_attention_item(items, metrics, role_context)
    add_admin_minimum_attention_item(items, metrics, role_context)
    add_certificate_attention_items(items, metrics, role_context)
    add_degraded_ips_attention_item(items, metrics)
    add_locations_without_ips_item(items, metrics, role_context)
    add_inactive_or_unused_ips_item(items, metrics, role_context)
    add_pending_ips_item(items, metrics)
    add_pending_invites_item(items, metrics, role_context)
    add_dormant_admins_item(items, metrics, role_context)

    items
  end

  def dashboard_setup_step_link(step, role_context)
    case step[:key]
    when :mou
      show_options_mous_path if role_context.can_manage_mou?
    when :admins
      role_context.can_manage_team? ? new_users_invitation_path : memberships_path
    when :locations
      role_context.can_manage_locations? ? new_location_path : ips_path
    when :ips
      ips_path
    when :traffic
      new_logs_search_path
    when :certificates
      certificates_path if role_context.can_manage_certificates?
    end
  end

  def dashboard_setup_step_hint(step, metrics)
    case step[:key]
    when :mou
      if step[:complete]
        "Signed version #{sprintf('%.1f', metrics.latest_mou.version)} on #{metrics.latest_mou.formatted_date}"
      elsif step[:nominated]
        "#{metrics.nomination.name} (#{metrics.nomination.email}) has been nominated to sign"
      else
        "Required for your organisation to use GovWifi"
      end
    when :admins
      "#{metrics.confirmed_administrators.size} confirmed, #{metrics.administrators.size} total administrator(s)"
    when :locations
      "#{pluralize(metrics.locations_count, 'location')} registered"
    when :ips
      "#{pluralize(metrics.ips_count, 'IP address')} across #{pluralize(metrics.locations_with_ips_count, 'location')}"
    when :traffic
      if step[:complete]
        "#{pluralize(metrics.active_ips.size, 'IP')} received traffic in the last #{Dashboard::OrganisationMetrics::INACTIVE_IP_DAYS} days"
      elsif step[:waiting]
        "Newly added IPs activate at 6am the following day"
      else
        "Configure your wireless authenticators with your RADIUS secret keys and GovWifi server IPs"
      end
    when :certificates
      "#{pluralize(metrics.valid_certificates.size, 'valid certificate')} uploaded"
    end
  end

  def dashboard_setup_step_tag(step)
    return "Completed" if step[:complete]

    if step[:nominated]
      govuk_tag(text: "Nominated", colour: "blue")
    elsif step[:in_progress]
      govuk_tag(text: "Awaiting confirmation", colour: "blue")
    elsif step[:waiting]
      govuk_tag(text: "Awaiting activation", colour: "blue")
    else
      govuk_tag(text: "Action needed", colour: "red")
    end
  end

private

  def add_mou_attention_item(items, metrics, role_context)
    return unless metrics.mou_resign_required?

    detail = if metrics.nomination.present?
               "#{metrics.nomination.name} has been nominated to sign the MOU (latest version #{sprintf('%.1f', Mou.latest_known_version)})."
             elsif metrics.latest_mou.present?
               "Your signed MOU (v#{sprintf('%.1f', metrics.latest_mou.version)}) needs to be re-signed."
             else
               "Your organisation must sign the Memorandum of Understanding to continue using GovWifi."
             end

    items << {
      severity: :urgent,
      tag_text: "Urgent",
      tag_colour: "red",
      title: "Memorandum of Understanding (MOU) not signed",
      detail:,
      action_text: role_context.can_manage_mou? ? "Sign the MOU" : nil,
      action_href: role_context.can_manage_mou? ? show_options_mous_path : nil,
    }
  end

  def add_admin_minimum_attention_item(items, metrics, role_context)
    return if metrics.meets_confirmed_admin_minimum?

    detail = if metrics.meets_invited_admin_minimum?
               "You have #{metrics.confirmed_administrators.size} confirmed administrator and pending administrator invitation(s)."
             else
               "A minimum of 2 administrators is required to add IPs or multiple locations."
             end

    items << {
      severity: :urgent,
      tag_text: "Action needed",
      tag_colour: "red",
      title: "Fewer than 2 confirmed administrators",
      detail:,
      action_text: role_context.can_manage_team? ? "Invite a team member" : "View team members",
      action_href: role_context.can_manage_team? ? new_users_invitation_path : memberships_path,
    }
  end

  def add_certificate_attention_items(items, metrics, role_context)
    return unless metrics.cba_enabled?

    if metrics.expired_certificates.any?
      items << {
        severity: :urgent,
        tag_text: "Urgent",
        tag_colour: "red",
        title: pluralize(metrics.expired_certificates.size, "expired certificate"),
        detail: "Expired certificates will prevent affected devices authenticating via EAP-TLS: #{metrics.expired_certificates.map(&:name).first(3).join(', ')}.",
        action_text: role_context.can_manage_certificates? ? "Manage certificates" : nil,
        action_href: role_context.can_manage_certificates? ? certificates_path : nil,
      }
    end

    if metrics.expiring_soon_certificates.any?
      items << {
        severity: :warning,
        tag_text: "Expiring soon",
        tag_colour: "orange",
        title: "#{pluralize(metrics.expiring_soon_certificates.size, 'certificate')} expiring within #{Dashboard::OrganisationMetrics::CERT_EXPIRING_SOON_DAYS} days",
        detail: "Plan certificate rotation before expiry: #{metrics.expiring_soon_certificates.map(&:name).first(3).join(', ')}.",
        action_text: role_context.can_manage_certificates? ? "Review certificates" : nil,
        action_href: role_context.can_manage_certificates? ? certificates_path : nil,
      }
    end

    return if metrics.orphaned_certificates.empty?

    items << {
      severity: :warning,
      tag_text: "Chain issue",
      tag_colour: "orange",
      title: "#{pluralize(metrics.orphaned_certificates.size, 'intermediate certificate')} missing a parent certificate",
      detail: "Intermediate certificates require their issuing parent certificate to validate client chains.",
      action_text: role_context.can_manage_certificates? ? "Review certificates" : nil,
      action_href: role_context.can_manage_certificates? ? certificates_path : nil,
    }
  end

  def add_degraded_ips_attention_item(items, metrics)
    return if metrics.degraded_ips_7d.empty?

    worst = metrics.degraded_ips_7d.first
    items << {
      severity: :warning,
      tag_text: "Auth failures",
      tag_colour: "orange",
      title: "#{pluralize(metrics.degraded_ips_7d.size, 'IP address')} below #{Dashboard::OrganisationMetrics::DEGRADED_IP_SUCCESS_THRESHOLD}% authentication success (7d)",
      detail: "Lowest: #{worst.ip.address} (#{worst.location.address}) at #{worst.success_rate}% across #{worst.total} attempts.",
      action_text: "Inspect failure logs",
      action_href: dashboard_logs_ip_path(worst.ip.address, success: "false"),
    }
  end

  def add_locations_without_ips_item(items, metrics, role_context)
    return if metrics.locations_without_ips.empty?

    sample = metrics.locations_without_ips.first
    items << {
      severity: :warning,
      tag_text: "Incomplete setup",
      tag_colour: "yellow",
      title: "#{pluralize(metrics.locations_without_ips.size, 'location')} with no IP addresses registered",
      detail: "Locations without registered authenticator IPs cannot serve GovWifi (for example, #{sample.full_address}).",
      action_text: role_context.can_manage_locations? ? "Add IPs" : "View locations",
      action_href: role_context.can_manage_locations? ? location_add_ips_path(location_id: sample.id) : ips_path,
    }
  end

  def add_inactive_or_unused_ips_item(items, metrics, role_context)
    stale_count = metrics.inactive_ips.size + metrics.unused_ips.size
    return if stale_count.zero?

    items << {
      severity: :info,
      tag_text: "IP hygiene",
      tag_colour: "yellow",
      title: "#{pluralize(stale_count, 'IP address')} with no recent traffic",
      detail: "#{metrics.inactive_ips.size} inactive (10+ days) and #{metrics.unused_ips.size} never used. Check authenticator config or remove decommissioned IPs.",
      action_text: role_context.can_manage_locations? ? "Review locations and IPs" : "View locations",
      action_href: ips_path,
    }
  end

  def add_pending_ips_item(items, metrics)
    return if metrics.pending_activation_ips.empty?

    items << {
      severity: :info,
      tag_text: "Scheduled",
      tag_colour: "blue",
      title: "#{pluralize(metrics.pending_activation_ips.size, 'newly added IP address')} pending activation",
      detail: "IP addresses added today become active on GovWifi RADIUS servers at 6am tomorrow.",
      action_text: "View locations",
      action_href: ips_path,
    }
  end

  def add_pending_invites_item(items, metrics, role_context)
    return unless role_context.can_manage_team? && metrics.pending_memberships.any?

    items << {
      severity: :info,
      tag_text: "Team",
      tag_colour: "blue",
      title: pluralize(metrics.pending_memberships.size, "pending team invitation"),
      detail: "Invited members have not yet accepted their invitation to join #{metrics.organisation.display_name}.",
      action_text: "Manage team members",
      action_href: memberships_path,
    }
  end

  def add_dormant_admins_item(items, metrics, role_context)
    return unless role_context.can_manage_team? && metrics.dormant_administrators.any?

    items << {
      severity: :info,
      tag_text: "Account hygiene",
      tag_colour: "grey",
      title: "#{pluralize(metrics.dormant_administrators.size, 'administrator')} inactive for #{Dashboard::OrganisationMetrics::DORMANT_ADMIN_DAYS}+ days",
      detail: "Review whether dormant administrators still require access to manage GovWifi.",
      action_text: "Review team members",
      action_href: memberships_path,
    }
  end
end
