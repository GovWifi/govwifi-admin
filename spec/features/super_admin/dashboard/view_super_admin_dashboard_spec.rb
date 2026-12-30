# frozen_string_literal: true

describe "View super admin dashboard", type: :feature do
  before do
    Session.delete_all
    ENV["LONDON_RADIUS_IPS"] = "1.1.1.1,2.2.2.2"
    ENV["DUBLIN_RADIUS_IPS"] = "3.3.3.3,4.4.4.4"
  end

  after do
    Session.delete_all
  end

  context "when logged out" do
    before { visit super_admin_dashboard_path }

    it_behaves_like "not signed in"
  end

  context "when signed in as a regular user" do
    let(:user) { create(:user) }
    let(:organisation) { create(:organisation) }

    before do
      create(:membership, :confirmed, user: user, organisation: organisation)
      sign_in_user user
      visit super_admin_dashboard_path
    end

    it "redirects away from the dashboard" do
      expect(page).not_to have_current_path(super_admin_dashboard_path)
    end
  end

  context "when signed in as a super admin" do
    let(:super_admin) { create(:user, :super_admin) }
    let(:organisation) { create(:organisation) }
    let(:location) { create(:location, organisation: organisation, address: "10 Downing Street", postcode: "SW1A 2AA") }
    let(:ip) { create(:ip, location: location, address: "198.51.100.25", created_at: 5.days.ago) }

    before do
      create(:membership, :confirmed, user: super_admin, organisation: organisation)
      create(:session, siteIP: ip.address, start: 2.hours.ago, success: true, username: "abc123", mac: "AA-BB-CC-DD-EE-01")
      sign_in_user super_admin
      visit super_admin_dashboard_path
    end

    it "shows the super admin dashboard heading and key metrics" do
      expect(page).to have_css("h1", text: "Dashboard")
      expect(page).to have_css(".govuk-tag", text: "Super administrator")
      expect(page).to have_content("Organisations")
      expect(page).to have_content("Authentication requests (7 days)")
      expect(page).to have_content("Organisations with no signed MOU")
      expect(page).to have_content("Organisations with < 2 admins")
      expect(page).to have_content("Locations")
      expect(page).to have_content("Authenticator IPs")
      expect(page).to have_content("End-user WiFi accounts")
    end

    it "shows the CBA health board" do
      expect(page).to have_css("h2.govuk-heading-m", text: "Certificate-Based Authentication (CBA)")
      expect(page).to have_content("Valid")
      expect(page).to have_css("strong.govuk-tag", text: "Valid")
      expect(page).to have_link("Review CBA organisations")
    end

    it "renders the attention items section" do
      expect(page).to have_content("Needs attention")
    end

    it "contains the explore platform metrics section with tabs" do
      expect(page).to have_content("Explore platform metrics")
      expect(page).to have_link("Organisation hygiene")
      expect(page).to have_link("Activity")
      expect(page).to have_link("Locations & IPs")
      expect(page).to have_link("Certificates")
      expect(page).to have_link("Growth & admin")
    end

    it "links to the dashboard in the sidebar navigation" do
      expect(page).to have_link("Dashboard", href: super_admin_dashboard_path)
    end
  end
end
