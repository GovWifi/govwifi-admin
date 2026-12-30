# frozen_string_literal: true

module SuperAdmin::DashboardsHelper
  def super_admin_rate_colour(rate)
    return "grey" if rate.nil?
    return "green" if rate >= 95
    return "yellow" if rate >= 80

    "red"
  end

  def super_admin_success_rate_tag(rate)
    return govuk_tag(text: "No traffic", colour: "grey") if rate.nil?

    govuk_tag(text: "#{rate}%", colour: super_admin_rate_colour(rate))
  end

  def super_admin_ip_status_tag(status)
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

  def super_admin_certificate_status_tag(certificate, metrics)
    if metrics.certificate_expired?(certificate)
      govuk_tag(text: "Expired", colour: "red")
    elsif metrics.certificate_not_yet_valid?(certificate)
      govuk_tag(text: "Not yet valid", colour: "yellow")
    elsif metrics.certificate_expiring_within?(certificate, SuperAdmin::DashboardMetrics::CERT_EXPIRING_URGENT_DAYS)
      govuk_tag(text: "Expires within 14 days", colour: "red")
    elsif metrics.certificate_expiring_within?(certificate, SuperAdmin::DashboardMetrics::CERT_EXPIRING_SOON_DAYS)
      govuk_tag(text: "Expires within 30 days", colour: "orange")
    elsif !metrics.certificate_has_parent?(certificate)
      govuk_tag(text: "Missing parent", colour: "orange")
    elsif metrics.certificate_pending_activation?(certificate)
      govuk_tag(text: "Active 6am tomorrow", colour: "blue")
    else
      govuk_tag(text: "Valid", colour: "green")
    end
  end

  def super_admin_mou_status_tag(summary)
    if summary.mou_current?
      govuk_tag(text: "Signed (v#{sprintf('%.1f', summary.latest_mou.version)})", colour: "green")
    elsif summary.mou_outdated?
      label = if summary.organisation.mou_resign_required_at.present?
                "Re-sign required"
              else
                "Outdated (v#{sprintf('%.1f', summary.latest_mou.version)})"
              end
      govuk_tag(text: label, colour: "orange")
    elsif summary.nomination_present
      govuk_tag(text: "Nomination pending", colour: "blue")
    else
      govuk_tag(text: "Not signed", colour: "red")
    end
  end

  def super_admin_logs_ip_path(ip_address, success: nil)
    params = { ip: ip_address, filter_option: LogSearchForm::IP_FILTER_OPTION }
    params[:success] = success unless success.nil?
    logs_path(log_search_form: params)
  end

  def super_admin_logs_username_path(username)
    logs_path(log_search_form: { username:, filter_option: LogSearchForm::USERNAME_FILTER_OPTION })
  end

  def super_admin_logs_mac_path(mac)
    logs_path(log_search_form: { mac:, filter_option: LogSearchForm::MAC_FILTER_OPTION })
  end

  def super_admin_attention_items(metrics)
    items = []

    add_super_admin_expired_certs_item(items, metrics)
    add_super_admin_no_mou_item(items, metrics)
    add_super_admin_few_admins_item(items, metrics)
    add_super_admin_outdated_mou_item(items, metrics)
    add_super_admin_degraded_ips_item(items, metrics)
    add_super_admin_expiring_certs_item(items, metrics)
    add_super_admin_orphaned_certs_item(items, metrics)
    add_super_admin_orgs_no_traffic_item(items, metrics)
    add_super_admin_missing_address_item(items, metrics)
    add_super_admin_stale_ips_item(items, metrics)
    add_super_admin_dormant_admins_item(items, metrics)

    items
  end

