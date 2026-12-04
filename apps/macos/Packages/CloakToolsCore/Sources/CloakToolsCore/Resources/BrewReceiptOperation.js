// JavaScript for Automation. Only the fixed receipt program below can gain elevation.
const receiptProgram = String.raw`
require "open3"
require "json"
require "digest"
require "tmpdir"
require "fileutils"
require "find"
require "rexml/document"

def command(*args)
  output, status = Open3.capture2e(*args)
  raise "Could not complete #{File.basename(args.first)}: #{output.strip[0, 300]}" unless status.success?
  output
end

def receipt_plan(ids)
  list = command("/usr/sbin/pkgutil", "--pkgs").lines.map(&:chomp)
  present = ids & list
  raise "The reviewed installer receipts could not be found." if present.empty?
  files = {}
  roots = []
  records = present.map do |id|
    info = command("/usr/sbin/pkgutil", "--pkg-info", id)
    volume = info[/^volume: (.*)$/, 1]
    base = info[/^location: (.*)$/, 1]
    raise "The receipt has an unsupported install location." unless volume == "/" && base
    entries = command("/usr/sbin/pkgutil", "--files", id)
    entries.each_line do |line|
      rel = line.chomp
      raise "Invalid receipt path." if rel.start_with?("/") || (base.split("/") + rel.split("/")).include?("..")
      path = File.expand_path(rel, File.expand_path(base, "/"))
      root = path[%r{\A(?:/Applications/[^/]+\.app|/Library/Java/JavaVirtualMachines/[^/]+\.jdk)(?=/|\z)}i]
      next if !root && ["/", "/Applications", "/Library", "/Library/Java", "/Library/Java/JavaVirtualMachines"].include?(path)
      raise "The receipt includes files outside a self-contained app or JDK." unless root
      roots << root unless roots.include?(root)
      parent = path
      loop do
        files[parent] = true
        break if parent == root
        parent = File.dirname(parent)
      end
    end
    [id, info, Digest::SHA256.hexdigest(entries)]
  end
  raise "The receipt has no supported application bundle." if roots.empty? || roots.length > 8
  # Some macOS installations return no owners for --file-info on the Data volume.
  # Check other registered receipts whose install location overlaps a selected bundle.
  catalog = command("/usr/sbin/pkgutil", "--regexp", "--pkg-info", ".*")
  other_records = catalog.split(/(?=^package-id: )/).reject(&:empty?)
  seen = []
  other_records.each do |info|
    id = info[/^package-id: (.*)$/, 1]
    seen << id
    next if present.include?(id) || info[/^volume: (.*)$/, 1] != "/"
    location = info[/^location: (.*)$/, 1]
    raise "Could not check for shared files." unless id && location
    base = File.expand_path(location, "/")
    next unless roots.any? { |r| r == base || base == "/" || r.start_with?(base + "/") || base.start_with?(r + "/") }
    entries = command("/usr/sbin/pkgutil", "--files", id)
    shared = entries.each_line.any? do |entry|
      path = File.expand_path(entry.chomp, base)
      roots.any? { |r| path == r || path.start_with?(r + "/") }
    end
    raise "Another installer receipt shares files in this bundle." if shared
  end
  raise "The receipt database changed. Review the package again." unless (list - seen).empty?
  roots.each do |root|
    raise "The installed bundle moved or changed." unless File.directory?(root) && File.realpath(root) == root
    plist = File.join(root, "Contents/Info.plist")
    identifier = command("/usr/bin/plutil", "-extract", "CFBundleIdentifier", "raw", "-o", "-", plist).strip
    raise "System bundles cannot be removed here." if identifier.empty? || identifier.downcase.start_with?("com.apple.")
    raise "The bundle identity file is outside the reviewed receipts." unless files.key?(plist)
    verify_contents(root, root, files)
  end
  identities = roots.sort.to_h { |p| [p, [File.lstat(p).dev, File.lstat(p).ino]] }
  stamp = Digest::SHA256.hexdigest(JSON.generate([records, identities]))
  [stamp, roots, present, identities, files]
end

def verify_contents(directory, original, files)
  Find.find(directory) do |path|
    next if path == directory
    recorded = original + path[directory.length..-1]
    raise "This bundle contains files outside the reviewed receipts." unless files.key?(recorded)
  end
end

mode, expected, source, checksum, *ids = ARGV
raise "Invalid receipt request." unless %w[review remove replace].include?(mode) && (1..16).cover?(ids.size) &&
  ids.all? { |id| id.match?(/\A[A-Za-z0-9][A-Za-z0-9-]*(?:\.[A-Za-z0-9_-]+)+\z/) && !id.downcase.start_with?("com.apple.") }
stamp, roots, present, identities, files = receipt_plan(ids)
if mode == "review"
  puts JSON.generate({ stamp: stamp, bundles: roots.map { |p| File.basename(p) } })
  exit
end
raise "Review this package again. Its installation changed." unless expected == stamp
raise "Administrator approval is required." unless Process.euid.zero?
scratch = Dir.mktmpdir("cloaktools-receipt-", "/private/var/tmp")
cleanup = true
begin
  pkg = File.join(scratch, "verified.pkg")
  new_ids = []
  if mode == "replace"
    raise "Invalid installer." unless source.start_with?("/") && File.file?(source) && !File.symlink?(source) && checksum.match?(/\A[0-9a-f]{64}\z/)
    FileUtils.copy_file(source, pkg)
    raise "Installer checksum changed." unless Digest::SHA256.file(pkg).hexdigest == checksum
    command("/usr/sbin/pkgutil", "--check-signature", pkg)
    command("/usr/sbin/spctl", "--assess", "--type", "install", pkg)
    expanded = File.join(scratch, "expanded")
    command("/usr/sbin/pkgutil", "--expand", pkg, expanded)
    new_ids = Dir.glob(File.join(expanded, "**", "PackageInfo")).map { |f| REXML::Document.new(File.read(f)).root.attributes["identifier"] }
    raise "Could not verify replacement receipts." if new_ids.compact.empty?
  end
  raise "The installation changed during review." unless receipt_plan(ids).first == expected
  moved = {}
  begin
    roots.each_with_index do |path, index|
      backup = File.join(scratch, "old-#{index}")
      File.rename(path, backup)
      moved[path] = backup
      st = File.lstat(backup)
      raise "The installed bundle changed." unless st.directory? && [st.dev, st.ino] == identities[path]
      verify_contents(backup, path, files)
    end
    command("/usr/sbin/installer", "-pkg", pkg, "-target", "/") if mode == "replace"
    (present - new_ids).each { |id| command("/usr/sbin/pkgutil", "--forget", id) }
  rescue => error
    cleanup = false
    moved.each do |path, backup|
      if !File.exist?(path) && !File.symlink?(path)
        File.rename(backup, path)
      else
        recovery = Dir.mktmpdir("cloaktools-recovery-", "/private/var/tmp")
        File.rename(backup, File.join(recovery, File.basename(path)))
        warn "The previous #{File.basename(path)} was retained in #{recovery}."
      end
    end
    cleanup = true
    raise error
  end
ensure
  if cleanup
    FileUtils.remove_entry_secure(scratch)
  else
    warn "Recovery files remain in #{scratch}."
  end
end
`;

function run(argv) {
    const [mode, label, stamp, source, digest, ...ids] = argv;
    if (!["review", "remove", "replace"].includes(mode) || !/^[A-Za-z0-9+@._,-]{1,200}$/.test(label)) throw Error("Invalid receipt operation.");
    const quote = s => "'" + s.replace(/'/g, "'\\''") + "'";
    const cmd = ["/usr/bin/env", "-i", "PATH=/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL=C", "/usr/bin/ruby", "--disable-gems", "-e", receiptProgram, "--", mode, stamp, source, digest, ...ids].map(quote).join(" ");
    const app = Application.currentApplication();
    app.includeStandardAdditions = true;
    try {
        return mode === "review" ? app.doShellScript(cmd) : app.doShellScript(cmd, {administratorPrivileges: true, withPrompt: "CloakTools wants to " + (mode === "replace" ? "replace " : "remove ") + label + " using its reviewed installer receipts."});
    } catch (error) {
        if (error.errorNumber === -128) return "CLOAKTOOLS_CANCELLED";
        throw error;
    }
}
