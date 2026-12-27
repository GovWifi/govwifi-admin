# frozen_string_literal: true

namespace :dashboard do
  desc "Enrich development database with realistic data for the network admin dashboard playground"
  task seed_playground: :environment do
    abort "This task is only intended for the development environment." unless Rails.env.development?

    require "openssl"
    require "faker"

    build_self_signed_cert = lambda do |common_name:, not_before:, not_after:, issuer_cert: nil, issuer_key: nil|
      key = OpenSSL::PKey::RSA.new(2048)
      cert = OpenSSL::X509::Certificate.new
      cert.version = 2
      cert.serial = Random.rand(1_000_000..9_999_999)
      cert.subject = OpenSSL::X509::Name.parse("/C=GB/O=GovWifi Playground/CN=#{common_name}")
      cert.issuer = issuer_cert ? issuer_cert.subject : cert.subject
      cert.public_key = key.public_key
      cert.not_before = not_before
      cert.not_after = not_after

      ef = OpenSSL::X509::ExtensionFactory.new
      ef.subject_certificate = cert
      ef.issuer_certificate = issuer_cert || cert
      cert.add_extension(ef.create_extension("basicConstraints", "CA:TRUE", true))
      cert.add_extension(ef.create_extension("keyUsage", "keyCertSign,cRLSign", true))
      cert.sign(issuer_key || key, OpenSSL::Digest.new("SHA256"))
      [cert, key]
    end

    upsert_certificate = lambda do |org:, name:, pem:, created_at: 30.days.ago|
      parsed = Certificate.parse_certificate(pem)
      cert = org.certificates.find_or_initialize_by(name:)
      cert.assign_attributes(
        content: parsed.content,
        fingerprint: parsed.fingerprint,
        subject: parsed.subject,
        issuer: parsed.issuer,
        not_before: parsed.not_before,
        not_after: parsed.not_after,
        serial: parsed.serial,
      )
      cert.save!
      cert.update_column(:created_at, created_at)
      cert
    end

    test_user = User.find_by!(email: "test@gov.uk")

    # 1. Enrich UKTI Education with realistic mixed health signals
    ukti = Organisation.find_by!(name: "UKTI Education")
    ukti.update!(cba_enabled: true)

    # Ensure role variety + dormant admin
    loc_mgr = User.find_or_initialize_by(email: "locations.manager@gov.uk")
    if loc_mgr.new_record?
      loc_mgr.assign_attributes(
        name: "Alex Morgan",
        password: "password123456",
        confirmed_at: 20.days.ago,
        last_sign_in_at: 2.days.ago,
      )
      loc_mgr.save!
    end
    loc_mgr_membership = ukti.memberships.find_or_initialize_by(user: loc_mgr)
    loc_mgr_membership.assign_attributes(
      can_manage_locations: true,
      can_manage_team: false,
      confirmed_at: 20.days.ago,
    )
    loc_mgr_membership.save!

    viewer = User.find_or_initialize_by(email: "viewer@gov.uk")
    if viewer.new_record?
      viewer.assign_attributes(
        name: "Sam Taylor",
        password: "password123456",
        confirmed_at: 15.days.ago,
        last_sign_in_at: 4.days.ago,
      )
      viewer.save!
    end
    viewer_membership = ukti.memberships.find_or_initialize_by(user: viewer)
    viewer_membership.assign_attributes(
      can_manage_locations: false,
      can_manage_team: false,
      confirmed_at: 15.days.ago,
    )
    viewer_membership.save!

    dormant = User.find_or_initialize_by(email: "dormant.admin@gov.uk")
    if dormant.new_record?
      dormant.assign_attributes(
        name: "Jordan Patel",
        password: "password123456",
        confirmed_at: 200.days.ago,
        last_sign_in_at: 140.days.ago,
      )
      dormant.save!
    end
    dormant_membership = ukti.memberships.find_or_initialize_by(user: dormant)
    dormant_membership.assign_attributes(
      can_manage_locations: true,
      can_manage_team: true,
      confirmed_at: 200.days.ago,
    )
    dormant_membership.save!

    # Add a pending activation IP (created today) + populate sessions across 14 days
    momentum = ukti.locations.find_by(address: "Momentum Centre, London") || ukti.locations.first
    southwark = ukti.locations.find_by(address: "136 Southwark Street, London") || ukti.locations.second

    if momentum.ips.none? { |ip| !ip.available? }
      Ip.create!(address: "198.51.100.42", location: momentum, created_at: Time.zone.now)
    end

    # Pick dedicated IPs for realistic traffic profiles
    healthy_ip = momentum.ips.find(&:available?)
    degraded_ip = southwark&.ips&.find(&:available?)
    inactive_ip = momentum.ips.select(&:available?).second

    if healthy_ip
      healthy_ip.update_column(:created_at, 45.days.ago)
      # Spread 14 days of mostly-healthy MSCHAP + EAP-TLS sessions
      (0..13).each do |days_ago|
        day_time = Time.zone.now - days_ago.days
        next if Session.where(siteIP: healthy_ip.address, start: day_time.all_day).exists?

        18.times do |i|
          is_eap = (i % 5).zero?
          Session.create!(
            start: day_time - rand(1..600).minutes,
            siteIP: healthy_ip.address,
            username: is_eap ? nil : sprintf("usr%03d", (i % 12) + 1),
            mac: sprintf("AA-BB-CC-00-%02X-%02X", days_ago, i % 15),
            ap: "00:11:22:33:44:55",
            success: i < 17,
            authentication_reply: i < 17 ? "" : "Access-Reject: Invalid credentials",
            eap_type: is_eap ? "TLS" : "PEAP",
            cert_serial: is_eap ? "9001234567" : "",
          )
        end
      end
    end

    if degraded_ip
      degraded_ip.update_column(:created_at, 30.days.ago)
      unless Session.where(siteIP: degraded_ip.address).where("start >= ?", 7.days.ago).exists?
        30.times do |i|
          succeeded = i < 16
          Session.create!(
            start: Time.zone.now - rand(1..120).hours,
            siteIP: degraded_ip.address,
            username: sprintf("stf%03d", (i % 8) + 1),
            mac: sprintf("DD-EE-FF-11-22-%02X", i % 10),
            ap: "66:77:88:99:AA:BB",
            success: succeeded,
            authentication_reply: succeeded ? "" : ["Access-Reject: Bad shared secret", "Access-Reject: TLS handshake failed"].sample,
            eap_type: "PEAP",
          )
        end
      end
    end

    if inactive_ip
      inactive_ip.update_column(:created_at, 60.days.ago)
      unless Session.where(siteIP: inactive_ip.address).exists?
        Session.create!(
          start: 18.days.ago,
          siteIP: inactive_ip.address,
          username: "oldusr",
          mac: "11-22-33-44-55-66",
          ap: "AA:BB:CC:DD:EE:FF",
          success: true,
        )
      end
    end

    # Certificates covering all statuses on UKTI Education
    root_cert, root_key = build_self_signed_cert.call(
      common_name: "UKTI Root CA 2026",
      not_before: 1.year.ago,
      not_after: 2.years.from_now,
    )
    inter_cert, _inter_key = build_self_signed_cert.call(
      common_name: "UKTI Issuing CA (Expiring Soon)",
      not_before: 1.year.ago,
      not_after: 10.days.from_now,
      issuer_cert: root_cert,
      issuer_key: root_key,
    )
    expired_cert, _expired_key = build_self_signed_cert.call(
      common_name: "UKTI Legacy Root CA 2023",
      not_before: 2.years.ago,
      not_after: 5.days.ago,
    )
    pending_cert, _pending_key = build_self_signed_cert.call(
      common_name: "UKTI NextGen CA 2027",
      not_before: 1.day.ago,
      not_after: 3.years.from_now,
      issuer_cert: root_cert,
      issuer_key: root_key,
    )

    upsert_certificate.call(org: ukti, name: "UKTI Root CA 2026", pem: root_cert.to_pem, created_at: 90.days.ago)
    upsert_certificate.call(org: ukti, name: "UKTI Issuing CA", pem: inter_cert.to_pem, created_at: 60.days.ago)
    upsert_certificate.call(org: ukti, name: "UKTI Legacy Root CA", pem: expired_cert.to_pem, created_at: 400.days.ago)
    upsert_certificate.call(org: ukti, name: "UKTI NextGen CA", pem: pending_cert.to_pem, created_at: Time.zone.now)

    # 2. Create a fully healthy, compliant organisation ("Accelerated Access Review") for comparison
    healthy_org = Organisation.find_or_create_by!(name: "Accelerated Access Review") do |org|
      org.service_email = "wifi-support@aar.gov.uk"
      org.cba_enabled = false
    end

    [test_user, loc_mgr].each do |usr|
      m = healthy_org.memberships.find_or_initialize_by(user: usr)
      m.assign_attributes(can_manage_locations: true, can_manage_team: true, confirmed_at: 30.days.ago)
      m.save!
    end

    if healthy_org.mous.empty?
      healthy_org.mous.create!(
        name: "Test Administrator",
        email_address: test_user.email,
        job_role: "Head of Network Operations",
        version: Mou.latest_known_version,
        user: test_user,
      )
    end

    hq = healthy_org.locations.find_or_create_by!(address: "10 Victoria Street, London", postcode: "SW1H 0NB")
    hq_ip = hq.ips.first || Ip.create!(address: "203.0.113.10", location: hq, created_at: 20.days.ago)
    hq_ip.update_column(:created_at, 20.days.ago)

    unless Session.where(siteIP: hq_ip.address).where("start >= ?", 7.days.ago).exists?
      (0..6).each do |days_ago|
        25.times do |i|
          Session.create!(
            start: Time.zone.now - days_ago.days - rand(1..300).minutes,
            siteIP: hq_ip.address,
            username: sprintf("aar%03d", (i % 20) + 1),
            mac: sprintf("00-AA-BB-CC-%02X-%02X", days_ago, i),
            ap: "11:22:33:44:55:66",
            success: i < 24,
            authentication_reply: i < 24 ? "" : "Access-Reject: Invalid credentials",
          )
        end
      end
    end

    puts "Dashboard playground data seeded successfully!"
    puts "  1. UKTI Education (active org with alerts, CBA certs, degraded IP, mixed roles)"
    puts "  2. Accelerated Access Review (fully setup, healthy, all-clear org)"
    puts "  3. Academy for Social Justice Commissioning (empty onboarding org)"
    puts "Sign in at http://localhost:8080 as test@gov.uk / password (2FA bypassed)."
  end
end
