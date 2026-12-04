require "tmpdir"
require "fileutils"
require "json"
require "digest"
require "open3"

module BrewCaskSupport
  module_function

  def old_cask(id)
    cask = Cask::CaskLoader.load(id)
    file = cask.installed_caskfile
    raise "The installed version changed. Refresh the package list." unless file
    old = Cask::CaskLoader.load_from_installed_caskfile(file, api_fallback: false)
    raise "Could not verify the installed cask." unless old && old.token == cask.token && old.tap&.name == cask.tap&.name
    old
  end

  def plan(old)
    removal = old.artifacts.select { |a| a.class.dsl_key == :uninstall }.map { |a| a.directives.reject { |_, value| value.nil? || value == [] || value == {} } }
    ids = removal.flat_map { |d| Array(d[:pkgutil]) }.map(&:to_s).uniq.sort
    eligible = old.tap&.name == "homebrew/cask" && removal.all? { |d| d.keys == [:pkgutil] } &&
               old.artifacts.all? { |a| [:pkg, :uninstall, :zap].include?(a.class.dsl_key) } &&
               ids.all? { |id| id.match?(/\A[A-Za-z0-9][A-Za-z0-9-]*(?:\.[A-Za-z0-9_-]+)+\z/) && !id.downcase.start_with?("com.apple.") }
    executable = removal.filter_map { |d| d[:script] }.first
    executable = executable.first if executable.is_a?(Array)
    uninstaller = graphical_uninstaller(executable.is_a?(Hash) ? executable[:executable] : executable)
    { version: old.version.to_s, uninstaller: old.tap&.name == "homebrew/cask" ? uninstaller : nil, needsRemoval: removal.any? { |d| (d.keys - [:quit, :signal]).any? }, receiptIDs: eligible ? ids : [] }
  end

  def receipts(mode, label, stamp, ids, source: "", digest: "")
    raise "This cask needs a vendor uninstaller." if ids.empty?
    script = File.join(__dir__, "BrewReceiptOperation.js")
    out, status = Open3.capture2e("/usr/bin/osascript", "-l", "JavaScript", script, mode, label, stamp, source, digest, *ids)
    raise "CLOAKTOOLS_AUTH_CANCELLED" if status.success? && out.strip == "CLOAKTOOLS_CANCELLED"
    raise out.strip unless status.success?
    out.strip
  end

  # Extract a second time from a private copy pinned to the reviewed archive.
  # This links the inner .pkg digest to that download before OS authorization.
  def from_verified_archive(cask, path, digest)
    Dir.mktmpdir("cloaktools-cask-") do |dir|
      scratch = Pathname(dir)
      archive = scratch/path.basename
      FileUtils.copy_file(path, archive)
      raise "The cask download changed." unless Digest::SHA256.file(archive).hexdigest == digest
      dest = scratch/"contents"
      dest.mkpath
      container = UnpackStrategy.detect(archive, merge_xattrs: true)
      Cask::Installer.new(cask).downloader.extract_primary_container(to: dest, container: container, verbose: false)
      yield dest.realpath
    end
  end

  def contained(root, relative)
    raise "Invalid cask artifact path." if relative.empty? || Pathname(relative).absolute? || relative.split("/").include?("..")
    path = (root/relative).realpath
    raise "The artifact is outside this cask." unless path.to_s.start_with?(root.realpath.to_s + "/")
    path
  end

  def graphical_path(value, manual: false)
    return unless value
    path = value.to_s
    return path if manual && path.match?(/\.(?:pkg|app)\z/i)
    path[%r{\A(.+\.app)/Contents/MacOS/[^/]+\z}i, 1]
  end

  def graphical_uninstaller(value)
    path = graphical_path(value)
    path if path && File.basename(path).match?(/uninstall|deinstall|remover/i)
  end

  def vendor(mode, id, expected_version, expected_path)
    removing = mode == "vendor-uninstall"
    cask = removing ? old_cask(id) : Cask::CaskLoader.load(id)
    raise "The vendor package changed. Review it again." unless cask.tap&.name == "homebrew/cask" && cask.version.to_s == expected_version
    candidates = cask.artifacts.filter_map do |a|
      if removing && a.class.dsl_key == :uninstall
        script = a.directives[:script]
        script = Array(script).first if script.is_a?(Array)
        graphical_uninstaller(script.is_a?(Hash) ? script[:executable] : script)
      elsif !removing && a.class.dsl_key == :installer
        graphical_path(a.path, manual: a.manual_install)
      end
    end
    raise "The vendor did not declare this graphical installer." unless candidates.include?(expected_path)
    launch = lambda do |file, wait: false|
      type = file.extname.downcase == ".pkg" ? "install" : "execute"
      raise "macOS could not verify this vendor installer." unless system("/usr/sbin/spctl", "--assess", "--type", type, file.to_s)
      args = type == "install" ? ["-a", "/System/Library/CoreServices/Installer.app"] : []
      raise "The vendor installer could not open." unless system("/usr/bin/open", *(wait ? ["-W"] : []), *args, "--", file.to_s)
    end
    if Pathname(expected_path).absolute?
      path = Pathname(expected_path)
      raise "Unsupported vendor app location." unless path.realpath == path && path.to_s.match?(%r{\A/(?:Applications|Library/Application Support)/})
      launch.call(path)
    elsif cask.staged_path.directory? && (cask.staged_path/expected_path).exist?
      launch.call(contained(cask.staged_path, expected_path))
    else
      raise "A verified vendor download is unavailable." if removing || !cask.sha256.to_s.match?(/\A[0-9a-f]{64}\z/)
      worker = Cask::Installer.new(cask, require_sha: true)
      from_verified_archive(cask, worker.download, cask.sha256.to_s) { |root| launch.call(contained(root, expected_path), wait: true) }
    end
  end
end
