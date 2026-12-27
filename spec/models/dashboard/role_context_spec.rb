# frozen_string_literal: true

describe Dashboard::RoleContext do
  let(:organisation) { create(:organisation, :with_cba_enabled) }
  let(:user) { create(:user) }

  context "when the user is an administrator" do
    before do
      create(:membership, :confirmed, user:, organisation:, can_manage_locations: true, can_manage_team: true)
    end

    it "grants full organisation management permissions" do
      context = described_class.new(user:, organisation:)

      expect(context.effective_role).to eq(Membership::Permissions::ADMINISTRATOR)
      expect(context.can_manage_locations?).to be(true)
      expect(context.can_manage_team?).to be(true)
      expect(context.can_manage_certificates?).to be(true)
      expect(context.can_manage_mou?).to be(true)
      expect(context.view_only?).to be(false)
      expect(context.previewing?).to be(false)
    end

    it "ignores preview_role outside development for non-super-admins" do
      context = described_class.new(user:, organisation:, preview_role: Membership::Permissions::VIEW_ONLY)

      expect(context.can_preview_roles?).to be(false)
      expect(context.effective_role).to eq(Membership::Permissions::ADMINISTRATOR)
      expect(context.previewing?).to be(false)
    end
  end

  context "when the user has manage_locations role" do
    before do
      create(:membership, :confirmed, user:, organisation:, can_manage_locations: true, can_manage_team: false)
    end

    it "allows locations and certificates but not team or MOU management" do
      context = described_class.new(user:, organisation:)

      expect(context.effective_role).to eq(Membership::Permissions::MANAGE_LOCATIONS)
      expect(context.can_manage_locations?).to be(true)
      expect(context.can_manage_certificates?).to be(true)
      expect(context.can_manage_team?).to be(false)
      expect(context.can_manage_mou?).to be(false)
      expect(context.view_only?).to be(false)
    end
  end

  context "when the user has view_only role" do
    before do
      create(:membership, :confirmed, user:, organisation:, can_manage_locations: false, can_manage_team: false)
    end

    it "marks the context as view only with no management permissions" do
      context = described_class.new(user:, organisation:)

      expect(context.effective_role).to eq(Membership::Permissions::VIEW_ONLY)
      expect(context.can_manage_locations?).to be(false)
      expect(context.can_manage_certificates?).to be(false)
      expect(context.can_manage_team?).to be(false)
      expect(context.can_manage_mou?).to be(false)
      expect(context.view_only?).to be(true)
    end
  end

  context "when the user is a super admin previewing another role" do
    let(:user) { create(:user, :super_admin) }

    it "allows previewing view_only without changing actual_role" do
      context = described_class.new(user:, organisation:, preview_role: Membership::Permissions::VIEW_ONLY)

      expect(context.can_preview_roles?).to be(true)
      expect(context.actual_role).to eq(Membership::Permissions::ADMINISTRATOR)
      expect(context.effective_role).to eq(Membership::Permissions::VIEW_ONLY)
      expect(context.previewing?).to be(true)
      expect(context.view_only?).to be(true)
    end
  end
end
