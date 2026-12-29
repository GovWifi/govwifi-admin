# frozen_string_literal: true

describe Dashboard::OrganisationMetrics do
  let(:organisation) { create(:organisation, :with_cba_enabled) }
  let(:now) { Time.zone.local(2026, 6, 15, 12, 0, 0) }

  before do
    Timecop.freeze(now)
    Session.delete_all
    ENV["LONDON_RADIUS_IPS"] = "1.1.1.1,2.2.2.2"
    ENV["DUBLIN_RADIUS_IPS"] = "3.3.3.3,4.4.4.4"
  end

  after do
    Session.delete_all
    Timecop.return
  end

  context "with an empty organisation" do
    it "returns zeroed counts and incomplete setup steps" do
      metrics = described_class.new(organisation:, now:)

      expect(metrics.locations_count).to eq(0)
      expect(metrics.ips_count).to eq(0)
      expect(metrics.locations_with_ips_but_no_traffic).to be_empty
      expect(metrics.auth_summary_7d.total).to eq(0)
      expect(metrics.auth_summary_7d.success_rate).to be_nil
      expect(metrics.daily_activity_7d.size).to eq(7)
      expect(metrics.setup_complete?).to be(false)
      expect(metrics.mou_resign_required?).to be(true)
    end
  end

  context "with locations, IPs, sessions, memberships and certificates" do
    let!(:configured_location) { create(:location, organisation:, address: "10 Downing Street", postcode: "SW1A 2AA") }
    let!(:empty_location) { create(:location, organisation:, address: "Empty Office", postcode: "E1 8QS") }
    let!(:active_ip) { create(:ip, location: configured_location, address: "198.51.100.1", created_at: 20.days.ago) }
    let!(:inactive_ip) { create(:ip, location: configured_location, address: "198.51.100.2", created_at: 30.days.ago) }
    let!(:unused_ip) { create(:ip, location: configured_location, address: "198.51.100.3", created_at: 10.days.ago) }
    let!(:pending_ip) { create(:ip, location: configured_location, address: "198.51.100.4", created_at: now) }

    let!(:active_admin) { create(:user, last_sign_in_at: 2.days.ago) }
    let!(:dormant_admin) { create(:user, last_sign_in_at: 120.days.ago) }
    let!(:pending_user) { create(:user) }

    let!(:valid_cert) do
      create(:certificate, organisation:, name: "Valid Root", not_before: 1.month.ago, not_after: 1.year.from_now)
    end
    let!(:expiring_cert) do
      create(:certificate, organisation:, name: "Expiring Root", not_before: 1.month.ago, not_after: 10.days.from_now)
    end
    let!(:expired_cert) do
      create(:certificate, organisation:, name: "Expired Root", not_before: 2.months.ago, not_after: 2.days.ago)
    end

    before do
      create(:membership, :confirmed, organisation:, user: active_admin, can_manage_locations: true, can_manage_team: true)
      create(:membership, :confirmed, organisation:, user: dormant_admin, can_manage_locations: true, can_manage_team: true)
      create(:membership, :unconfirmed, organisation:, user: pending_user, can_manage_locations: false, can_manage_team: false)
      create(:mou, organisation:, version: Mou.latest_known_version)

      # 8 successful MSCHAP + 4 failed (2 MSCHAP, 2 EAP-TLS) in last 24h -> 12 total, 66.7% success (degraded)
      8.times do |i|
        create(:session, siteIP: active_ip.address, start: now - 2.hours, success: true, username: "usr00#{i}", mac: "AA-BB-CC-DD-EE-0#{i}")
      end
      2.times do
        create(:session, siteIP: active_ip.address, start: now - 3.hours, success: false, username: "usr001", mac: "AA-BB-CC-DD-EE-01")
      end
      2.times do
        create(:session, siteIP: active_ip.address, start: now - 4.hours, success: false, username: nil, mac: "AA-BB-CC-DD-EE-99")
      end
      # Older session beyond 10 days for inactive_ip
      create(:session, siteIP: inactive_ip.address, start: now - 13.days, success: true, username: "old001", mac: "11-22-33-44-55-66")
    end

    it "classifies locations and IP activity states accurately" do
      metrics = described_class.new(organisation:, now:)

      expect(metrics.locations_count).to eq(2)
      expect(metrics.locations_with_ips_count).to eq(1)
      expect(metrics.locations_without_ips).to contain_exactly(empty_location)

      expect(metrics.active_ips).to contain_exactly(active_ip)
      expect(metrics.inactive_ips).to contain_exactly(inactive_ip)
      expect(metrics.unused_ips).to contain_exactly(unused_ip)
      expect(metrics.pending_activation_ips).to contain_exactly(pending_ip)

      # configured_location has an active IP, so it is not flagged.
      expect(metrics.locations_with_ips_but_no_traffic).to be_empty
    end

    it "aggregates authentication windows, unique counts, degraded IPs and failures" do
      metrics = described_class.new(organisation:, now:)

      expect(metrics.auth_summary_24h.total).to eq(12)
      expect(metrics.auth_summary_24h.successful).to eq(8)
      expect(metrics.auth_summary_24h.failed).to eq(4)
      expect(metrics.auth_summary_24h.mschap).to eq(10)
      expect(metrics.auth_summary_24h.eap_tls).to eq(2)
      expect(metrics.auth_summary_24h.success_rate).to eq(66.7)

      expect(metrics.auth_summary_7d.total).to eq(12)
      expect(metrics.auth_summary_14d.total).to eq(13)
      expect(metrics.unique_users_7d).to eq(8)
      expect(metrics.unique_devices_7d).to eq(9)

      expect(metrics.degraded_ips_7d.map(&:ip)).to contain_exactly(active_ip)
      expect(metrics.top_locations_7d.first.location).to eq(configured_location)
      expect(metrics.recent_failures.size).to eq(4)
    end

    context "with a location whose registered IPs have received no recent traffic" do
      let!(:dead_location) { create(:location, organisation:, address: "Dead Site", postcode: "W1D 3QF") }
      let!(:stale_ip) { create(:ip, location: dead_location, address: "198.51.100.50", created_at: 40.days.ago) }

      it "flags the location, but not a location whose only IP is still pending" do
        metrics = described_class.new(organisation:, now:)

        expect(metrics.locations_with_ips_but_no_traffic).to contain_exactly(dead_location)
      end
    end

    it "classifies team, governance, and certificate health accurately" do
      metrics = described_class.new(organisation:, now:)

      expect(metrics.mou_signed?).to be(true)
      expect(metrics.meets_confirmed_admin_minimum?).to be(true)
      expect(metrics.pending_memberships.map(&:user)).to contain_exactly(pending_user)
      expect(metrics.dormant_administrators.map(&:user)).to contain_exactly(dormant_admin)

      expect(metrics.valid_certificates).to contain_exactly(valid_cert, expiring_cert)
      expect(metrics.expiring_soon_certificates).to contain_exactly(expiring_cert)
      expect(metrics.expired_certificates).to contain_exactly(expired_cert)
      expect(metrics.setup_complete?).to be(true)
    end
  end
end
