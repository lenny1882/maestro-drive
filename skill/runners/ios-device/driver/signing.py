#!/usr/bin/env python3
"""Pick the identity and profile that sign the phone driver (BACKLOG item 163).

    signing.py pick <udid|-> <find-identity-output> <profile=decoded-plist>...

<find-identity-output> is a file holding `security find-identity -v -p
codesigning`. Each <profile=decoded-plist> pairs a .mobileprovision with the
plist `security cms -D` decoded from it. Runs on the Mac, from make.sh, and is
tested offline in run-tests.sh.

A profile qualifies when it is a wildcard (its application-identifier ends in
.*), a development profile (get-task-allow true), not expired, covers the phone
(ProvisionedDevices lists it, or ProvisionsAllDevices), and carries the
certificate of a valid identity in the keychain. The identity is named by its
SHA-1, which codesign accepts, so two identities with one name cannot be
confused. Of several, the profile expiring last wins.

Prints "<sha1>\\t<identity name>\\t<profile path>" and exits 0, or names what is
missing on stderr and exits 1.
"""
import datetime
import hashlib
import plistlib
import re
import sys


def identities(text):
    """sha1 -> name, for each valid identity `security find-identity -v` lists."""
    out = {}
    for line in text.splitlines():
        m = re.match(r'\s*\d+\)\s+([0-9A-Fa-f]{40})\s+"(.+)"\s*$', line)
        if m:
            out[m.group(1).upper()] = m.group(2)
    return out


def pick(udid, ids_text, pairs, now=None):
    now = now or datetime.datetime.now(datetime.timezone.utc)
    ids = identities(ids_text)
    if not ids:
        sys.stderr.write("signing: no valid code-signing identity in the keychain "
                         "(security find-identity -v -p codesigning lists none).\n"
                         "  Xcode > Settings > Accounts > Manage Certificates adds an Apple Development one.\n")
        return 1
    seen, best = [], None
    for pair in pairs:
        path, _, plist = pair.partition("=")
        try:
            p = plistlib.load(open(plist, "rb"))
        except Exception:
            continue
        ent = p.get("Entitlements", {})
        appid = ent.get("application-identifier", "")
        why = None
        exp = p.get("ExpirationDate")
        if exp is not None and exp.tzinfo is None:
            exp = exp.replace(tzinfo=datetime.timezone.utc)
        certs = {hashlib.sha1(c).hexdigest().upper() for c in p.get("DeveloperCertificates", [])}
        match = [h for h in certs if h in ids]
        if not appid.endswith(".*"):
            why = "not a wildcard (%s)" % appid
        elif not ent.get("get-task-allow"):
            why = "not a development profile"
        elif exp is not None and exp <= now:
            why = "expired %s" % exp.date()
        elif udid != "-" and not p.get("ProvisionsAllDevices") and udid not in p.get("ProvisionedDevices", []):
            why = "does not list %s" % udid
        elif not match:
            why = "no identity in the keychain holds its certificate"
        seen.append((p.get("Name", path), why))
        if why is None and (best is None or (exp or now) > best[0]):
            best = (exp or now, match[0], path)
    if best is None:
        sys.stderr.write("signing: no provisioning profile can sign the driver for %s.\n" % udid)
        if seen:
            for name, why in seen:
                sys.stderr.write("  %s: %s\n" % (name, why))
        else:
            sys.stderr.write("  none found in ~/Library/Developer/Xcode/UserData/Provisioning Profiles "
                             "or ~/Library/MobileDevice/Provisioning Profiles.\n")
        sys.stderr.write("  It needs a wildcard iOS App Development profile listing the phone "
                         "(physical-device.md section 1).\n")
        return 1
    print("%s\t%s\t%s" % (best[1], ids[best[1]], best[2]))
    return 0


def main(a):
    if len(a) >= 3 and a[0] == "pick":
        return pick(a[1], open(a[2]).read(), a[3:])
    sys.stderr.write(__doc__.split("\n\n")[1] + "\n")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
