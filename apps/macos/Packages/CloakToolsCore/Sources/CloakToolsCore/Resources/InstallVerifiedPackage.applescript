-- macOS owns the authorization dialog. The privileged command only accepts a
-- flat installer, verifies the protected copy, and invokes the system Installer.
on run argv
    if (count argv) is not 3 then error "Missing installer details."
    set packagePath to item 1 of argv
    set expectedDigest to item 2 of argv
    set packageLabel to item 3 of argv
    if packagePath does not start with "/" or packagePath does not end with ".pkg" then error "Invalid package path."
    if (length of expectedDigest) is not 64 then error "Invalid package checksum."
    repeat with digit in characters of expectedDigest
        if "0123456789abcdef" does not contain (contents of digit) then error "Invalid package checksum."
    end repeat
    if (length of packageLabel) > 240 or packageLabel contains linefeed or packageLabel contains return then error "Invalid package name."
    set installerBody to "set -eu
umask 077
pkg=$1
digest=$2
[ -f \"$pkg\" ] && [ ! -L \"$pkg\" ] || exit 1
dir=$(/usr/bin/mktemp -d /private/tmp/cloaktools-pkg.XXXXXXXX)
trap '/bin/rm -rf \"$dir\"' EXIT
/bin/cp -X \"$pkg\" \"$dir/installer.pkg\"
actual=$(/usr/bin/shasum -a 256 \"$dir/installer.pkg\")
[ \"${actual%% *}\" = \"$digest\" ] || { echo 'Installer checksum changed.' >&2; exit 1; }
/usr/sbin/pkgutil --check-signature \"$dir/installer.pkg\" >/dev/null
/usr/sbin/spctl --assess --type install \"$dir/installer.pkg\"
/usr/sbin/installer -pkg \"$dir/installer.pkg\" -target /"
    set cmd to "/usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin /bin/sh -c " & quoted form of installerBody & " sh " & quoted form of packagePath & " " & quoted form of expectedDigest
    try
        do shell script cmd with administrator privileges with prompt ("CloakTools wants to install " & packageLabel & " using the verified macOS installer.")
    on error errText number errNumber
        if errNumber is -128 then return "CLOAKTOOLS_CANCELLED"
        error errText number errNumber
    end try
end run
