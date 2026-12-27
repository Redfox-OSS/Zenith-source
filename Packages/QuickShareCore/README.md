# QuickShareCore

Google's Quick Share over Wi-Fi, for macOS: send files to an Android phone and receive them, with no app on the phone.

- `Sender`, `Receiver`, `Discovery`, `Advertiser` are the whole API. `fakephone` stands in for a phone in tests.
- Sending needs a QR code (`QRKey`): macOS can't send the Bluetooth signal that wakes phones. The phone scans it with its camera.
- A phone's offer has only names, sizes and kinds; its name is unknown until it scans.
- The protocol notes and `.proto` files come from [NearDrop](https://github.com/grishka/NearDrop) (public domain, see `UNLICENSE-NearDrop`).

`swift test` runs whole transfers over real sockets on this Mac.
