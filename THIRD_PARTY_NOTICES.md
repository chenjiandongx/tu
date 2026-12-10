# Third-party notices

tu's original code is licensed under the [MIT License](LICENSE). Third-party
components retain their own licenses.

## Zstandard

- Upstream: <https://github.com/facebook/zstd>
- Version: 1.5.7, pinned in `Package.swift` and `Package.resolved`.
- Integration: the official `libzstd` SwiftPM product, compiled from source and
  linked into tu to decode DSH session logs.
- License selected: BSD 3-Clause, reproduced in
  [Resources/Licenses/zstd.txt](Resources/Licenses/zstd.txt).

Application bundles include this notice, `LICENSE.txt`, and `Licenses/zstd.txt`
under `Contents/Resources`.