private

  def add_super_admin_expired_certs_item(items, metrics)
    return if metrics.expired_certificates.empty?

    org_names = metrics.expired_certificates
      .filter_map { |cert| metrics.organisation_for_certificate(cert)&.display_name }
      .uniq
      .first(3)

    items << {
      severity: :urgent,
      tag_text: "Urgent",
      tag_colour: "red",
      title: "#{pluralize(metrics.expired_certificates.size, 'expired certificate')} across the platform",
      detail: "Expired certificates prevent EAP-TLS authentication (#{org_names.join(', ')}).",
      action_text: "Review certificates",
      action_href: "#certificates",
    }
  end

  def add_super_admin_no_mou_item(items, metrics)
    count = metrics.organisations_with_no_signed_mou.size
    return if count.zero?

    items << {
      severity: :urgent,
      tag_text: "Urgent",
      tag_colour: "red",
      title: "#{pluralize(count, 'organisation')} with no signed MOU",
      detail: "Organisations must sign the Memorandum of Understanding (v#{sprintf('%.1f', Mou.latest_known_version)}) to use GovWifi.",
      action_text: "View organisations",
      action_href: super_admin_organisations_path(sort: "latest_mou_created_at", direction: "asc"),
    }
  end

  def add_super_admin_few_admins_item(items, metrics)
    count = metrics.organisations_with_fewer_than_two_admins.size
    return if count.zero?

    zero_count = metrics.organisations_with_zero_admins.size
    one_count = metrics.organisations_with_one_admin.size

    items << {
      severity: :urgent,
      tag_text: "Action needed",
      tag_colour: "red",
      title: "#{pluralize(count, 'organisation')} with fewer than 2 confirmed administrators",
      detail: "#{pluralize(zero_count, 'organisation')} with 0 confirmed admins and #{one_count} with 1 confirmed admin.",
      action_text: "Inspect hygiene",
      action_href: "#organisation-hygiene",
    }
  end

  def add_super_admin_outdated_mou_item(items, metrics)
    count = metrics.organisations_with_outdated_mou.size
    return if count.zero?

    items << {
      severity: :warning,
      tag_text: "MOU outdated",
      tag_colour: "orange",
      title: "#{pluralize(count, 'organisation')} requiring an MOU re-sign",
      detail: "Signed MOU version is older than v#{sprintf('%.1f', Mou.latest_known_version)} or flagged for re-signing.",
      action_text: "View organisations",
      action_href: super_admin_organisations_path(sort: "latest_mou_created_at", direction: "asc"),
    }
  end

  def add_super_admin_degraded_ips_item(items, metrics)
    return if metrics.degraded_ips_7d.empty?

    worst = metrics.degraded_ips_7d.first
    items << {
      severity: :warning,
      tag_text: "Auth failures",
      tag_colour: "orange",
      title: "#{pluralize(metrics.degraded_ips_7d.size, 'IP address')} below #{SuperAdmin::DashboardMetrics::DEGRADED_IP_SUCCESS_THRESHOLD}% authentication success (7d)",
      detail: "Lowest: #{worst.ip.address} (#{worst.organisation.display_name}) at #{worst.success_rate}% across #{worst.total} attempts.",
      action_text: "Inspect failure logs",
      action_href: super_admin_logs_ip_path(worst.ip.address, success: "false"),
    }
  end

  def add_super_admin_expiring_certs_item(items, metrics)
    return if metrics.expiring_soon_certificates.empty?

    urgent_count = metrics.expiring_urgent_certificates.size
    urgent_note = urgent_count.positive? ? " (#{urgent_count} within #{SuperAdmin::DashboardMetrics::CERT_EXPIRING_URGENT_DAYS} days)" : ""

    items << {
      severity: :warning,
      tag_text: "Expiring soon",
      tag_colour: "orange",
      title: "#{pluralize(metrics.expiring_soon_certificates.size, 'certificate')} expiring within #{SuperAdmin::DashboardMetrics::CERT_EXPIRING_SOON_DAYS} days#{urgent_note}",
      detail: "Coordinate certificate rotation with affected CBA-enabled organisations before expiry.",
      action_text: "Review certificates",
      action_href: "#certificates",
    }
  end

  def add_super_admin_orphaned_certs_item(items, metrics)
    return if metrics.orphaned_certificates.empty?

    items << {
      severity: :warning,
      tag_text: "Chain issue",
      tag_colour: "orange",
      title: "#{pluralize(metrics.orphaned_certificates.size, 'intermediate certificate')} missing a parent certificate",
      detail: "Intermediate certificates require their issuing parent CA uploaded under the same organisation.",
      action_text: "Review certificates",
      action_href: "#certificates",
    }
  end

  def add_super_admin_orgs_no_traffic_item(items, metrics)
    count = metrics.organisations_with_ips_but_no_traffic.size
    return if count.zero?

    items << {
      severity: :warning,
      tag_text: "No traffic",
      tag_colour: "orange",
      title: "#{pluralize(count, 'organisation')} with active IPs but no recent traffic",
      detail: "Registered authenticator IPs have received zero authentication requests in the last #{SuperAdmin::DashboardMetrics::INACTIVE_IP_DAYS} days.",
      action_text: "Review locations & IPs",
      action_href: "#locations-ips",
    }
  end

  def add_super_admin_missing_address_item(items, metrics)
    org_count = metrics.organisations_with_no_physical_address.size
    return if org_count.zero?

    loc_count = metrics.locations_missing_physical_address.size
    items << {
      severity: :warning,
      tag_text: "Data quality",
      tag_colour: "yellow",
      title: "#{pluralize(org_count, 'organisation')} with missing physical address details",
      detail: "#{pluralize(loc_count, 'location')} recorded with blank or unknown address and postcode.",
      action_text: "View all locations",
      action_href: super_admin_locations_path,
    }
  end

  def add_super_admin_stale_ips_item(items, metrics)
    stale_count = metrics.inactive_ips.size + metrics.unused_ips.size
    return if stale_count.zero?

    items << {
      severity: :info,
      tag_text: "IP hygiene",
      tag_colour: "blue",
      title: "#{pluralize(stale_count, 'IP address')} with no recent traffic",
      detail: "#{metrics.inactive_ips.size} inactive (#{SuperAdmin::DashboardMetrics::INACTIVE_IP_DAYS}+ days) and #{metrics.unused_ips.size} never used across all organisations.",
      action_text: "View all locations",
      action_href: super_admin_locations_path,
    }
  end

  def add_super_admin_dormant_admins_item(items, metrics)
    org_count = metrics.organisations_with_dormant_admins.size
    return if org_count.zero?

    items << {
      severity: :info,
      tag_text: "Account hygiene",
      tag_colour: "grey",
      title: "#{pluralize(org_count, 'organisation')} with dormant administrators",
      detail: "#{pluralize(metrics.dormant_administrators_count, 'confirmed administrator')} have not signed in within the last #{SuperAdmin::DashboardMetrics::DORMANT_ADMIN_DAYS} days.",
      action_text: "Inspect hygiene",
      action_href: "#organisation-hygiene",
    }
  end
end
