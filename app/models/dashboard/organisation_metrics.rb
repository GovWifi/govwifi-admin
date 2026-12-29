# frozen_string_literal: true

module Dashboard
  class OrganisationMetrics
    INACTIVE_IP_DAYS = 10
    CERT_EXPIRING_SOON_DAYS = 30
    CERT_EXPIRING_URGENT_DAYS = 14
    DORMANT_ADMIN_DAYS = 90
    DEGRADED_IP_MIN_SESSIONS = 10
    DEGRADED_IP_SUCCESS_THRESHOLD = 80
    RECENT_FAILURES_LIMIT = 10
    TOP_LOCATIONS_LIMIT = 5
    RECENT_WINDOW_DAYS = 14
    DAILY_TREND_DAYS = 7

    AuthSummary = Data.define(:total, :successful, :failed, :mschap, :eap_tls) do
      def success_rate
        return nil if total.zero?

        ((successful.to_f / total) * 100).round(1)
      end

      def eap_tls_rate
        return nil if total.zero?

        ((eap_tls.to_f / total) * 100).round(1)
      end
    end

    DailyActivity = Data.define(:date, :total, :successful, :failed) do
      def success_rate
        return nil if total.zero?

        ((successful.to_f / total) * 100).round(1)
      end
    end

    LocationTraffic = Data.define(:location, :ips_count, :total, :successful, :failed) do
      def success_rate
        return nil if total.zero?

        ((successful.to_f / total) * 100).round(1)
      end
    end

    IpTraffic = Data.define(:ip, :location, :total, :successful, :failed) do
      def success_rate
        return nil if total.zero?

        ((successful.to_f / total) * 100).round(1)
      end
    end

    attr_reader :organisation,
                :timings,
                :locations,
                :ips,
                :auth_summary_24h,
                :auth_summary_7d,
                :auth_summary_14d,
                :daily_activity_7d,
                :unique_users_7d,
                :unique_devices_7d,
                :top_locations_7d,
                :degraded_ips_7d,
                :recent_failures,
                :memberships,
                :nomination,
                :certificates

    delegate :cba_enabled?, to: :organisation

    def initialize(organisation:, now: Time.zone.now, include_member_users: true)
      @organisation = organisation
      @now = now
      @include_member_users = include_member_users
      @timings = { admin_db_ms: 0.0, session_db_ms: 0.0 }
      load_admin_data
      load_session_data
    end

    # --- Locations & IPs ---

    def locations_count
      @locations.size
    end

    def locations_with_ips_count
      @locations.size - locations_without_ips.size
    end

    def locations_without_ips
      @locations_without_ips ||= @locations.select { |loc| loc.ips.empty? }
    end

    # Locations that have at least one (available) authenticator IP registered,
    # but none of those IPs have received authentication traffic in the active window.
    def locations_with_ips_but_no_traffic
      @locations_with_ips_but_no_traffic ||= @locations.select do |location|
        available = location.ips.select(&:available?)
        available.any? && available.none? { |ip| @active_ip_addresses.include?(ip.address) }
      end
    end

    def recent_locations
      cutoff = @now - 30.days
      @recent_locations ||= @locations.select { |loc| loc.created_at && loc.created_at >= cutoff }
    end

    def ips_count
      @ips.size
    end

    def pending_activation_ips
      @pending_activation_ips ||= @ips.reject(&:available?)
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
      return :pending unless ip.available?
      return :active if @active_ip_addresses.include?(ip.address)
      return :inactive if @historical_ip_addresses.include?(ip.address)

      :unused
    end

    def ips_needing_attention
      @ips_needing_attention ||= pending_activation_ips + inactive_ips + unused_ips
    end

    # --- Authentication Activity (Read Replica) ---

    def location_for_ip(address)
      @ip_by_address[address]&.location
    end

    # --- Team & Governance ---

    def confirmed_memberships
      @confirmed_memberships ||= @memberships.select(&:confirmed?)
    end

    def pending_memberships
      @pending_memberships ||= @memberships.reject(&:confirmed?)
    end

    def administrators
      @administrators ||= @memberships.select(&:administrator?)
    end

    def confirmed_administrators
      @confirmed_administrators ||= administrators.select(&:confirmed?)
    end

    def location_managers
      @location_managers ||= @memberships.select(&:manage_locations?)
    end

    def view_only_members
      @view_only_members ||= @memberships.select(&:view_only?)
    end

    def dormant_administrators
      cutoff = @now - DORMANT_ADMIN_DAYS.days
      @dormant_administrators ||= confirmed_administrators.select do |membership|
        last_seen = membership.user.last_sign_in_at
        last_seen.nil? || last_seen < cutoff
      end
    end

    def meets_invited_admin_minimum?
      administrators.size >= 2
    end

    def meets_confirmed_admin_minimum?
      confirmed_administrators.size >= 2
    end

    def latest_mou
      @mous.last
    end

    def mou_signed?
      !mou_resign_required?
    end

    def mou_resign_required?
      return true if @mous.empty?
      return true if organisation.mou_resign_required_at.present?

      latest_mou.version < Mou.latest_known_version
    end

    # --- Certificates ---

    def certificates_count
      @certificates.size
    end

    def expired_certificates
      @expired_certificates ||= @certificates.select(&:expired?)
    end

    def expiring_soon_certificates
      @expiring_soon_certificates ||= @certificates.select do |cert|
        !cert.expired? && cert.nearly_expired?(CERT_EXPIRING_SOON_DAYS)
      end
    end

    def expiring_urgent_certificates
      @expiring_urgent_certificates ||= @certificates.select do |cert|
        !cert.expired? && cert.nearly_expired?(CERT_EXPIRING_URGENT_DAYS)
      end
    end

    def not_yet_valid_certificates
      @not_yet_valid_certificates ||= @certificates.select(&:not_yet_valid?)
    end

    def pending_certificates
      @pending_certificates ||= @certificates.select { |cert| cert.created_at&.today? }
    end

    def valid_certificates
      @valid_certificates ||= @certificates.reject do |cert|
        cert.expired? || cert.not_yet_valid?
      end
    end

    def orphaned_certificates
      @orphaned_certificates ||= @certificates.reject { |cert| certificate_has_parent?(cert) }
    end

    def certificate_has_parent?(certificate)
      return true if certificate.root_cert?

      @certificates_by_subject[certificate.issuer].any? do |candidate|
        certificate.verify(candidate)
      rescue OpenSSL::X509::CertificateError, OpenSSL::PKey::PKeyError
        false
      end
    end

    # --- RADIUS Servers ---

    def london_radius_ips
      @radius_ips[:london]
    end

    def dublin_radius_ips
      @radius_ips[:dublin]
    end

    # --- Setup Progress ---

    def setup_complete?
      setup_steps.all? { |step| step[:complete] }
    end

    def completed_setup_steps_count
      setup_steps.count { |step| step[:complete] }
    end

    def total_setup_steps_count
      setup_steps.size
    end

    def setup_steps
      @setup_steps ||= build_setup_steps
    end

  private

    def available_ips
      @available_ips ||= @ips.select(&:available?)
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
        @locations = Location.where(organisation:).includes(:ips).order(:address).to_a
        @ips = @locations.flat_map(&:ips)
        @ip_by_address = @ips.index_by(&:address)
        memberships_scope = organisation.memberships
        memberships_scope = memberships_scope.includes(:user) if @include_member_users
        @memberships = memberships_scope.to_a
        @mous = organisation.mous.order(:created_at).to_a
        @nomination = organisation.nomination
        @certificates = cba_enabled? ? Certificate.where(organisation:).order(:not_after).to_a : []
        @certificates_by_subject = @certificates.group_by(&:subject)
        @certificates_by_subject.default = []
        @radius_ips = UseCases::Organisation::ViewRadiusIpAddresses.new(organisation_id: organisation.id).execute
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
        load_per_ip_traffic_7d(ip_addresses)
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
      @top_locations_7d = []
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
        if succeeded
          daily[date][:successful] += count
        else
          daily[date][:failed] += count
        end
      end

      @auth_summary_24h = AuthSummary.new(**buckets[:h24])
      @auth_summary_7d = AuthSummary.new(**buckets[:d7])
      @auth_summary_14d = AuthSummary.new(**buckets[:d14])
      @daily_activity_7d = build_daily_activity(daily)
    end

    def accumulate_bucket(bucket, count, succeeded, eap_tls)
      bucket[:total] += count
      if succeeded
        bucket[:successful] += count
      else
        bucket[:failed] += count
      end

      if eap_tls
        bucket[:eap_tls] += count
      else
        bucket[:mschap] += count
      end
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

    def load_per_ip_traffic_7d(ip_addresses)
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
        if bool_type.cast(success_val)
          by_ip[site_ip][:successful] += count
        else
          by_ip[site_ip][:failed] += count
        end
      end

      ip_stats = by_ip.filter_map do |address, counts|
        ip = @ip_by_address[address]
        next unless ip

        IpTraffic.new(
          ip:,
          location: ip.location,
          total: counts[:total],
          successful: counts[:successful],
          failed: counts[:failed],
        )
      end

      @degraded_ips_7d = ip_stats
        .select { |stat| stat.total >= DEGRADED_IP_MIN_SESSIONS && stat.success_rate < DEGRADED_IP_SUCCESS_THRESHOLD }
        .sort_by { |stat| [stat.success_rate, -stat.failed] }

      by_location = ip_stats.group_by(&:location).map do |location, stats|
        LocationTraffic.new(
          location:,
          ips_count: location.ips.size,
          total: stats.sum(&:total),
          successful: stats.sum(&:successful),
          failed: stats.sum(&:failed),
        )
      end

      @top_locations_7d = by_location.sort_by { |loc| -loc.total }.first(TOP_LOCATIONS_LIMIT)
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

    def build_setup_steps
      steps = [
        {
          key: :mou,
          title: "Sign the Memorandum of Understanding (MOU)",
          complete: mou_signed?,
          nominated: !mou_signed? && nomination.present?,
        },
        {
          key: :admins,
          title: "Have at least 2 confirmed administrators",
          complete: meets_confirmed_admin_minimum?,
          in_progress: !meets_confirmed_admin_minimum? && meets_invited_admin_minimum?,
        },
        {
          key: :locations,
          title: "Add at least one location",
          complete: locations_count.positive?,
        },
        {
          key: :ips,
          title: "Register authenticator IP addresses",
          complete: ips_count.positive?,
        },
        {
          key: :traffic,
          title: "Receive authentication traffic from your network",
          complete: active_ips.any?,
          waiting: ips_count.positive? && active_ips.empty? && pending_activation_ips.any?,
        },
      ]

      if cba_enabled?
        steps << {
          key: :certificates,
          title: "Upload Certificate-Based Authentication (CBA) certificates",
          complete: valid_certificates.any?,
        }
      end

      steps
    end
  end
end
