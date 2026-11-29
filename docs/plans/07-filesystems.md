# 07 Filesystems
**Scope:** FFS/UFS2, tmpfs, msdos/exfat, ext2, ISO9660, NFS, softdep, mount policy.
**Upstream:** OpenBSD ffs; NetBSD rump for userspace FS.
**Lessons:** FS image parsers are classic attack surface; kernel FS code receives hostile on-disk data.
**Decisions:** default mounts nosuid,nodev,noexec where applicable (/tmp,/home,/var); foreign/removable FS mounted only via userspace (rump) sandbox, never in-kernel; no auto-mount; NFS off by default; schg/immutable system files with securelevel.
**Tests:** FS image fuzzing (AFL/libFuzzer + rump harness); fsck robustness.
