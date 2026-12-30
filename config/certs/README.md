# Vendored CA intermediates

PEMs here are loaded (alongside the system default roots) into the cert
store used by `Nabu::ZipFetch.default_http` for real HTTP fetches. They are
**public intermediate certificates** vendored to close incomplete TLS chains
served by misconfigured upstreams — every one must still chain to a root the
default store already trusts, so nothing gains trust it didn't have. Never
put a self-signed or private CA here.

| File | Subject | Issuer (trusted root) | SHA-256 fingerprint | Why | Added |
|---|---|---|---|---|---|
| `incommon-rsa-server-ca-2.pem` | C=US, O=Internet2, CN=InCommon RSA Server CA 2 (expires 2032-11-15) | USERTrust RSA Certification Authority | `87:E0:1C:C4:DD:0C:9D:92:A3:DB:D4:90:92:FF:13:F9:CD:38:74:45:CD:C5:7E:5B:98:4E:1B:77:21:B5:B0:29` | oracc.museum.upenn.edu serves leaf-only chain; Ruby OpenSSL does no AIA chasing | 2026-07-09, fetched from the leaf's AIA URL `http://crt.sectigo.com/InCommonRSAServerCA2.crt` |
| `isrg-root-yr-by-x1.pem` | C=US, O=ISRG, CN=Root YR (cross-sign, expires 2032-09-02) | ISRG Root X1 (Internet Security Research Group) | `07:26:39:D0:B1:40:D5:BF:FA:E1:6A:D9:C3:F6:CC:60:86:04:06:21:F5:1E:E6:1A:6D:46:A8:91:5C:07:CF:76` | www.trismegistos.org serves leaf + Let's Encrypt YR2 only; YR2's issuer ISRG Root YR is not yet in the major trust stores, and upstream omits this cross-sign (the chain Let's Encrypt marks Default) | 2026-08-21, fetched from `https://letsencrypt.org/certs/gen-y/root-yr-by-x1.pem` (byte-identical to YR2's AIA URL `http://yr.i.lencr.org/`) |
| `globalsign-rsa-ov-ssl-ca-2018.pem` | C=BE, O=GlobalSign nv-sa, CN=GlobalSign RSA OV SSL CA 2018 (serial `01EE5F221DFC623BD4333A8557`, expires 2028-11-21) | GlobalSign Root CA - R3 | `B6:76:FF:A3:17:9E:88:12:09:3A:1B:5E:AF:EE:87:6A:E7:A6:AA:F2:31:07:8D:AD:1B:FB:21:CD:28:93:76:4A` | kabc.dongguk.edu serves its leaf (`CN=*.dongguk.edu`) only; the robots read failed with "unable to get local issuer certificate" | 2026-12-30, fetched from the leaf's AIA URL `http://secure.globalsign.com/cacert/gsrsaovsslca2018.crt` (DER, converted to PEM) |

To verify a vendored PEM:
`openssl x509 -in <file> -noout -subject -issuer -dates -fingerprint -sha256`

## Adding one

When a fetch dies with "unable to get local issuer certificate" and
`openssl s_client -connect <host>:443 -servername <host> -showcerts`
shows the server sending its leaf without the intermediate:

1. Read the leaf's AIA address:
   `openssl x509 -in leaf.pem -noout -ext authorityInfoAccess` (the
   "CA Issuers" URI, on the CA's own domain).
2. Fetch that certificate; if it is DER, convert it:
   `openssl x509 -inform DER -in ca.crt -out <name>.pem`.
3. Check it chains to a system root: `openssl verify <name>.pem` must say
   OK, and `openssl verify -untrusted <name>.pem leaf.pem` must too.
4. Add the PEM here and its row above (the suite checks the row's
   fingerprint), plus the served leaf under `test/fixtures/certs/` with a
   regression test in `ZipFetchExtraCertsTest`.

Why `X509::Store#add_file` is safe for these: OpenSSL ends a
verification path only at a self-signed certificate unless
`X509_V_FLAG_PARTIAL_CHAIN` is set (the library never sets it), so an
intermediate in the store is chain material, not a trust anchor; the
suite proves it by verifying each PEM against a store that holds the
vendored PEMs alone, which must fail. Peer verification stays
`VERIFY_PEER` everywhere (also suite-checked). The suite turns red 30
days before any vendored certificate's not-after date: replace it from
the CA's address in its row.
