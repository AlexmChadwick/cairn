# Import from OpenUsage fixture

Fake OpenUsage data for trying Import from OpenUsage in the development build
(`com.alexmchadwick.cairn.dev`). Every value is a placeholder, not a real key or token. Production
release builds compile no fixture support, and `script/verify_no_demo.sh` checks for it.

```sh
./script/build_and_run.sh build
open -n dist/Cairn.app --args --openusage-fixture "$PWD/script/fixtures/openusage-import"
```

To see the first-launch prompt again, clear the dev build's answer first:

```sh
defaults delete com.alexmchadwick.cairn.dev cairn.openUsageImport.dismissed
defaults delete com.alexmchadwick.cairn.dev cairn.openUsageImport.completed
```

What it holds: an OpenRouter key, a Kagi token, an account with no saved sign-in, an entry from a
provider this build doesn't know, a 0.7.x Z.ai key file, and a few settings. A copied proxy config
would land in `cairn-home/` here, never in your home folder. The imported accounts send their
placeholder keys to the real provider, so they show a sign-in error on the dashboard; remove them
from Accounts when you're done.
