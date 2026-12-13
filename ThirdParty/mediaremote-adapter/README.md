# mediaremote-adapter (vendored)

Source: https://github.com/ungive/mediaremote-adapter, tag v0.9.1, commit ca788dc4375c50433e64c7891a8002eda2018a3d. BSD 3-Clause (LICENSE).
Unmodified, without the test client (only its header, which the adapter includes). `scripts/build-app.sh` compiles `src/` into `MediaRemoteAdapter.framework` and
bundles it with `bin/mediaremote-adapter.pl`; CamNotch runs the script through `/usr/bin/perl`, which is entitled to
use MediaRemote since macOS 15.4. Update by replacing these files from a newer tag and re-running the media QA.
