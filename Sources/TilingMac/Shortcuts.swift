import AppKit
import Carbon

enum Shortcut: UInt32, CaseIterable {
    // Raw values tag the menu items, so new cases go at the end.
    case next = 1, previous, promote, shrink, grow, rotate, swap, mirror, turn, moveUp, moveDown, cycleLayout

    var key: Int {
        switch self {
        case .next, .moveDown: return kVK_ANSI_J
        case .previous, .moveUp: return kVK_ANSI_K
        case .promote: return kVK_Return
        case .shrink: return kVK_ANSI_H
        case .grow: return kVK_ANSI_L
        case .rotate, .turn: return kVK_ANSI_R
        case .swap: return kVK_ANSI_S
        case .mirror: return kVK_ANSI_M
        case .cycleLayout: return kVK_ANSI_T
        }
    }

    var modifiers: Int {
        switch self {
        case .turn, .moveUp, .moveDown: return controlKey | cmdKey | shiftKey
        default: return controlKey | cmdKey
        }
    }

    /// The key as AppKit shows it in a menu, so the menu lists the full combination (e.g. ⌃⌘J).
    var menuKey: String {
        switch self {
        case .next, .moveDown: return "j"
        case .previous, .moveUp: return "k"
        case .promote: return "\r"
        case .shrink: return "h"
        case .grow: return "l"
        case .rotate, .turn: return "r"
        case .swap: return "s"
        case .mirror: return "m"
        case .cycleLayout: return "t"
        }
    }

    var menuModifiers: NSEvent.ModifierFlags {
        modifiers & shiftKey != 0 ? [.control, .command, .shift] : [.control, .command]
    }

    var label: String {
        switch self {
        case .next: return tr("Next window", "Nächstes Fenster")
        case .previous: return tr("Previous window", "Vorheriges Fenster")
        case .promote: return tr("Make focused window the main window", "Fokus zum Hauptfenster machen")
        case .shrink: return tr("Shrink main area", "Hauptbereich verkleinern")
        case .grow: return tr("Grow main area", "Hauptbereich vergrößern")
        case .rotate: return tr("Rotate windows, 2nd becomes main", "Fenster rotieren, 2. wird Hauptfenster")
        case .swap: return tr("Swap windows 1 and 2", "Fenster 1 und 2 tauschen")
        case .mirror: return tr("Mirror layout", "Layout spiegeln")
        case .turn: return tr("Turn layout · move main column in three columns", "Layout drehen · in drei Spalten Hauptspalte verschieben")
        case .moveUp: return tr("Move window forward", "Fenster eine Position nach vorn")
        case .moveDown: return tr("Move window back", "Fenster eine Position nach hinten")
        case .cycleLayout: return tr("Switch layout: stack, three columns, three columns with 2 below", "Layout wechseln: Stapel, drei Spalten, drei Spalten mit 2 unten")
        }
    }
}

enum WorkspaceCommand: Hashable {
    case move(Int)
    case activate(Int)

    static let numbers = [1, 2, 3, 4, 5, 6, 7, 8, 9, 0]
    static let keys = [
        kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
        kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0,
    ]
}

enum Command: Hashable {
    case layout(Shortcut)
    case workspace(WorkspaceCommand)
}

final class GlobalShortcuts {
    private static let signature: OSType = 0x54494C45 // TILE
    private var handler: EventHandlerRef?
    private var registrations: [EventHotKeyRef] = []
    private let action: (Command) -> Void
    private var commands: [UInt32: Command] = [:]
    private(set) var unavailable: Set<Command> = []

    init(action: @escaping (Command) -> Void) {
        self.action = action
        var bindings: [(command: Command, key: Int, modifiers: Int)] =
            Shortcut.allCases.map { (.layout($0), $0.key, $0.modifiers) }
        for (number, key) in zip(WorkspaceCommand.numbers, WorkspaceCommand.keys) {
            bindings.append((.workspace(.move(number)), key, cmdKey | optionKey))
            bindings.append((.workspace(.activate(number)), key, cmdKey))
        }

        let target = GetApplicationEventTarget()
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let result = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &id
            )
            let shortcuts = Unmanaged<GlobalShortcuts>.fromOpaque(context).takeUnretainedValue()
            guard result == noErr, id.signature == GlobalShortcuts.signature,
                  let command = shortcuts.commands[id.id] else { return OSStatus(eventNotHandledErr) }
            shortcuts.action(command)
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)

        guard status == noErr else {
            unavailable = Set(bindings.map(\.command))
            return
        }

        for (index, binding) in bindings.enumerated() {
            let id = EventHotKeyID(signature: Self.signature, id: UInt32(index + 1))
            var registration: EventHotKeyRef?
            let result = RegisterEventHotKey(UInt32(binding.key), UInt32(binding.modifiers), id, target, 0, &registration)
            if result == noErr, let registration {
                registrations.append(registration)
                commands[id.id] = binding.command
            } else {
                unavailable.insert(binding.command)
            }
        }
    }

    deinit {
        for registration in registrations {
            UnregisterEventHotKey(registration)
        }
        if let handler { RemoveEventHandler(handler) }
    }
}
