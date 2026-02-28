//
//  AppDelegate.swift
//  two-cell
//

import AppKit
import Combine
import CoreBluetooth

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var bluetoothManager: BluetoothManager!
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        bluetoothManager = BluetoothManager()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "No keyboard"
        statusItem.button?.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)

        // Rebuild the menu whenever available peripherals or state changes
        Publishers.CombineLatest3(
            bluetoothManager.$availablePeripherals,
            bluetoothManager.$connectionState,
            bluetoothManager.$selectedPeripheral
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _, _, _ in
            self?.rebuildMenu()
        }
        .store(in: &cancellables)

        // Update the status bar text when battery levels change
        Publishers.CombineLatest4(
            bluetoothManager.$leftBatteryPercent,
            bluetoothManager.$rightBatteryPercent,
            bluetoothManager.$connectionState,
            bluetoothManager.$selectedPeripheral
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] left, right, state, peripheral in
            self?.updateStatusBarTitle(left: left, right: right, state: state, peripheral: peripheral)
        }
        .store(in: &cancellables)
    }

    // MARK: - Status bar title

    private func updateStatusBarTitle(left: Int, right: Int, state: ConnectionState, peripheral: CBPeripheral?) {
        guard let button = statusItem.button else { return }
        switch state {
        case .bluetoothUnavailable:
            button.title = "BT off"
        case .noKeyboardSelected:
            button.title = "No keyboard"
        case .connecting:
            button.title = "Connecting\u{2026}"
        case .disconnected:
            button.title = "Disconnected"
        case .connected:
            // Show left % and right % with a separator
            button.title = "\(left)%  \(right)%"
        }

        // Draw a subtle rounded border around the status bar button
        button.wantsLayer = true
        button.layer?.borderWidth = 0.8
        button.layer?.borderColor = NSColor.secondaryLabelColor.cgColor
        button.layer?.cornerRadius = 4
    }

    // MARK: - Menu construction

    private func rebuildMenu() {
        let menu = NSMenu()

        // ---- Section header ----
        let headerItem = NSMenuItem()
        let headerLabel = NSTextField(labelWithString: "Select Keyboard")
        headerLabel.font = .boldSystemFont(ofSize: 12)
        headerLabel.alignment = .center
        headerLabel.frame = NSRect(x: 0, y: 0, width: 220, height: 20)
        headerItem.view = headerLabel
        menu.addItem(headerItem)

        menu.addItem(.separator())

        // ---- Available peripherals ----
        let peripherals = bluetoothManager.availablePeripherals
        if peripherals.isEmpty {
            let emptyItem = NSMenuItem(title: "No BLE keyboards found", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            for peripheral in peripherals {
                let name = peripheral.name ?? peripheral.identifier.uuidString
                let item = NSMenuItem(title: name, action: #selector(peripheralMenuItemClicked(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = peripheral
                // Checkmark on the currently selected peripheral
                if peripheral.identifier == bluetoothManager.selectedPeripheral?.identifier {
                    item.state = .on
                }
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        // ---- Actions ----
        menu.addItem(withTitle: "Refresh Battery", action: #selector(refreshBatteryClicked), keyEquivalent: "r").target = self
        menu.addItem(withTitle: "Refresh Device List", action: #selector(refreshDeviceListClicked), keyEquivalent: "").target = self

        if bluetoothManager.selectedPeripheral != nil {
            menu.addItem(withTitle: "Forget Keyboard", action: #selector(forgetKeyboardClicked), keyEquivalent: "").target = self
        }

        menu.addItem(.separator())

        menu.addItem(withTitle: "Quit", action: #selector(quitClicked), keyEquivalent: "q").target = self

        statusItem.menu = menu
    }

    // MARK: - Menu actions

    @objc private func peripheralMenuItemClicked(_ sender: NSMenuItem) {
        guard let peripheral = sender.representedObject as? CBPeripheral else { return }
        bluetoothManager.selectPeripheral(peripheral)
        rebuildMenu()
    }

    @objc private func refreshBatteryClicked() {
        bluetoothManager.refreshBatteryLevel()
    }

    @objc private func refreshDeviceListClicked() {
        bluetoothManager.refreshAvailablePeripherals()
    }

    @objc private func forgetKeyboardClicked() {
        bluetoothManager.forgetPeripheral()
    }

    @objc private func quitClicked() {
        NSApp.terminate(nil)
    }
}
