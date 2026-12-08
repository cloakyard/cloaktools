# Run with HOMEBREW_NO_SUDO=1 brew ruby -- scripts/fixtures/brew-adoption.rb
require_relative "../../apps/macos/Packages/CloakToolsCore/Sources/CloakToolsCore/Resources/BrewAdoption"
require "tmpdir"
require "fileutils"

raise "Unexpected privilege" if Process.euid.zero? || !Homebrew::EnvConfig.no_sudo?

Dir.mktmpdir("cloaktools-adopt") do |temp|
  root = Pathname(temp).realpath
  room = root/"Caskroom"
  dir = root/"Applications"
  room.mkpath
  dir.mkpath
  token = "cloaktools-adopt-fixture"
  target = dir/"Example.app"
  (target/"Contents").mkpath
  plist = { CFBundleIdentifier: "org.example.match", CFBundleShortVersionString: "1.0",
            CFBundleVersion: "42", CFBundlePackageType: "APPL" }
  (target/"Contents/Info.plist").write(JSON.generate(plist))
  marker = target/"Contents/Existing"
  marker.write("Original app")
  inode = target.stat.ino
  Cask::Caskroom.define_singleton_method(:path) { room }
  BrewAdoption.define_singleton_method(:folders) { { "personal" => dir } }
  BrewAdoption.define_singleton_method(:catalog) { { token => { "raw_artifacts" => [[":app", ["Example.app"]]] } } }
  cask = nil
  Cask::CaskLoader.define_singleton_method(:load) do |name, config:, **|
    raise "Unexpected cask" unless name == "homebrew/cask/#{token}"
    cask = Cask::Cask.new(token, config:, source: "fixture", tap: CoreCaskTap.instance) do
      version "1.0"
      sha256 "a" * 64
      url "https://example.org/Example.zip"
      auto_updates true
      app "Example.app"
    end
  end
  staged = plist.dup
  Cask::Installer.define_method(:fetch) { |**| prelude }
  Cask::Installer.define_method(:extract_primary_container) do |to: @cask.staged_path|
    raise "Unexpected staging path" unless to.to_s.start_with?(room.to_s + "/")
    (to/"Example.app/Contents").mkpath
    (to/"Example.app/Contents/Info.plist").write(JSON.generate(staged))
  end
  Cask::Installer.define_method(:process_rename_operations) { |**| }
  def reject(reason)
    yield
    raise "Unexpected adoption"
  rescue => e
    raise unless e.message.include?(reason)
  end
  receipt = target/"Contents/_MASReceipt/receipt"
  receipt.dirname.mkpath
  receipt.write("App Store")
  raise "Offered an App Store app" unless BrewAdoption.candidates.empty?
  receipt.unlink
  original = root/"Original.app"
  target.rename(original)
  target.make_symlink(original)
  raise "Offered a symlink" unless BrewAdoption.candidates.empty?
  target.unlink
  original.rename(target)
  signed = Struct.new(:target, :source)
  calculator = Pathname("/System/Applications/Calculator.app")
  BrewAdoption.verify_signer(signed.new(calculator, calculator))
  reject("developer signatures") { BrewAdoption.verify_signer(signed.new(calculator, target)) }
  match = BrewAdoption.candidates.fetch(0)
  adopt = -> { BrewAdoption.adopt(token, "personal", match[:stamp]) }
  (target/"Contents/Info.plist").write(JSON.generate(plist.merge(CFBundleVersion: "99")))
  reject("changed") { adopt.call }
  (target/"Contents/Info.plist").write(JSON.generate(plist))
  cask.staged_path.mkpath
  reject("already has files") { adopt.call }
  cask.staged_path.rmdir
  staged[:CFBundleIdentifier] = "org.example.other"
  reject("different bundle identifier") { adopt.call }
  staged = plist.merge(CFBundleVersion: "43")
  reject("versions differ") { adopt.call }
  raise "Recorded rejected cask" if cask.installed?
  staged = plist.dup
  # Model an App Management denial after Homebrew has linked the existing app.
  blocked = true
  Cask::Artifact::App.prepend(Module.new do
    define_method(:install_phase) do |**kwargs|
      super(**kwargs)
      raise "chgrp: #{target}: Operation not permitted" if blocked
    end
  end)
  reject("Operation not permitted") { adopt.call }
  raise "Recorded denied adoption" if cask.installed?
  raise "Damaged original app" unless target.stat.ino == inode && marker.read == "Original app"
  blocked = false
  adopt.call
  raise "App replaced" unless target.stat.ino == inode && marker.read == "Original app"
  raise "Missing receipt" unless cask.installed_version == "1.0" && cask.tab.installed_on_request
  raise "Wrong appdir" unless (cask.staged_path/"Example.app").realpath == target
  reject("already manages") { adopt.call }
  puts "PASS: exclusions, signatures, review, identities, versions, denial and retry, Homebrew adoption, receipt and repeat protection"
end
