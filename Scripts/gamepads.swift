// Lists the pads Apple's GameController framework sees and logs each press, for emulators
// that read pads through it instead of SDL (Mesen). Scripts/pads.c is the SDL probe.
//
//   swift Scripts/gamepads.swift [seconds] [-b]
//
// Each line names the pad by its order in GCController.controllers() and the element by
// its GCExtendedGamepad property. -b sets shouldMonitorBackgroundEvents, so presses arrive
// while another app is active; without it they reach only the active app.
import AppKit
import GameController

let arguments = CommandLine.arguments.dropFirst()
let seconds = arguments.compactMap { Double($0) }.first ?? 15
let background = arguments.contains("-b")

_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)
GCController.shouldMonitorBackgroundEvents = background

func name(_ pad: GCExtendedGamepad, _ element: GCControllerElement) -> String? {
    let named: [(String, GCControllerElement?)] = [
        ("buttonA", pad.buttonA), ("buttonB", pad.buttonB), ("buttonX", pad.buttonX), ("buttonY", pad.buttonY),
        ("leftShoulder", pad.leftShoulder), ("rightShoulder", pad.rightShoulder),
        ("leftTrigger", pad.leftTrigger), ("rightTrigger", pad.rightTrigger),
        ("buttonMenu", pad.buttonMenu), ("buttonOptions", pad.buttonOptions), ("buttonHome", pad.buttonHome),
        ("leftThumbstickButton", pad.leftThumbstickButton), ("rightThumbstickButton", pad.rightThumbstickButton),
        ("dpad", pad.dpad), ("leftThumbstick", pad.leftThumbstick), ("rightThumbstick", pad.rightThumbstick),
    ]
    return named.first { $0.1 === element }?.0
}

func describe(_ element: GCControllerElement) -> String {
    if let button = element as? GCControllerButtonInput {
        return button.isPressed ? "down" : "up"
    }
    if let pad = element as? GCControllerDirectionPad {
        return String(format: "x %.2f y %.2f", pad.xAxis.value, pad.yAxis.value)
    }
    return ""
}

var watched: [GCController] = []

func watch(_ controller: GCController) {
    guard !watched.contains(where: { $0 === controller }), let pad = controller.extendedGamepad else { return }
    watched.append(controller)
    let index = watched.count - 1
    let haptics = controller.haptics == nil ? "no haptics" : "haptics"
    print("pad \(index): \(controller.vendorName ?? "?"), \(controller.productCategory), \(haptics)")
    pad.valueChangedHandler = { pad, element in
        guard let label = name(pad, element) else { return }
        let text = describe(element)
        if element is GCControllerDirectionPad, text == "x 0.00 y 0.00", label != "dpad" { return }
        print("pad \(index) \(label) \(text)")
    }
}

NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { note in
    if let controller = note.object as? GCController { watch(controller) }
}
GCController.controllers().forEach(watch)
print("Listening \(Int(seconds)) s\(background ? " with background events" : "")")
DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
NSApp.run()
