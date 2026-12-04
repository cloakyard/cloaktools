# Runs as the desktop user, inside the installed Homebrew Ruby runtime.
# Homebrew owns download verification, staging and receipts.
require "cask/cask_loader"
require "cask/installer"
require "digest"
require "open3"
require_relative "BrewCaskSupport"

class VerifiedPackageCommand < SystemCommand
  class << self
    attr_accessor :package_path, :digest, :label, :replacement

    def run!(executable, **options)
      return super unless options[:sudo] || options[:sudo_as_root]

      args = options.fetch(:args).map(&:to_s)
      unless executable.to_s == "/usr/sbin/installer" && args == ["-pkg", package_path, "-target", "/"]
        raise "This cask requires an administrator action outside the supported installer."
      end
      unless File.file?(package_path) && !File.symlink?(package_path) && Digest::SHA256.file(package_path).hexdigest == digest
        raise "The staged installer does not match the reviewed Homebrew download."
      end
      unless system("/usr/sbin/spctl", "--assess", "--type", "install", package_path) &&
             system("/usr/sbin/pkgutil", "--check-signature", package_path, out: File::NULL)
        raise "macOS could not verify the installer signature."
      end
      if replacement
        stamp, ids = replacement
        BrewCaskSupport.receipts("replace", label.split.first, stamp, ids, source: package_path, digest: digest)
        return
      end
      script = File.join(__dir__, "InstallVerifiedPackage.applescript")
      output, status = Open3.capture2e("/usr/bin/osascript", script, package_path, digest, label)
      raise "CLOAKTOOLS_AUTH_CANCELLED" if status.success? && output.strip == "CLOAKTOOLS_CANCELLED"
      raise "macOS Installer could not finish: #{output.strip}" unless status.success?
    end

    def run(executable, **options)
      raise "Unsupported administrator action." if options[:sudo] || options[:sudo_as_root]
      super
    end
  end
end

module CloakToolsCask
  module_function

  def installer_artifact(cask)
    artifacts = cask.artifacts.select { |a| a.respond_to?(:install_phase) }
    unless artifacts.one? && artifacts.first.is_a?(Cask::Artifact::Pkg) &&
           artifacts.first.stanza_options.empty? && cask.artifacts.all? { |a| [:pkg, :uninstall, :zap].include?(a.class.dsl_key) }
      raise "This cask needs installation steps outside the supported macOS installer."
    end
    artifacts.first
  end

  def run(mode, token, version = nil, digest = nil, stamp = nil, expected_old = nil)
    raise "Homebrew must run as the desktop user." if Process.uid.zero? || Process.euid.zero?
    if ["plan", "review", "remove", "vendor-install", "vendor-uninstall"].include?(mode)
      raise "Invalid package name." unless token&.match?(%r{\A(?:[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/)?[A-Za-z0-9][A-Za-z0-9+@._-]*\z})
      return BrewCaskSupport.vendor(mode, token, version, digest) if mode.start_with?("vendor-")
      old = BrewCaskSupport.old_cask(token)
      plan = BrewCaskSupport.plan(old)
      return puts(JSON.generate(plan)) if mode == "plan"
      raise "The installed version changed. Review it again." unless old.version.to_s == version
      return puts(BrewCaskSupport.receipts(mode, old.token, digest || "", plan[:receiptIDs]))
    end
    unless ["install", "upgrade", "replace", "inspect"].include?(mode) && token&.match?(/\A[a-z0-9][a-z0-9+@._-]*\z/) &&
           version&.match?(/\A[A-Za-z0-9][A-Za-z0-9+._,:@-]{0,99}\z/) &&
           digest&.match?(/\A[0-9a-f]{64}\z/)
      raise "Invalid installer request."
    end
    cask = Cask::CaskLoader.load("homebrew/cask/#{token}")
    upgrade = ["upgrade", "replace"].include?(mode)
    VerifiedPackageCommand.replacement = nil
    raise "The installed state changed. Refresh Homebrew first." unless mode == "inspect" || cask.installed? == upgrade
    requested = true
    if upgrade
      raise "This cask is pinned." if cask.pinned?
      old = Cask::CaskLoader.load_from_installed_caskfile(cask.installed_caskfile, api_fallback: false)
      raise "Could not verify the installed cask." unless old && old.token == token && old.tap&.name == "homebrew/cask"
      plan = BrewCaskSupport.plan(old)
      if mode == "replace"
        raise "The removal plan changed. Review it again." unless expected_old == old.version.to_s && !plan[:receiptIDs].empty? && stamp&.match?(/\A[0-9a-f]{64}\z/)
        VerifiedPackageCommand.replacement = [stamp, plan[:receiptIDs]]
      elsif plan[:needsRemoval] || old.artifacts.any? { |a| ![:pkg, :zap, :uninstall].include?(a.class.dsl_key) }
        raise "This cask needs additional uninstall steps before it can be updated."
      end
      return if old.version.to_s == version
      if old.staged_path == cask.staged_path || old.metadata_versioned_path == cask.metadata_versioned_path
        raise "This upgrade needs to replace the current version before approval."
      end
      cask.config = cask.default_config.merge(old.config)
      old_tab = old.tab
      requested = old_tab.tabfile.nil? || old_tab.installed_on_request == true
    end
    unless cask.tap&.name == "homebrew/cask" && cask.token == token && cask.version.to_s == version &&
           cask.sha256.to_s == digest && cask.url.to_s.match?(%r{\Ahttps://[^?#]+\.(?:pkg|dmg|zip)(?:[?#].*)?\z}i)
      raise "The cask changed. Refresh Homebrew and review the package again."
    end
    if Array(cask.depends_on&.formula).any? || Array(cask.depends_on&.cask).any?
      raise "This installer needs other Homebrew packages."
    end
    artifact = installer_artifact(cask)
    VerifiedPackageCommand.package_path = artifact.path.to_s
    VerifiedPackageCommand.digest = digest
    VerifiedPackageCommand.label = "#{token} #{version}"
    # Only this artifact has an alternative to sudo. Its actual install_phase
    # still requires the verified, macOS-authorized Installer command above.
    artifact.define_singleton_method(:requires_sudo?) { false }
    return if mode == "inspect"

    # These flat packages install over the old payload. Keep its staged files
    # and receipt through approval. Homebrew cleans only the new version if the
    # user cancels. Retire the old version after the new receipt is written.
    worker = Cask::Installer.new(cask, command: VerifiedPackageCommand, require_sha: true,
                                 installed_on_request: requested, upgrade: upgrade)
    unless cask.url.to_s.match?(%r{\.pkg(?:[?#].*)?\z}i)
      rel = artifact.path.relative_path_from(cask.staged_path).to_s
      worker.prelude
      BrewCaskSupport.from_verified_archive(cask, worker.download, digest) do |root|
        inner = BrewCaskSupport.contained(root, rel)
        raise "The enclosed installer is not a flat package." unless inner.file? && inner.extname.downcase == ".pkg"
        VerifiedPackageCommand.digest = Digest::SHA256.file(inner).hexdigest
      end
    end
    worker.install
    Cask::Installer.new(old, command: VerifiedPackageCommand, upgrade: true).purge_versioned_files if upgrade
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    CloakToolsCask.run(*ARGV)
  rescue StandardError => error
    exit 125 if error.message == "CLOAKTOOLS_AUTH_CANCELLED"
    warn error.message
    exit 1
  end
end
