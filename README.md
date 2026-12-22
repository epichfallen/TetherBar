# TetherBar

Android USB tethering on a Mac, without the terminal. Plug the phone in, turn on USB tethering, and the Mac goes online through it.

macOS has no driver for RNDIS, the USB tethering protocol many Android phones use. [TetherKit](https://github.com/XiaoMiku01/TetherKit) provides one in user space, but you start it by hand and ask for an IP address yourself. TetherBar runs it for you from a small background service, with a menu bar icon that shows the state.

- **Phone appears:** starts the driver, and the Mac uses the phone for internet. Wi-Fi stays on.
- **Phone leaves:** the Mac goes back to Wi-Fi.
- **Phone is connected but has no internet:** Wi-Fi gets priority until the phone is back online.

While a phone is connected, it shows up in System Settings > Network as **Android USB**, like any other connection.

Connecting automatically can be switched off in the menu. The menu is in Turkish.

If your Wi-Fi has IPv6 and your phone's connection does not, IPv6 traffic can still go over Wi-Fi while the phone is connected. Turn Wi-Fi off if you need everything to go through the phone.

## Install

There is no ready-made download; you build it on your own Mac. You need macOS 13.3 or later, Xcode or its command line tools, and Homebrew.

```bash
brew install cmake libusb
git clone https://github.com/epichfallen/TetherBar.git
cd TetherBar
./build.sh
cp -R build/TetherBar.app /Applications/
open /Applications/TetherBar.app
```

Choose **Kur** (Install) and enter your Mac password in the macOS dialog. To remove it, choose **Servisi kaldır…** in the menu, then delete the app.

Android turns USB tethering off whenever the cable is unplugged, so you have to turn it on again each time.

## What it installs

The service runs as root, because creating a network interface needs it.

| Path | What it is |
|---|---|
| `/Library/LaunchDaemons/com.local.tetherbar.plist` | starts the service |
| `/Library/Application Support/TetherBar/` | service script, driver, libusb, settings |
| "Android USB" in System Settings > Network | a network service for the `feth0` interface, placed first in the service order. Your previous network settings are first copied to `ag-ayarlari-yedek.plist` in the folder above |
| `/var/log/tetherbar.log`, `/var/log/tetherbar-surucu.log` | service and driver logs |

It pings 1.1.1.1 (and 8.8.8.8 if that fails) through the phone to check the connection. It sends nothing else.

## The driver patch

TetherKit 0.1.5 keeps one CPU core busy the whole time a phone is connected: its `rx-inject` thread polls an empty queue. [The patch](patches/rx-inject-sleep-when-idle.patch) lets that thread sleep until a frame arrives. On one M4 MacBook Air, CPU use went from about 98% to 0.2% when idle and about 8% while downloading at 20 Mbps, with the same speed and ping.

## Tested with

One setup so far: a Samsung Galaxy phone and an M4 MacBook Air on macOS 26.4. Other phones that use RNDIS should work but have not been tried.

## License

MIT. TetherKit is MIT licensed by its contributors. libusb, copied from your Homebrew into the app you build, is LGPL 2.1.
