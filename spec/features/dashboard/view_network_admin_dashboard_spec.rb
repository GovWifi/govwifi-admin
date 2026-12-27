# frozen_string_literal: true

describe "View network admin dashboard", type: :feature do
  let(:organisation) { create(:organisation, :with_cba_enabled) }

  before do
    Session.delete_all
    ENV["LONDON_RADIUS_IPS"] = "1.1.1.1,2.2.2.2"
    ENV["DUBLIN_RADIUS_IPS"] = "3.3.3.3,4.4.4.4"
  end

  after do
    Session.delete_all
  end

  context "when logged out" do
    before { visit dashboard_path }

    it_behaves_like "not signed in"
  end

  context "when signed in as an administrator" do
    let(:admin) { create(:user) }
    let!(:location) { create(:location, organisation:, address: "10 Downing Street", postcode: "SW1A 2AA") }
    let!(:ip) { create(:ip, location:, address: "198.51.100.25", created_at: 5.days.ago) }

    before do
      create(:membership, :confirmed, user: admin, organisation:, can_manage_locations: true, can_manage_team: true)
      create(:session, siteIP: ip.address, start: 2.hours.ago, success: true, username: "abc123", mac: "AA-BB-CC-DD-EE-01")
      create(:session, siteIP: ip.address, start: 1.hour.ago, success: false, username: "def456", mac: "AA-BB-CC-DD-EE-02")
      sign_in_user admin
      visit dashboard_path
    end

    it "shows the dashboard heading, organisation name, role tag and key metrics" do
      expect(page).to have_css("h1", text: "Dashboard")
      expect(page).to have_content(organisation.display_name)
      expect(page).to have_css(".govuk-tag", text: "Administrator")
      expect(page).to have_content("Authentication requests (7 days)")
      expect(page).to have_content("Locations")
      expect(page).to have_content("Authenticator IPs")
      expect(page).to have_content("Team members")
    end

    it "surfaces attention items and administrator actions" do
      expect(page).to have_content("Memorandum of Understanding (MOU) not signed")
      expect(page).to have_link("Sign the MOU")
      expect(page).to have_link("Invite a team member")
      expect(page).to have_link("Add a location")
      expect(page).to have_link("Add a certificate")
    end

    it "links to the dashboard in the sidebar navigation" do
      expect(page).to have_link("Dashboard", href: dashboard_path)
    end
  end

  context "when signed in as a view-only team member" do
    let(:viewer) { create(:user) }

    before do
      create(:membership, :confirmed, user: viewer, organisation:, can_manage_locations: false, can_manage_team: false)
      sign_in_user viewer
      visit dashboard_path
    end

    it "renders read-only view without management actions" do
      expect(page).to have_css(".govuk-tag", text: "View only")
      expect(page).not_to have_link("Add a location")
      expect(page).not_to have_link("Invite a team member")
      expect(page).not_to have_link("Sign the MOU")
      expect(page).to have_link("Search logs")
    end
  end

  context "when signed in as a super admin with an assumed organisation" do
    let(:super_admin) { create(:user, :super_admin) }

    before do
      create(:membership, :confirmed, user: super_admin, organisation:, can_manage_locations: true, can_manage_team: true)
      sign_in_user super_admin
      visit dashboard_path(preview_role: Membership::Permissions::VIEW_ONLY)
    end

    it "allows previewing the view-only dashboard via the playground switcher" do
      expect(page).to have_content("Preview dashboard by role:")
      expect(page).to have_link("Reset to your role (Administrator)")
      expect(page).not_to have_link("Add a location")
      expect(page).not_to have_link("Invite a team member")
    end
  end
end
