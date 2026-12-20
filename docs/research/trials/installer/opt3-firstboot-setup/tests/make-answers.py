#!/usr/bin/env python3
# Installer trials, option 3: test keys and setup answer files.
#
#   python3 make-answers.py DIR
#
# Writes into DIR (made owner-only):
#   fido-approval.pub, fido-admin.pub   FIDO2 public keys (sk-ssh-ed25519) made
#       from random bytes in the OpenSSH wire format: valid public keys with no
#       token behind them, so nothing can sign or log in with them.
#   soft-approval, soft-approval.pub    an ed25519 software key (ssh-keygen),
#       the interim approval key of R10; its private half signs T4's test.
#   rsa-admin.pub                       an RSA key, which the setup must refuse.
#   other-signer, other-signer.pub      a key the guest does not know (T4).
#   t1.conf     two approval keys (FIDO2 and software, with an end date), one
#               administrator key, departures need approval.
#   t6.conf     t1.conf plus the test hook "test efi variable = yes".
#   t4-bad.conf t1.conf with the RSA key as an administrator key.
# Test keys only; nothing here is anyone's key.
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

import base64
import os
import struct
import subprocess
import sys


def string(b):
    return struct.pack(">I", len(b)) + b


def fido_ed25519(comment):
    blob = string(b"sk-ssh-ed25519@openssh.com") + string(os.urandom(32)) + string(b"ssh:")
    return f"sk-ssh-ed25519@openssh.com {base64.b64encode(blob).decode()} {comment}"


def keygen(path, kind, comment, bits=None):
    args = ["ssh-keygen", "-q", "-t", kind, "-N", "", "-C", comment, "-f", path]
    if bits:
        args[4:4] = ["-b", str(bits)]
    subprocess.run(args, check=True)
    with open(path + ".pub") as f:
        return f.read().strip()


def main():
    out = sys.argv[1]
    os.makedirs(out, mode=0o700, exist_ok=False)
    fido_a = fido_ed25519("test-fido-approval")
    fido_m = fido_ed25519("test-fido-admin")
    for name, line in (("fido-approval.pub", fido_a), ("fido-admin.pub", fido_m)):
        with open(os.path.join(out, name), "w") as f:
            f.write(line + "\n")
    soft = keygen(os.path.join(out, "soft-approval"), "ed25519", "test-soft-approval")
    rsa = keygen(os.path.join(out, "rsa-admin"), "rsa", "test-rsa-admin", 2048)
    keygen(os.path.join(out, "other-signer"), "ed25519", "test-other-signer")
    t1 = (f"# Installer trial, option 3, T1: test keys only\n"
          f"approval key = {fido_a}\n"
          f"approval key = {soft}\n"
          f"approval key end = 2027-03-03\n"
          f"admin key = {fido_m}\n"
          f"departures need approval = yes\n")
    files = {"t1.conf": t1,
             "t6.conf": t1 + "test efi variable = yes\n",
             "t4-bad.conf": t1.replace(f"admin key = {fido_m}", f"admin key = {rsa}")}
    for name, text in files.items():
        with open(os.path.join(out, name), "w") as f:
            f.write(text)
    for name in sorted(os.listdir(out)):
        print(os.path.join(out, name))


if __name__ == "__main__":
    main()
