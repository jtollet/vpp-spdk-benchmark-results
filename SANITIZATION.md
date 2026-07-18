# Sanitization record

This export was built from a strict allowlist rather than by publishing the
original private checkpoint archives.

Included from raw run directories:

- fio JSON;
- exact CPU before/after and calculated CPU files;
- the filtered kernel error file;
- newly generated public metadata containing no original host identity.

Explicitly excluded:

- original metadata with SSH destinations and hostnames;
- full kernel journals;
- NVMe subsystem dumps containing data-plane addresses, NQNs, and host UUIDs;
- deployed binaries and source snapshots;
- service logs;
- private startup files and unredacted SPDK JSON;
- all original Git history.

The final tree is scanned for IPv4/IPv6 addresses, MAC addresses, known private
hostnames, usernames, email addresses, PCI BDFs, UUIDs, serials, and private
home-directory paths before publication. `MANIFEST.sha256` is generated only
after that audit succeeds.

