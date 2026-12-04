# Security

CloakTools handles local files and potentially sensitive URLs. This local build is an ad-hoc signed development preview, not a hardened/notarized distribution.

The host is outside App Sandbox; macOS permissions still apply. The Finder extension is sandboxed and holds no settings copy or file-operation engine. External action URLs are untrusted: validate their shape and show a confirmation before writing. Generated source is inert text and is never executed. Image input is content-validated and bounded; native decoders are not a substitute for validation. Output publication must never overwrite existing files or follow an existing destination symlink.

Routing must explicitly target a non-self app, preserve URLs, avoid network prefetch/history, and not infer accounts from app identity. Do not add shell interpolation of incoming URLs or template names. Never log real full URLs, tokens, recipients or message bodies. The routing probe is synthetic-test-only and is not shipped.

For a suspected vulnerability, prepare minimal reproduction steps with synthetic data and share them privately with the maintainer through an established private contact. No public security contact or advisory channel is configured in this local handoff. Do not post credentials or private documents to a public issue. A public disclosure route must be established before beta.

## Homebrew installer approval

For official casks containing a flat signed package, Homebrew runs as the current user with sudo disabled. CloakTools checks the pinned download hash. For a ZIP or disk image, a second extraction from a private copy establishes the digest of the declared enclosed installer. A protected copy must match that digest and pass macOS signature and Gatekeeper checks. An inherited nonempty `HOMEBREW_NO_SUDO` also disables the app’s administrator requests.

Receipt-based removal accepts literal non-Apple receipt identifiers recorded by the installed official cask. The system receipt database supplies the paths. Automatic removal is limited to self-contained apps in `/Applications` and JDKs in `/Library/Java/JavaVirtualMachines`. The worker checks overlapping receipts, bundle identity, contents and volume. Native authorization binds the operation to the reviewed receipt and bundle identities. The worker checks again after moving the old bundles to private storage. Replacement verifies the new signed package before that move and preserves receipts delivered by the replacement. If installation fails, it restores old bundles where possible and retains a recovery copy when a destination is occupied.

Graphical handoff opens an explicitly declared app or installer under its verified staging location or a supported system installation directory, subject to Gatekeeper. Homebrew keeps its own records. Vendor status comes from observed package receipts or registered bundle identities. Third-party administrator scripts and unverified GUI paths fall back to developer instructions.
