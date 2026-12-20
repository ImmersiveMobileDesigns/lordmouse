# LordMouse relay

Lets a phone control LordMouse on a Mac, from anywhere, without the Mac listening on the network.

- The Mac and the phone each open a WebSocket to `wss://lordmouse.com/relay/<room>`. The room name comes from the pairing code.
- The QR code holds the room, a room key and the Mac's public key, all after `#`. Browsers never send that part to any server.
- A phone says hello sealed with the room key, including its own public key, and the person approves it on the Mac. Both show the same four digits so the person can tell it's their phone.
- After that each phone has its own key, agreed between the phone and the Mac with P-256 ECDH and HKDF-SHA256, and every message is sealed with AES-256-GCM. The relay only ever sees sealed bytes it can't read, and someone who only has a photo of the QR code can't read anything or pretend to be the Mac.
- Messages carry a time and are refused if old or repeated, so they can't be replayed. The Mac writes down the newest time from each phone, so that's also true after LordMouse restarts.
- Someone with a photo of the QR code can say hello as any phone, but that never affects which messages of a paired phone count.
- The Mac and its paired phones prove themselves to the relay, so a photo of the QR code isn't enough to take their place:
  - The Mac makes a pass from its private key. The room is named after the pass's SHA-256 hash. Connecting as the Mac takes the pass.
  - Each phone makes its own pass from the secret it shares with the Mac, separately from the key that seals messages. The Mac makes the same one and tells the relay its hash.
  - Up to 5 paired phones have places of their own. Everyone else, such as a new phone asking to pair, shares 5 others.
- Codes made by the first LordMouse 0.1.0 (build 8) have a random room name, so there the relay can't tell who the real Mac is. They work as they always did. **Make a New Code…** in LordMouse's Settings makes one of the new kind.
- The relay keeps no messages and no logs. It holds only the open connections and, while the Mac is connected, the hashes of its paired phones' passes. It writes nothing down.
- No website other than `https://lordmouse.com` may connect as a phone; the iPhone app connects directly. 64 KB a message.
- Every new phone must also be approved on the Mac, and anything risky still asks.

Someone with a photo of the code can still see whether the Mac is connected and when sealed messages pass, and can ask to be paired. The Mac then asks you.

## Test it

`npx wrangler dev --port 8787 --compatibility-date 2026-11-01` in this folder, and `node test.mjs` in another window. The older date is only for this, because the relay on your computer can be a little behind Cloudflare's. It needs Node 22 or newer and never touches lordmouse.com.

## Run it yourself

`npx wrangler deploy` from this folder, with `routes` in `wrangler.toml` changed to your domain, and `SITE` in `worker.js` to where your phone page is.
