# LordMouse relay

Lets a phone control LordMouse on a Mac, from anywhere, without the Mac listening on the network.

- The Mac and the phone each open a WebSocket to `wss://lordmouse.com/relay/<room>`. The room name comes from the pairing code.
- The QR code holds the room, a room key and the Mac's public key, all after `#`. Browsers never send that part to any server.
- A phone says hello sealed with the room key, including its own public key, and the person approves it on the Mac. Both show the same four digits so the person can tell it's their phone.
- After that each phone has its own key, agreed between the phone and the Mac with P-256 ECDH and HKDF-SHA256, and every message is sealed with AES-256-GCM. The relay only ever sees sealed bytes it can't read, and someone who only has a photo of the QR code can't read anything or pretend to be the Mac.
- Messages carry a time and are refused if old or repeated, so they can't be replayed.
- The relay keeps no messages and no logs of them. It holds only the open connections.
- No website other than `https://lordmouse.com` may connect as a phone; the iPhone app connects directly. At most 5 phones at once, 64 KB a message.
- Every new phone must also be approved on the Mac, and anything risky still asks.

## Run it yourself

`npx wrangler deploy` from this folder, with `routes` in `wrangler.toml` changed to your domain, and `SITE` in `worker.js` to where your phone page is.
