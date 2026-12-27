# What the app and k-hole OS say to each other

The app (`ios/`, XcodeGen) is a native shell: it doesn't carry the phone app's pages. It loads them from the paired
computer's khole-web (`https://<computer>:<port>/`, the address in the pairing code Settings > Remote > Pair a phone
shows), so the screens are always the computer's current phone app.

The page sees `window.kholeNative`: `{version: 2, features, post(message), ask(message)}`. Only pages of the paired
computer's own origin (scheme, host and port) are heard, and only from the main frame; a page the phone app holds in a
frame (k-beam, Agents) speaks through `window.top.kholeNative`. The pages' half is in ka2ny/k-flow-os; with a k-hole
from before it, the app shows its pages and the extras stay quiet.

| the page posts | from | what the app does |
|---|---|---|
| `{type: "readings", needs, working, first, assistant, battery, storageFree, memory}` | Home, after `/app/widgets` | keeps them for the widgets; a number the computer didn't give is null |
| `{type: "kchain"}` | Settings and the floating menu | opens the k-chain setup |
| `{type: "pair"}` | Settings | pairs another computer; this one stays until the new one answers |
| `{type: "computer", url}` | opening another of your computers | goes to it with its one-use ticket and keeps it as the app's computer |
| `{type: "unpaired"}` | Remote's Unpair | forgets the computer |
| `{type: "haptic", style?}` | wherever the page would vibrate | `success`, `warning` or a light tap |
| `{type: "share-done", id}` | k-beam | drops the share: the computer has it, or you said no |

| the page asks | the app answers |
|---|---|
| `{type: "share"}` | the next share: `{id, fresh, files: [{name, type, size}]}`, or null. `fresh` is the one just made; any other was left from before, so k-beam asks first |
| `{type: "share-read", id, n, offset, length}` | that part of file `n` in base64, at most 4 MB; refused when it can't be read |

A share stays on the phone until `share-done`, for a day at most.

Setting up a k-chain needs nothing from the computer: it follows ka2ny/k-chain-os `k-moon/docs/phone-setup.md`.
