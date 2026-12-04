# Exercise the shipped receipt worker in an ordinary user's temporary filesystem.
# Only the system receipt database, signature check and installer are substituted.
require "tmpdir"
require "fileutils"
require "open3"
require "digest"
require "json"
require "rbconfig"

raise "Run this fixture as an ordinary user." if Process.euid.zero?
Dir.mktmpdir("cloaktools-receipts-test") do |dir|
  dir = File.realpath(dir)
  apps = File.join(dir, "Applications")
  scratch = File.join(dir, "scratch")
  FileUtils.mkdir_p([apps, scratch])
  bundle = File.join(apps, "Example.app")
  create_bundle = lambda do
    FileUtils.mkdir_p(File.join(bundle, "Contents"))
    File.write(File.join(bundle, "Contents/Info.plist"), "1")
  end
  create_bundle.call
  js = File.read(File.expand_path("../../apps/macos/Packages/CloakToolsCore/Sources/CloakToolsCore/Resources/BrewReceiptOperation.js", __dir__))
  code = js.match(/const receiptProgram = String\.raw`(.*?)`;/m)[1]
  code = code.gsub("/Applications", apps).gsub("/private/var/tmp", scratch)
  code = code.sub('unless Process.euid.zero?', 'if Process.euid.zero?')
  transport = <<~'TEST'
    def command(*args)
      id = "org.example.fixture"
      other = "org.example.shared"
      if args.first == "/usr/sbin/pkgutil"
        info = "package-id: #{id}\nversion: 1\nvolume: /\nlocation: #{ENV.fetch('TEST_APPS')}\n"
        case args[1]
        when "--pkgs" then return ENV["TEST_SHARED"] ? "#{id}\n#{other}\n" : "#{id}\n"
        when "--pkg-info" then return info
        when "--regexp" then return ENV["TEST_SHARED"] ? info + info.sub(id, other) : info
        when "--files" then return "Example.app/Contents/Info.plist\n"
        when "--forget" then File.write(ENV.fetch("TEST_FORGET"), args.last); return ""
        when "--check-signature" then return ""
        when "--expand"
          Dir.mkdir(args.last)
          File.write(File.join(args.last, "PackageInfo"), '<pkg-info identifier="org.example.fixture"/>')
          return ""
        end
      elsif args.first == "/usr/bin/plutil"
        return "org.example.fixture"
      elsif args.first == "/usr/sbin/spctl"
        raise "Unsigned fixture" if ENV["TEST_UNSIGNED"]
        return ""
      elsif args.first == "/usr/sbin/installer"
        raise "Fixture installation failed" if ENV["TEST_FAIL"]
        dest = File.join(ENV.fetch("TEST_APPS"), "Example.app/Contents")
        FileUtils.mkdir_p(dest)
        File.write(File.join(dest, "Info.plist"), "2")
        return ""
      end
      raise "Unexpected system call #{args.inspect}"
    end
  TEST
  key = "mode, expected, source, checksum, *ids = ARGV"
  raise "Cannot find receipt worker entry point" unless code.include?(key)
  script = File.join(dir, "worker.rb")
  File.write(script, code.sub(key, transport + "\n" + key))
  pkg = File.join(dir, "Example.pkg")
  File.write(pkg, "fixture")
  digest = Digest::SHA256.file(pkg).hexdigest
  forgotten = File.join(dir, "forgotten")
  call = lambda do |mode, stamp, env = {}|
    Open3.capture2e({"TEST_APPS" => apps, "TEST_FORGET" => forgotten}.merge(env),
                    RbConfig.ruby, script, mode, stamp, pkg, digest, "org.example.fixture")
  end
  review = lambda do
    out, status = call.call("review", "")
    raise out unless status.success?
    JSON.parse(out).fetch("stamp")
  end
  stamp = review.call
  raise "accepted changed review" if call.call("remove", "changed").last.success?
  raise "accepted shared bundle" if call.call("review", "", {"TEST_SHARED" => "1"}).last.success?
  extra = File.join(bundle, "unreviewed")
  File.write(extra, "preserve")
  raise "accepted extra file" if call.call("review", "").last.success?
  File.unlink(extra)
  raise "accepted unsigned pkg" if call.call("replace", stamp, {"TEST_UNSIGNED" => "1"}).last.success?
  raise "accepted failed installer" if call.call("replace", stamp, {"TEST_FAIL" => "1"}).last.success?
  raise "lost previous version or receipt" unless File.read(File.join(bundle, "Contents/Info.plist")) == "1" && !File.exist?(forgotten)
  out, status = call.call("replace", review.call)
  raise out unless status.success?
  raise "new receipt was forgotten" if File.exist?(forgotten)
  raise "replacement missing" unless File.read(File.join(bundle, "Contents/Info.plist")) == "2"
  out, status = call.call("remove", review.call)
  raise out unless status.success?
  raise "removal did not match receipt" unless !File.exist?(bundle) && File.read(forgotten) == "org.example.fixture"
  puts "PASS receipt review, stale/shared/extra-file rejection, replacement rollback, successful replacement and removal"
end
