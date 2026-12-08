# Run only through Homebrew's unprivileged Ruby runtime.
require "cask/cask_loader"
require "cask/installer"
require "digest"
require "etc"
require "find"
require "json"
require "open3"

module BrewAdoption
  module_function

  def folders
    { "shared" => Pathname("/Applications"), "personal" => Pathname(Dir.home)/"Applications" }
  end

  # An installed variant may already manage the same path under a different token.
  def managed_apps
    Cask::Caskroom.casks.each_with_object({}) do |cask, apps|
      next unless cask.installed?
      cask.artifacts.grep(Cask::Artifact::App).each do |app|
        apps[app.target.to_s] = cask.token
      end
    end
  end

  def inventory
    managed = managed_apps
    { managed:, matches: candidates(managed) }
  end

  # Only inspect casks naming a local app. Homebrew resolves platform, language,
  # renamed targets and the effective appdir before we offer a match.
  def catalog
    if defined?(Homebrew::API::Internal) && Homebrew::API::Internal.respond_to?(:cask_hashes)
      Homebrew::API::Internal.cask_hashes
    else
      require "api/cask"
      Homebrew::API::Cask.all_casks
    end
  end

  def candidates(managed = managed_apps)
    apps = folders.transform_values do |dir|
      next [] unless dir.directory? && dir.realpath == dir
      dir.children.reject { |path| managed.key?(path.to_s) }.map { |path| path.basename.to_s }.grep(/\.app\z/)
    end
    matches = []
    catalog.each do |token, data|
      artifacts = data["raw_artifacts"] || data["artifacts"] || []
      artifacts.each do |entry|
        if entry.is_a?(Array)
          next unless entry.first == ":app"
          name = entry[2]&.fetch(":target", nil) || entry[1]&.first
        else
          next unless entry["app"]
          name = entry["target"] || entry["app"].first
        end
        next unless name.is_a?(String)
        apps.each do |scope, names|
          next unless names.include?(File.basename(name))
          begin
            cask = load_cask(token, scope)
            next if cask.installed?
            item = review(cask, scope)
            matches << item if item
          rescue Cask::CaskUnavailableError, Errno::ENOENT, Errno::EACCES
            next
          end
        end
      end
    end
    matches.uniq
  end

  def load_cask(token, scope)
    raise "Invalid app selection." unless token&.match?(/\A[a-z0-9][a-z0-9+@._-]*\z/)
    config = Cask::Config.new(explicit: { appdir: folders.fetch(scope) })
    cask = Cask::CaskLoader.load("homebrew/cask/#{token}", config:)
    raise "The selected cask changed." unless cask.tap&.name == "homebrew/cask" && cask.token == token
    cask
  end

  def identity(path)
    plist = path/"Contents/Info.plist"
    return unless path.directory? && path.realpath == path && plist.file? && plist.realpath == plist
    return if (path/"Contents/_MASReceipt/receipt").exist?
    result = SystemCommand.run("/usr/bin/plutil", args: ["-convert", "xml1", "-o", "-", plist])
    return unless result.success?
    info = result.plist
    return unless info["CFBundlePackageType"] == "APPL" && info["CFBundleIdentifier"].present?
    version = info["CFBundleShortVersionString"].to_s
    build = info["CFBundleVersion"].to_s
    return if version.empty? && build.empty?
    [info["CFBundleIdentifier"], version, build]
  end

  def review(cask, scope)
    apps = cask.artifacts.grep(Cask::Artifact::App)
    allowed = %i[app binary command_wrapper manpage bash_completion zsh_completion fish_completion uninstall zap]
    return unless apps.one? && cask.artifacts.all? { |a| allowed.include?(a.class.dsl_key) }
    return if cask.disabled? || cask.version.latest? || cask.depends_on.cask.any? || cask.depends_on.formula.any?
    target = apps.first.target
    return unless target.dirname == folders.fetch(scope) && target.extname == ".app"
    bundle = identity(target)
    return unless bundle
    signature = [target.to_s, target.stat.dev, target.stat.ino, bundle, cask.token, cask.version.to_s,
                 cask.url.to_s, cask.sha256.to_s, cask.artifacts_list]
    { filename: target.basename.to_s, scope:, token: cask.token, version: cask.version.to_s,
      installed: bundle[1].presence || bundle[2], summary: cask.desc.to_s,
      helpers: cask.artifacts.any? { |a| !%i[app uninstall zap].include?(a.class.dsl_key) },
      stamp: Digest::SHA256.hexdigest(JSON.generate(signature)) }
  end

  def verify(cask, scope, stamp)
    item = review(cask, scope)
    raise "The app or cask changed. Scan for apps again." unless item && item[:stamp] == stamp
    cask.artifacts.grep(Cask::Artifact::App).first
  end

  def verify_signer(app)
    # Some official casks use a rolling download without a pinned SHA-256.
    # Require both copies to satisfy the installed app's designated requirement.
    description, _, status = Open3.capture3("/usr/bin/codesign", "-dr", "-", app.target.to_s)
    requirement = description[/^designated => (.+)$/, 1]
    unless status.success? && requirement && [app.target, app.source].all? { |bundle|
      Open3.capture3("/usr/bin/codesign", "--verify", "--strict", "-R=#{requirement}", bundle.to_s).last.success?
    }
      raise "The developer signatures could not be matched."
    end
  end

  # Homebrew's App phase runs recursive chmod and chgrp even after adopting
  # an existing bundle. macOS can reject a redundant chgrp on a protected app.
  # Only use the underlying Moved adoption when both operations are no-ops.
  def permissions_match?(target)
    group = Cask::Caskroom.expected_caskroom_group
    gid = group.match?(/\A\d+\z/) ? group.to_i : Etc.getgrnam(group).gid
    Find.find(target.to_s, ignore_error: false) do |path|
      stat = File.lstat(path)
      return false unless stat.gid == gid
      next if stat.symlink? # chgrp -h checks the link, chmod -R skips it.
      return false unless stat.directory? || stat.file?
      return false unless (stat.mode & 0o022).zero?
      required = stat.directory? || (stat.mode & 0o111).positive? ? 0o555 : 0o444
      return false unless (stat.mode & required) == required
    end
    true
  rescue SystemCallError, ArgumentError
    false
  end

  def adopt(token, scope, stamp)
    cask = load_cask(token, scope)
    raise "Homebrew already manages this cask. Refresh Packages." if cask.installed?
    app = verify(cask, scope, stamp)
    raise "Homebrew already manages this app. Scan again." if managed_apps.key?(app.target.to_s)
    installer = Cask::Installer.new(cask, adopt: true, installed_on_request: true)
    unless installer.respond_to?(:save_caskfile, true) && installer.respond_to?(:install_artifacts, true) &&
           installer.respond_to?(:artifacts, true) && app.respond_to?(:adopted?)
      raise "Update Homebrew before adopting apps."
    end
    # Homebrew recreates artifacts after merging the installation config.
    # Specialize only this reviewed app, leaving the rest of the cask untouched.
    installer.define_singleton_method(:install_artifacts) do |**options|
      artifact = artifacts.grep(Cask::Artifact::App).fetch(0)
      artifact.define_singleton_method(:install_phase) do |**phase|
        raise "The app or cask changed. Scan for apps again." unless target == app.target
        normalized = BrewAdoption.permissions_match?(target)
        BrewAdoption.verify(cask, scope, stamp)
        if normalized && phase[:adopt] && !phase[:force]
          Cask::Artifact::Moved.instance_method(:install_phase).bind_call(self, **phase)
        else
          super(**phase)
        end
      end
      super(**options)
    end
    installer.define_singleton_method(:stage) do
      if cask.installed? || cask.staged_path.exist? || cask.staged_path.symlink?
        raise "Homebrew already has files for this cask. Refresh Packages and check its status."
      end
      super()
    end
    # Homebrew skips the version comparison on self-updating apps. Check the
    # actual staged bundle before Homebrew links anything or writes a receipt.
    installer.define_singleton_method(:save_caskfile) do |**options|
      app = BrewAdoption.verify(cask, scope, stamp)
      raise "Invalid staged app." unless app.source.realpath.ascend.include?(cask.staged_path.realpath)
      staged = BrewAdoption.identity(app.source)
      local = BrewAdoption.identity(app.target)
      raise "The downloaded app has a different bundle identifier." unless staged && local && staged.first == local.first
      unless staged == local
        raise "The app versions differ. Update the app from its developer, then scan again."
      end
      BrewAdoption.verify_signer(app) if cask.sha256 == :no_check
      super(**options)
    end
    installer.install
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    raise "Homebrew must run as the desktop user." if Process.euid.zero?
    case ARGV.shift
    when "list" then puts JSON.generate(BrewAdoption.inventory)
    when "adopt" then BrewAdoption.adopt(*ARGV)
    else raise "Unknown adoption request."
    end
  rescue StandardError => e
    warn e.message
    exit 1
  end
end
