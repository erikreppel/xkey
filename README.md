# XKey

XKey is a macOS 14+ app that turns buttons and scroll wheels on external USB or Bluetooth controllers into keyboard shortcuts. For example, you can turn a wheel to move the text cursor left or right, or hold a controller button to use **Fn** with your regular keyboard.

## Verified hardware

XKey has been tested with the [Ulanzi AU05 Vibe Key AI Voice Input Keypad (I018)](https://www.ulanzi.com/products/au05-vibe-key-ai-voice-input-keypad-i018) through its USB receiver. Turning the wheel moved the caret in a text field, and holding a mapped keypad button held Fn while a key was pressed on a separate keyboard.

## Install the release

On an Apple Silicon Mac running macOS 14 or later, download the app ZIP from [GitHub Releases](https://github.com/erikreppel/xkey/releases/latest). Unzip it, move `XKey.app` to Applications, and open it. Version 1.0 uses a local signing certificate and is distributed without Apple notarization. If macOS asks for confirmation on first launch, see [Apple’s guide to opening downloaded apps](https://support.apple.com/en-us/102445).

## Run from source

If you already have a build, double-click `build/XKey.app` in Finder or launch it from the project directory.

```sh
open build/XKey.app
```

To build from source, install the Xcode Command Line Tools (`xcode-select --install`) if needed. Run the following commands from the project directory.

```sh
./scripts/setup-signing.sh   # Once per development Mac
./build.sh
open build/XKey.app
```

The setup script creates the **XKey Local Development** signing identity in your login keychain. Choose **Allow** if Keychain asks whether `codesign` can use it. For later builds, reuse the same identity so macOS can recognize XKey’s privacy approvals. If you already have a signing certificate, you can skip the setup script and set `XKEY_SIGN_IDENTITY` to its name when running `./build.sh`.

## Create your first mapping

1. Connect your controller and select it in the XKey sidebar. A wireless controller connected through an AU05 USB receiver appears as **AU05**.
2. Use XKey’s permission buttons to enable **Input Monitoring** and **Accessibility** in **System Settings → Privacy & Security**. Input Monitoring lets XKey read the controller. Accessibility lets it send shortcuts to the active app.
3. Click **Add Mapping**. When **Listening** appears, press and release a controller button, click the wheel, or turn it one step. XKey displays the input it detected. If the 30-second listening period expires, click **Listen for button**.
4. Click **Record shortcut**, press the desired shortcut on your regular keyboard, give the mapping a name, and click **Save Mapping**. Each wheel direction can have its own mapping.
5. Try it in another app. For example, map **Wheel down** to **Left Arrow**, place the caret at the end of a line in TextEdit, and turn the wheel down one step. The caret should move left.

To map a button to **Fn**, click **Use Fn** in step 4 or tap Fn while recording. Hold the mapped button while pressing a key on your regular keyboard, then release the button to release Fn. Mapping a wheel step to Fn sends a single tap. To record a specific Fn chord, hold Fn while pressing the second key.

## How it works

XKey uses IOKit to read the controls each device exposes through the Human Interface Device (HID) protocol. Learning associates a physical press or wheel direction with its reported input, so a button that emits a key combination can also be mapped. When that input arrives again, XKey looks up the device’s enabled mapping and sends the shortcut to the frontmost app using macOS keyboard events.

**Use as a dedicated controller** is on by default. While mappings are active, XKey takes exclusive control of the device’s supported input interfaces. Unmapped controls on those interfaces are silent. Turn this setting off to keep the native actions alongside the assigned shortcuts.

Mappings are stored per device in local user preferences. Close the window to keep XKey running in the menu bar. Choose **Pause Mappings** to restore native input temporarily or **Quit XKey** to stop it.

## Troubleshooting

- **A mapping is saved but nothing happens.** Check that the mapping is enabled and **Pause mappings** is off. Click **Check permissions now** if the permission panel is visible. If you just granted access and XKey still reports it as unavailable, quit XKey from the menu bar and reopen it. XKey preserves an in-progress mapping draft across a relaunch.
- **Permissions stopped working after a rebuild.** If the old build used a different signing identity, remove its entry from the affected privacy pane and add the current `build/XKey.app` with **+**. **Show this XKey in Finder** locates the running copy.
- **A device or control is missing.** Run the command below to list the HID interfaces XKey detects. Devices without serial numbers may be identified by USB port, so try the port used when you created the mapping. Controls that emit identical signals share a mapping. Devices with proprietary protocols may need manufacturer configuration.

```sh
build/XKey.app/Contents/MacOS/XKey --list-devices
```

## Run the control tests

After building XKey, compile and run the control tests from the project directory.

```sh
swiftc -module-cache-path build/ModuleCache Sources/Controls.swift Tests/ControlTests.swift -o build/control-tests
build/control-tests
```
