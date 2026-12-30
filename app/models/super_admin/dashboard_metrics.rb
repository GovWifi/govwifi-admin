# frozen_string_literal: true

module SuperAdmin
  class DashboardMetrics
    INACTIVE_IP_DAYS = 10
    CERT_EXPIRING_SOON_DAYS = 30
    CERT_EXPIRING_URGENT_DAYS = 14
    DORMANT_ADMIN_DAYS = 90
    NO_ACTIVE_ADMIN_DAYS = 365
    DEGRADED_IP_MIN_SESSIONS = 10
    DEGRADED_IP_SUCCESS_THRESHOLD = 80
    RECENT_FAILURES_LIMIT = 10
    TOP_ORGANISATIONS_LIMIT = 10
    RECENT_WINDOW_DAYS = 14
    DAILY_TREND_DAYS = 7
    GROWTH_WINDOW_DAYS = 30

    AuthSummary = Data.define(:total, :successful, :failed, :mschap, :eap_tls) do
      def success_rate
        return nil if total.zero?

        ((successful.to_f / total) * 100).round(1)
      end

      def failure_rate
        return nil if total.zero?

        ((failed.to_f / total) * 100).round(1)
      end

      def eap_tls_rate
        return nil if total.zero?

        ((eap_tls.to_f / total) * 100).round(1)
      end

      def mschap_rate
        return nil if total.zero?

        ((mschap.to_f / total) * 100).round(1)
      end
    end

    DailyActivity = Data.define(:date, :total, :successful, :failed) do
      def success_rate
        return nil if total.zero?

        ((successful.to_f / total) * 100).round(1)
      end
    end

    OrganisationTraffic = Data.define(:organisation, :locations_count, :ips_count, :total, :successful, :failed) do
      def success_rate
        return nil if total.zero?

        ((successful.to_f / total) * 100).round(1)
      end
    end

    IpTraffic = Data.define(:ip, :location, :organisation, :total, :successful, :failed) do
      def success_rate
        return nil if total.zero?

        ((successful.to_f / total) * 100).round(1)
      end
    end

    WifiUserSignups = Data.define(:total, :email, :sms)

    OrganisationSummary = Data.define(
      :organisation,
      :locations_count,
      :ips_count,
      :available_ips_count,
      :active_ips_count,
      :confirmed_admins_count,
      :invited_admins_count,
      :dormant_admins_count,
      :latest_mou,
      :nomination_present,
      :last_admin_sign_in_at,
    ) do
      def no_signed_mou?
        latest_mou.nil?
      end

      def mou_outdated?
        return false if latest_mou.nil?

        organisation.mou_resign_required_at.present? || latest_mou.version < Mou.latest_known_version
      end

      def mou_current?
        !no_signed_mou? && !mou_outdated?
      end

      def fewer_than_two_admins?
        confirmed_admins_count < 2
      end

      def zero_admins?
        confirmed_admins_count.zero?
      end

      def one_admin?
        confirmed_admins_count == 1
      end
    end

    attr_reader :now,
                :timings,
                :organisations,
                :locations,
                :ips,
                :certificates,
                :users,
                :memberships,
                :authorised_email_domains_count,
                :custom_organisation_names_count,
                :auth_summary_24h,
                :auth_summary_7d,
                :auth_summary_14d,
                :daily_activity_7d,
                :unique_users_7d,
                :unique_devices_7d,
                :top_organisations_7d,
                :degraded_ips_7d,
                :recent_failures,
                :wifi_users_total_count,
                :wifi_user_signups_7d_count,
                :wifi_user_signups_30d,
                :wifi_user_signups_mtd

    def initialize(now: Time.zone.now)
      @now = now
      @timings = { admin_db_ms: 0.0, session_db_ms: 0.0, wifi_user_db_ms: 0.0 }
      load_admin_data
      load_session_data
      load_wifi_user_data
    end

    def total_query_time_ms
      @timings.values.sum.round(1)
    end

    # --- Platform counts & growth ---

    def organisations_count
      @organisations.size
    end

    def organisations_added_30d_count
      cutoff = @now - GROWTH_WINDOW_DAYS.days
      @organisations_added_30d_count ||= @organisations.count { |org| org.created_at && org.created_at >= cutoff }
    end

    def organisations_added_mtd_count
      cutoff = @now.beginning_of_month
      @organisations_added_mtd_count ||= @organisations.count { |org| org.created_at && org.created_at >= cutoff }
    end

    def cba_enabled_organisations
      @cba_enabled_organisations ||= @organisations.select(&:cba_enabled?)
    end

    def cba_enabled_organisations_count
      cba_enabled_organisations.size
    end

    def cba_in_use_organisations_count
      @cba_in_use_organisations_count ||= cba_enabled_organisations.count do |org|
        @certificates_by_org_id[org.id].any?
      end
    end

    def locations_count
      @locations.size
    end

    def locations_added_30d_count
      cutoff = @now - GROWTH_WINDOW_DAYS.days
      @locations_added_30d_count ||= @locations.count { |loc| loc.created_at && loc.created_at >= cutoff }
    end

    def locations_added_mtd_count
      cutoff = @now.beginning_of_month
      @locations_added_mtd_count ||= @locations.count { |loc| loc.created_at && loc.created_at >= cutoff }
    end

    def ips_count
      @ips.size
    end

    def ips_added_30d_count
      cutoff = @now - GROWTH_WINDOW_DAYS.days
      @ips_added_30d_count ||= @ips.count { |ip| ip.created_at && ip.created_at >= cutoff }
    end

    # --- Organisation summaries & hygiene ---

    def organisation_summaries
      @organisation_summaries ||= build_organisation_summaries
    end

    def organisations_with_current_mou
      @organisations_with_current_mou ||= organisation_summaries.select(&:mou_current?)
    end

    def organisations_with_no_signed_mou
      @organisations_with_no_signed_mou ||= organisation_summaries.select(&:no_signed_mou?)
    end

    def organisations_with_outdated_mou
      @organisations_with_outdated_mou ||= organisation_summaries.select(&:mou_outdated?)
    end

    def pending_nominations_count
      @nominations_org_ids.size
    end

    def organisations_with_fewer_than_two_admins
      @organisations_with_fewer_than_two_admins ||= organisation_summaries.select(&:fewer_than_two_admins?)
    end

    def organisations_with_zero_admins
      @organisations_with_zero_admins ||= organisation_summaries.select(&:zero_admins?)
    end

    def organisations_with_one_admin
      @organisations_with_one_admin ||= organisation_summaries.select(&:one_admin?)
    end

    def organisations_with_dormant_admins
      @organisations_with_dormant_admins ||= organisation_summaries.select { |s| s.dormant_admins_count.positive? }
    end

    def organisations_with_no_active_admins
      cutoff = @now - NO_ACTIVE_ADMIN_DAYS.days
      @organisations_with_no_active_admins ||= organisation_summaries.select do |summary|
        summary.confirmed_admins_count.positive? &&
          (summary.last_admin_sign_in_at.nil? || summary.last_admin_sign_in_at < cutoff)
      end
    end

    def organisations_without_locations
      @organisations_without_locations ||= organisation_summaries.select { |s| s.locations_count.zero? }
    end

    def organisations_with_locations_but_no_ips
      @organisations_with_locations_but_no_ips ||= organisation_summaries.select do |s|
        s.locations_count.positive? && s.ips_count.zero?
      end
    end

    def organisations_with_ips_but_no_traffic
      @organisations_with_ips_but_no_traffic ||= organisation_summaries.select do |s|
        s.available_ips_count.positive? && s.active_ips_count.zero?
      end
    end

    def organisations_with_no_physical_address
      @organisations_with_no_physical_address ||= begin
        org_ids = locations_missing_physical_address.filter_map(&:organisation_id).to_set
        organisation_summaries.select { |s| org_ids.include?(s.organisation.id) }
      end
    end

    # --- Locations & IP health ---

    def locations_without_ips
      @locations_without_ips ||= @locations.select { |loc| @ips_by_location_id[loc.id].empty? }
    end

    def locations_with_ips_count
      @locations.size - locations_without_ips.size
    end

    def locations_missing_physical_address
      @locations_missing_physical_address ||= @locations.select do |loc|
        blank_or_unknown?(loc.address) && blank_or_unknown?(loc.postcode)
      end
    end

    def locations_with_unknown_postcode
      @locations_with_unknown_postcode ||= @locations.select { |loc| blank_or_unknown?(loc.postcode) }
    end

    def locations_with_ips_but_no_traffic
      @locations_with_ips_but_no_traffic ||= @locations.select do |loc|
        available = @ips_by_location_id[loc.id].select { |ip| ip_available?(ip) }
        available.any? && available.none? { |ip| @active_ip_addresses.include?(ip.address) }
      end
    end

    def ip_available?(ip)
      ip.created_at < @now.beginning_of_day
    end

    def available_ips
      @available_ips ||= @ips.select { |ip| ip_available?(ip) }
    end

    def pending_activation_ips
      @pending_activation_ips ||= @ips.reject { |ip| ip_available?(ip) }
    end

    def active_ips
      @active_ips ||= available_ips.select { |ip| @active_ip_addresses.include?(ip.address) }
    end

    def inactive_ips
      @inactive_ips ||= available_ips.select do |ip|
        !@active_ip_addresses.include?(ip.address) && @historical_ip_addresses.include?(ip.address)
      end
    end

    def unused_ips
      @unused_ips ||= available_ips.reject do |ip|
        @active_ip_addresses.include?(ip.address) || @historical_ip_addresses.include?(ip.address)
      end
    end

    def ip_status(ip)
      return :pending unless ip_available?(ip)
      return :active if @active_ip_addresses.include?(ip.address)
      return :inactive if @historical_ip_addresses.include?(ip.address)

      :unused
    end

    def ips_needing_attention
      @ips_needing_attention ||= pending_activation_ips + inactive_ips + unused_ips
    end

    # --- Users, memberships & super admins ---

    def super_admins
      @super_admins ||= @users.select(&:is_super_admin?)
    end

    def super_admins_count
      super_admins.size
    end

    def confirmed_users
      @confirmed_users ||= @users.select(&:confirmed?)
    end

    def confirmed_users_count
      confirmed_users.size
    end

    def unconfirmed_users_count
      @users.size - confirmed_users.size
    end

    def two_factor_enabled_users_count
      @two_factor_enabled_users_count ||= confirmed_users.count(&:totp_enabled?)
    end

    def locked_users_count
      @locked_users_count ||= @users.count { |user| user.locked_at.present? }
    end

    def confirmed_memberships
      @confirmed_memberships ||= @memberships.select(&:confirmed?)
    end

    def confirmed_memberships_count
      confirmed_memberships.size
    end

    def pending_invitations
      @pending_invitations ||= @memberships.reject(&:confirmed?)
    end

    def pending_invitations_count
      pending_invitations.size
    end

    def dormant_administrators_count
      @dormant_administrators_count ||= organisation_summaries.sum(&:dormant_admins_count)
    end

    # --- Certificates (platform-wide) ---

    def certificates_count
      @certificates.size
    end

    def certificate_expired?(certificate)
      @now.after?(certificate.not_after)
    end

    def certificate_not_yet_valid?(certificate)
      certificate.not_before.after?(@now)
    end

    def certificate_expiring_within?(certificate, days)
      !certificate_expired?(certificate) && @now.after?(certificate.not_after.days_ago(days))
    end

    def certificate_pending_activation?(certificate)
      certificate.created_at.present? && certificate.created_at >= @now.beginning_of_day
    end

    def certificate_has_parent?(certificate)
      return true if certificate.root_cert?

      @certificates_by_org_and_subject[[certificate.organisation_id, certificate.issuer]].any? do |candidate|
        candidate != certificate && certificate.verify(candidate)
      rescue OpenSSL::X509::CertificateError, OpenSSL::PKey::PKeyError
        false
      end
    end

    def expired_certificates
      @expired_certificates ||= @certificates.select { |cert| certificate_expired?(cert) }
    end

    def expiring_urgent_certificates
      @expiring_urgent_certificates ||= @certificates.select do |cert|
        certificate_expiring_within?(cert, CERT_EXPIRING_URGENT_DAYS)
      end
    end

    def expiring_soon_certificates
      @expiring_soon_certificates ||= @certificates.select do |cert|
        certificate_expiring_within?(cert, CERT_EXPIRING_SOON_DAYS)
      end
    end

    def not_yet_valid_certificates
      @not_yet_valid_certificates ||= @certificates.select { |cert| certificate_not_yet_valid?(cert) }
    end

    def pending_certificates
      @pending_certificates ||= @certificates.select { |cert| certificate_pending_activation?(cert) }
    end

    def valid_certificates
      @valid_certificates ||= @certificates.reject do |cert|
        certificate_expired?(cert) || certificate_not_yet_valid?(cert)
      end
    end

    def orphaned_certificates
      @orphaned_certificates ||= @certificates.reject { |cert| certificate_has_parent?(cert) }
    end

    def certificates_needing_attention
      @certificates_needing_attention ||= (
        expired_certificates +
        expiring_soon_certificates +
        not_yet_valid_certificates +
        orphaned_certificates
      ).uniq(&:id)
    end

    # --- In-memory entity lookups (zero N+1 queries in views) ---

    def organisation_for_id(organisation_id)
      @organisations_by_id[organisation_id]
    end

    def organisation_for_location(location)
      return nil unless location

      @organisations_by_id[location.organisation_id]
    end

    def organisation_for_certificate(certificate)
      @organisations_by_id[certificate.organisation_id]
    end

    def location_for_ip(ip_or_address)
      ip = ip_or_address.is_a?(Ip) ? ip_or_address : @ip_by_address[ip_or_address]
      return nil unless ip

      @locations_by_id[ip.location_id]
    end

    def organisation_for_ip(ip_or_address)
      organisation_for_location(location_for_ip(ip_or_address))
    end

    def ips_count_for_location(location)
      @ips_by_location_id[location.id].size
    end

    # --- RADIUS servers ---

    def london_radius_ips
      @radius_ips[:london]
    end

    def dublin_radius_ips
      @radius_ips[:dublin]
    end

  private

    def blank_or_unknown?(value)
      stripped = value.to_s.strip
      stripped.empty? || stripped.casecmp("unknown").zero?
    end

    def measure(bucket)
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      yield
    ensure
      elapsed_ms = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000.0
      @timings[bucket] = (@timings[bucket] + elapsed_ms).round(1)
    end

    def load_admin_data
      measure(:admin_db_ms) do
        @organisations = Organisation.order(Arel.sql("TRIM(organisations.name) ASC")).to_a
        @organisations_by_id = @organisations.index_by(&:id)

        @locations = Location.order(:address).to_a
        @locations_by_id = @locations.index_by(&:id)
        @locations_by_org_id = @locations.group_by(&:organisation_id)
        @locations_by_org_id.default = []

        @ips = Ip.order(:address).to_a
        @ip_by_address = @ips.index_by(&:address)
        @ips_by_location_id = @ips.group_by(&:location_id)
        @ips_by_location_id.default = []

        @users = User.all.to_a
        @users_by_id = @users.index_by(&:id)

        @memberships = Membership.all.to_a
        @memberships_by_org_id = @memberships.group_by(&:organisation_id)
        @memberships_by_org_id.default = []

        @mous = Mou.order(:created_at).to_a
        @mous_by_org_id = @mous.group_by(&:organisation_id)
        @mous_by_org_id.default = []

        @nominations_org_ids = Nomination.distinct.pluck(:organisation_id).to_set

        @certificates = Certificate.order(:not_after).to_a
        @certificates_by_org_id = @certificates.group_by(&:organisation_id)
        @certificates_by_org_id.default = []
        @certificates_by_org_and_subject = @certificates.group_by { |c| [c.organisation_id, c.subject] }
        @certificates_by_org_and_subject.default = []

        @authorised_email_domains_count = AuthorisedEmailDomain.count
        @custom_organisation_names_count = CustomOrganisationName.count

        @radius_ips = {
          london: ENV.fetch("LONDON_RADIUS_IPS", "").split(",").map(&:strip).reject(&:empty?),
          dublin: ENV.fetch("DUBLIN_RADIUS_IPS", "").split(",").map(&:strip).reject(&:empty?),
        }
      end
    end

    def load_session_data
      ip_addresses = @ips.map(&:address)
      if ip_addresses.empty?
        set_empty_session_data
        return
      end

      measure(:session_db_ms) do
        load_ip_activity_sets
        load_auth_aggregates(ip_addresses)
        load_unique_counts_7d(ip_addresses)
        load_per_ip_and_org_traffic_7d(ip_addresses)
        load_recent_failures(ip_addresses)
      end
    end

    def set_empty_session_data
      @active_ip_addresses = Set.new
      @historical_ip_addresses = Set.new
      empty_summary = AuthSummary.new(total: 0, successful: 0, failed: 0, mschap: 0, eap_tls: 0)
      @auth_summary_24h = empty_summary
      @auth_summary_7d = empty_summary
      @auth_summary_14d = empty_summary
      @daily_activity_7d = build_daily_activity({})
      @unique_users_7d = 0
      @unique_devices_7d = 0
      @top_organisations_7d = []
      @degraded_ips_7d = []
      @recent_failures = []
    end

    def load_ip_activity_sets
      available_addresses = available_ips.map(&:address)
      if available_addresses.empty?
        @active_ip_addresses = Set.new
        @historical_ip_addresses = Set.new
        return
      end

      active = Session
        .where(siteIP: available_addresses)
        .where("start >= ?", @now - INACTIVE_IP_DAYS.days)
        .distinct
        .pluck(:siteIP)
      @active_ip_addresses = active.to_set

      remaining = available_addresses - active
      @historical_ip_addresses = if remaining.empty?
                                   Set.new
                                 else
                                   Session.where(siteIP: remaining).distinct.pluck(:siteIP).to_set
                                 end
    end

    def load_auth_aggregates(ip_addresses)
      cutoff_14d = @now - RECENT_WINDOW_DAYS.days
      cutoff_7d = @now - DAILY_TREND_DAYS.days
      cutoff_24h = @now - 24.hours
      cutoff_7d_date = @now.to_date - (DAILY_TREND_DAYS - 1).days

      rows = Session
        .where(siteIP: ip_addresses)
        .where("start >= ?", cutoff_14d)
        .group(
          Arel.sql("DATE(start)"),
          Arel.sql(Session.sanitize_sql_array(["CASE WHEN start >= ? THEN 1 ELSE 0 END", cutoff_24h])),
          Arel.sql(Session.sanitize_sql_array(["CASE WHEN start >= ? THEN 1 ELSE 0 END", cutoff_7d])),
          :success,
          Arel.sql("CASE WHEN username IS NULL OR username = '' THEN 1 ELSE 0 END"),
        )
        .pluck(
          Arel.sql("DATE(start)"),
          Arel.sql(Session.sanitize_sql_array(["CASE WHEN start >= ? THEN 1 ELSE 0 END", cutoff_24h])),
          Arel.sql(Session.sanitize_sql_array(["CASE WHEN start >= ? THEN 1 ELSE 0 END", cutoff_7d])),
          :success,
          Arel.sql("CASE WHEN username IS NULL OR username = '' THEN 1 ELSE 0 END"),
          Arel.sql("COUNT(*)"),
        )

      buckets = {
        h24: { total: 0, successful: 0, failed: 0, mschap: 0, eap_tls: 0 },
        d7: { total: 0, successful: 0, failed: 0, mschap: 0, eap_tls: 0 },
        d14: { total: 0, successful: 0, failed: 0, mschap: 0, eap_tls: 0 },
      }
      daily = Hash.new { |h, k| h[k] = { total: 0, successful: 0, failed: 0 } }
      bool_type = ActiveModel::Type::Boolean.new

      rows.each do |date_val, is_24h, is_7d, success_val, is_eap_tls, count|
        count = count.to_i
        succeeded = bool_type.cast(success_val)
        eap_tls = bool_type.cast(is_eap_tls)
        date = date_val.to_date

        accumulate_bucket(buckets[:d14], count, succeeded, eap_tls)
        accumulate_bucket(buckets[:d7], count, succeeded, eap_tls) if bool_type.cast(is_7d)
        accumulate_bucket(buckets[:h24], count, succeeded, eap_tls) if bool_type.cast(is_24h)

        next unless date >= cutoff_7d_date

        daily[date][:total] += count
        daily[date][succeeded ? :successful : :failed] += count
      end

      @auth_summary_24h = AuthSummary.new(**buckets[:h24])
      @auth_summary_7d = AuthSummary.new(**buckets[:d7])
      @auth_summary_14d = AuthSummary.new(**buckets[:d14])
      @daily_activity_7d = build_daily_activity(daily)
    end

    def accumulate_bucket(bucket, count, succeeded, eap_tls)
      bucket[:total] += count
      bucket[succeeded ? :successful : :failed] += count
      bucket[eap_tls ? :eap_tls : :mschap] += count
    end

    def build_daily_activity(daily_hash)
      today = @now.to_date
      ((today - (DAILY_TREND_DAYS - 1).days)..today).reverse_each.map do |date|
        entry = daily_hash[date] || { total: 0, successful: 0, failed: 0 }
        DailyActivity.new(date:, total: entry[:total], successful: entry[:successful], failed: entry[:failed])
      end
    end

    def load_unique_counts_7d(ip_addresses)
      users_count, macs_count = Session
        .where(siteIP: ip_addresses)
        .where("start >= ?", @now - DAILY_TREND_DAYS.days)
        .pick(
          Arel.sql("COUNT(DISTINCT NULLIF(username, ''))"),
          Arel.sql("COUNT(DISTINCT NULLIF(mac, ''))"),
        )
      @unique_users_7d = users_count.to_i
      @unique_devices_7d = macs_count.to_i
    end

    def load_per_ip_and_org_traffic_7d(ip_addresses)
      rows = Session
        .where(siteIP: ip_addresses)
        .where("start >= ?", @now - DAILY_TREND_DAYS.days)
        .group(:siteIP, :success)
        .pluck(:siteIP, :success, Arel.sql("COUNT(*)"))

      bool_type = ActiveModel::Type::Boolean.new
      by_ip = Hash.new { |h, k| h[k] = { total: 0, successful: 0, failed: 0 } }

      rows.each do |site_ip, success_val, count|
        count = count.to_i
        by_ip[site_ip][:total] += count
        by_ip[site_ip][bool_type.cast(success_val) ? :successful : :failed] += count
      end

      ip_stats = by_ip.filter_map do |address, counts|
        ip = @ip_by_address[address]
        next unless ip

        location = @locations_by_id[ip.location_id]
        organisation = location ? @organisations_by_id[location.organisation_id] : nil
        next unless location && organisation

        IpTraffic.new(
          ip:,
          location:,
          organisation:,
          total: counts[:total],
          successful: counts[:successful],
          failed: counts[:failed],
        )
      end

      @degraded_ips_7d = ip_stats
        .select { |stat| stat.total >= DEGRADED_IP_MIN_SESSIONS && stat.success_rate < DEGRADED_IP_SUCCESS_THRESHOLD }
        .sort_by { |stat| [stat.success_rate, -stat.failed] }

      @top_organisations_7d = ip_stats
        .group_by(&:organisation)
        .map { |organisation, stats|
          org_locations = @locations_by_org_id[organisation.id]
          org_ips_count = org_locations.sum { |loc| @ips_by_location_id[loc.id].size }
          OrganisationTraffic.new(
            organisation:,
            locations_count: org_locations.size,
            ips_count: org_ips_count,
            total: stats.sum(&:total),
            successful: stats.sum(&:successful),
            failed: stats.sum(&:failed),
          )
        }
        .sort_by { |entry| -entry.total }
        .first(TOP_ORGANISATIONS_LIMIT)
    end

    def load_recent_failures(ip_addresses)
      @recent_failures = Session
        .select(:id, :start, :username, :siteIP, :mac, :ap, :authentication_reply, :eap_type, :cert_serial)
        .where(siteIP: ip_addresses, success: false)
        .where("start >= ?", @now - DAILY_TREND_DAYS.days)
        .order(start: :desc, id: :desc)
        .limit(RECENT_FAILURES_LIMIT)
        .to_a
    end

    def load_wifi_user_data
      measure(:wifi_user_db_ms) do
        @wifi_users_total_count = WifiUser.count

        cutoff_30d = @now - GROWTH_WINDOW_DAYS.days
        cutoff_mtd = @now.beginning_of_month
        cutoff_7d = @now - DAILY_TREND_DAYS.days
        earliest = [cutoff_30d, cutoff_mtd].min

        d30_total, d30_email, d30_sms, mtd_total, mtd_email, mtd_sms, d7_total = WifiUser
          .where("created_at >= ? AND created_at <= ?", earliest, @now)
          .pick(
            Arel.sql(WifiUser.sanitize_sql_array(["COALESCE(SUM(CASE WHEN created_at >= ? THEN 1 ELSE 0 END), 0)", cutoff_30d])),
            Arel.sql(WifiUser.sanitize_sql_array(["COALESCE(SUM(CASE WHEN created_at >= ? AND contact LIKE '%@%' THEN 1 ELSE 0 END), 0)", cutoff_30d])),
            Arel.sql(WifiUser.sanitize_sql_array(["COALESCE(SUM(CASE WHEN created_at >= ? AND contact LIKE '+%' THEN 1 ELSE 0 END), 0)", cutoff_30d])),
            Arel.sql(WifiUser.sanitize_sql_array(["COALESCE(SUM(CASE WHEN created_at >= ? THEN 1 ELSE 0 END), 0)", cutoff_mtd])),
            Arel.sql(WifiUser.sanitize_sql_array(["COALESCE(SUM(CASE WHEN created_at >= ? AND contact LIKE '%@%' THEN 1 ELSE 0 END), 0)", cutoff_mtd])),
            Arel.sql(WifiUser.sanitize_sql_array(["COALESCE(SUM(CASE WHEN created_at >= ? AND contact LIKE '+%' THEN 1 ELSE 0 END), 0)", cutoff_mtd])),
            Arel.sql(WifiUser.sanitize_sql_array(["COALESCE(SUM(CASE WHEN created_at >= ? THEN 1 ELSE 0 END), 0)", cutoff_7d])),
          )

        @wifi_user_signups_30d = WifiUserSignups.new(
          total: d30_total.to_i,
          email: d30_email.to_i,
          sms: d30_sms.to_i,
        )
        @wifi_user_signups_mtd = WifiUserSignups.new(
          total: mtd_total.to_i,
          email: mtd_email.to_i,
          sms: mtd_sms.to_i,
        )
        @wifi_user_signups_7d_count = d7_total.to_i
      end
    end

    def build_organisation_summaries
      dormant_cutoff = @now - DORMANT_ADMIN_DAYS.days

      @organisations.map do |organisation|
        org_locations = @locations_by_org_id[organisation.id]
        org_ips = org_locations.flat_map { |loc| @ips_by_location_id[loc.id] }
        org_available_ips = org_ips.select { |ip| ip_available?(ip) }
        org_active_ips_count = org_available_ips.count { |ip| @active_ip_addresses.include?(ip.address) }

        admin_memberships = @memberships_by_org_id[organisation.id].select(&:administrator?)
        confirmed_admins = admin_memberships.select(&:confirmed?)
        invited_admins_count = admin_memberships.size - confirmed_admins.size

        admin_sign_ins = confirmed_admins.filter_map { |m| @users_by_id[m.user_id]&.last_sign_in_at }
        dormant_admins_count = confirmed_admins.count do |membership|
          last_seen = @users_by_id[membership.user_id]&.last_sign_in_at
          last_seen.nil? || last_seen < dormant_cutoff
        end

        OrganisationSummary.new(
          organisation:,
          locations_count: org_locations.size,
          ips_count: org_ips.size,
          available_ips_count: org_available_ips.size,
          active_ips_count: org_active_ips_count,
          confirmed_admins_count: confirmed_admins.size,
          invited_admins_count:,
          dormant_admins_count:,
          latest_mou: @mous_by_org_id[organisation.id].last,
          nomination_present: @nominations_org_ids.include?(organisation.id),
          last_admin_sign_in_at: admin_sign_ins.max,
        )
      end
    end
  end
end
