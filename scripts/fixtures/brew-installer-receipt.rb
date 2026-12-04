# Exercise Homebrew's real cask lifecycle in a temporary Caskroom.
# The download and system authorization transports are local fixtures.
require_relative "../../apps/macos/Packages/CloakToolsCore/Sources/CloakToolsCore/Resources/CloakToolsCask"
require "tmpdir"
require "fileutils"

raise "unexpected privilege" if Process.euid.zero? || !Homebrew::EnvConfig.no_sudo?

Dir.mktmpdir("cloaktools-isolated-caskroom") do |dir|
  scratch = Pathname(dir).realpath
  room = scratch/"Caskroom"
  room.mkpath
  token = "cloaktools-receipt-fixture"
  Cask::Caskroom.define_singleton_method(:path) { room }
  fixture = scratch/"Fixture.pkg"
  fixture.write("Fixture bytes")
  digest = Digest::SHA256.file(fixture).hexdigest
  has_removal_step = false
  current = nil
  version = "1.0"
  approval = :ok
  requests = 0
  Cask::CaskLoader.define_singleton_method(:load) do |name, **opts|
    raise "Unexpected cask" unless name == "homebrew/cask/#{token}"
    source = <<~EOS
      cask "#{token}" do
        version "#{version}"
        sha256 "#{digest}"
        url "https://example.org/Fixture.pkg"
        pkg "Fixture.pkg"
        #{'uninstall pkgutil: "org.example.fixture"' if has_removal_step}
      end
    EOS
    current = Cask::Cask.new(token, source: source, tap: CoreCaskTap.instance) do
      version version
      sha256 digest
      url "https://example.org/Fixture.pkg"
      pkg "Fixture.pkg"
      uninstall pkgutil: "org.example.fixture" if has_removal_step
    end
    current
  end
  # Route the preview download and extraction to the temporary Caskroom.
  # Invoke Homebrew's real preflight, pkg artifact, receipt writer and cleanup.
  Cask::Installer.define_method(:fetch) { |**| prelude }
  Cask::Installer.define_method(:extract_primary_container) do |to: @cask.staged_path|
    raise "unexpected staging path" unless to.to_s.start_with?(room.to_s + "/")
    to.mkpath
    FileUtils.cp(fixture, to/"Fixture.pkg")
  end
  Cask::Installer.define_method(:process_rename_operations) { |**| }
  # No system dialog or installer can be run by this test.
  VerifiedPackageCommand.define_singleton_method(:system) { |*args, **opts| true }
  Open3.define_singleton_method(:capture2e) do |*args|
    raise "unexpected transport" unless args[0] == "/usr/bin/osascript" && args[2].start_with?(room.to_s + "/")
    requests += 1
    [approval == :cancel ? "CLOAKTOOLS_CANCELLED" : "", Struct.new(:success?).new(true)]
  end
  CloakToolsCask.run("install", token, version, digest)
  raise "first receipt missing" unless current.installed_version == version && current.tab.source["version"] == version
  has_removal_step = true
  version = "2.0"
  approval = :cancel
  begin
    CloakToolsCask.run("upgrade", token, version, digest)
    raise "unexpected success"
  rescue => e
    raise unless e.message == "CLOAKTOOLS_AUTH_CANCELLED"
  end
  raise "old receipt lost" unless current.installed_version == "1.0" && current.tab.source["version"] == "1.0" && !(room/token/version).exist?
  approval = :ok
  CloakToolsCask.run("upgrade", token, version, digest)
  raise "upgrade receipt missing" unless current.installed_version == "2.0" && current.tab.source["version"] == "2.0"
  raise "stale staging files" if (room/token/"1.0").exist?
  has_removal_step = false
  version = "3.0"
  begin
    CloakToolsCask.run("upgrade", token, version, digest)
    raise "accepted an upgrade with extra removal steps"
  rescue => e
    raise unless e.message.include?("additional uninstall steps")
  end
  raise "old installation changed" unless current.installed_version == "2.0"
  raise "unexpected prompts" unless requests == 3
  puts "PASS isolated Homebrew install, cancelled upgrade preserved the old receipt, approved upgrade replaced it"
end

# Use the actual Homebrew container extractor for a ZIP and a read-only disk image.
Dir.mktmpdir("cloaktools-enclosed-package") do |dir|
  root = Pathname(dir).realpath
  input = root/"source"
  input.mkpath
  nested = input/"Vendor"
  nested.mkpath
  flat = nested/"Setup.pkg"
  raise "pkgbuild failed" unless system("/usr/bin/pkgbuild", "--nopayload", "--identifier", "org.example.cloaktools-fixture", "--version", "1", flat.to_s, out: File::NULL)
  zip = root/"Installer.zip"
  dmg = root/"Installer.dmg"
  raise "ZIP creation failed" unless system("/usr/bin/ditto", "-c", "-k", input.to_s, zip.to_s)
  raise "DMG creation failed" unless system("/usr/bin/hdiutil", "create", "-quiet", "-srcfolder", input.to_s, "-volname", "CloakToolsFixture", dmg.to_s)
  [zip, dmg].each do |archive|
    digest = Digest::SHA256.file(archive).hexdigest
    cask = Cask::Cask.new("enclosed-fixture", tap: CoreCaskTap.instance) do
      version "1"
      sha256 digest
      url "https://example.org/#{archive.basename}"
      pkg "Vendor/Setup.pkg"
    end
    BrewCaskSupport.from_verified_archive(cask, archive, digest) do |folder|
      inner = BrewCaskSupport.contained(folder, "Vendor/Setup.pkg")
      raise "Inner package mismatch" unless Digest::SHA256.file(inner).hexdigest == Digest::SHA256.file(flat).hexdigest
    end
    begin
      BrewCaskSupport.from_verified_archive(cask, archive, "0" * 64) { raise "unexpected extraction" }
      raise "accepted stale archive"
    rescue => error
      raise unless error.message == "The cask download changed."
    end
  end
  puts "PASS verified ZIP and disk image extraction and pinned inner package"
end
