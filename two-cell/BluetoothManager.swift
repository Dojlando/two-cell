//
//  BluetoothManager.swift
//  two-cell
//

import CoreBluetooth
import Foundation

private let savedPeripheralUUIDKey = "savedPeripheralUUID"

// BLE Battery Service UUID (Bluetooth SIG standard)
private let batteryServiceUUID = CBUUID(string: "180F")
// BLE Battery Level Characteristic UUID
private let batteryLevelCharacteristicUUID = CBUUID(string: "2A19")

// How often to poll the keyboard for updated battery levels (seconds)
private let batteryFetchInterval: TimeInterval = 60

enum ConnectionState {
    case bluetoothUnavailable
    case noKeyboardSelected
    case connecting
    case connected
    case disconnected
}

class BluetoothManager: NSObject, ObservableObject {
    // Published state consumed by AppDelegate
    @Published var availablePeripherals: [CBPeripheral] = []
    @Published var selectedPeripheral: CBPeripheral?
    @Published var leftBatteryPercent: Int = 0
    @Published var rightBatteryPercent: Int = 0
    @Published var connectionState: ConnectionState = .noKeyboardSelected

    private var centralManager: CBCentralManager!
    private var updateTimer: Timer?
    // Cached battery level characteristics so we can read directly without re-discovering services each poll
    private var batteryCharacteristics: [CBCharacteristic] = []

    // ZMK exposes two separate Battery Service instances (one per keyboard half),
    // each with a single Battery Level characteristic. The first discovered is left, the second is right.

    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: nil)
    }

    // MARK: - Public API

    /// Returns all BLE peripherals that are currently connected to macOS and expose the Battery Service.
    func refreshAvailablePeripherals() {
        availablePeripherals = centralManager.retrieveConnectedPeripherals(withServices: [batteryServiceUUID])
        // If we have a saved peripheral but no active selection, try to restore it
        if selectedPeripheral == nil {
            restorePersistedPeripheral()
        }
    }

    /// Select a peripheral and connect to it so we can read its battery levels.
    func selectPeripheral(_ peripheral: CBPeripheral) {
        deselectCurrentPeripheral()
        selectedPeripheral = peripheral
        selectedPeripheral?.delegate = self
        connectionState = .connecting
        centralManager.connect(peripheral, options: nil)
        // Persist the selection so it survives app restarts
        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: savedPeripheralUUIDKey)
    }

    /// Clear the persisted selection and disconnect.
    func forgetPeripheral() {
        UserDefaults.standard.removeObject(forKey: savedPeripheralUUIDKey)
        deselectCurrentPeripheral()
    }

    /// Kick off a battery level read from the currently connected peripheral.
    func refreshBatteryLevel() {
        guard let peripheral = selectedPeripheral, peripheral.state == .connected else { return }
        if batteryCharacteristics.isEmpty {
            // First read after connect — need to discover services once
            peripheral.discoverServices([batteryServiceUUID])
        } else {
            // Subsequent reads — use cached characteristics directly
            for characteristic in batteryCharacteristics {
                peripheral.readValue(for: characteristic)
            }
        }
    }

    // MARK: - Private helpers

    private func deselectCurrentPeripheral() {
        updateTimer?.invalidate()
        updateTimer = nil
        if let existing = selectedPeripheral {
            centralManager.cancelPeripheralConnection(existing)
        }
        selectedPeripheral = nil
        batteryCharacteristics = []
        leftBatteryPercent = 0
        rightBatteryPercent = 0
        connectionState = .noKeyboardSelected
    }

    private func startUpdateTimer() {
        updateTimer?.invalidate()
        updateTimer = Timer.scheduledTimer(withTimeInterval: batteryFetchInterval, repeats: true) { [weak self] _ in
            self?.timerFired()
        }
    }

    private func timerFired() {
        guard let peripheral = selectedPeripheral, peripheral.state == .connected else {
            return
        }
        refreshBatteryLevel()
    }
}

// MARK: - CBCentralManagerDelegate

extension BluetoothManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            connectionState = .noKeyboardSelected
            refreshAvailablePeripherals()
        } else {
            deselectCurrentPeripheral()
            connectionState = .bluetoothUnavailable
        }
    }

    private func restorePersistedPeripheral() {
        guard
            let savedUUIDString = UserDefaults.standard.string(forKey: savedPeripheralUUIDKey),
            let savedUUID = UUID(uuidString: savedUUIDString)
        else { return }

        // Fast path: peripheral is already connected at the OS level
        if let match = availablePeripherals.first(where: { $0.identifier == savedUUID }) {
            selectPeripheral(match)
            return
        }

        // Fallback: retrieve the known peripheral by UUID and queue a connection.
        // CoreBluetooth will automatically connect once the device becomes available.
        if let match = centralManager.retrievePeripherals(withIdentifiers: [savedUUID]).first {
            selectPeripheral(match)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectionState = .connected
        startUpdateTimer()
        refreshBatteryLevel()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        connectionState = .disconnected
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        connectionState = .disconnected
        updateTimer?.invalidate()
        updateTimer = nil
        batteryCharacteristics = []
        // Auto-reconnect
        centralManager.connect(peripheral, options: nil)
    }
}

// MARK: - CBPeripheralDelegate

extension BluetoothManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else { return }
        for service in peripheral.services ?? [] {
            if service.uuid == batteryServiceUUID {
                peripheral.discoverCharacteristics([batteryLevelCharacteristicUUID], for: service)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, service.uuid == batteryServiceUUID else { return }
        // Cache discovered characteristics so subsequent polls skip service discovery
        let newCharacteristics = (service.characteristics ?? []).filter { $0.uuid == batteryLevelCharacteristicUUID }
        batteryCharacteristics += newCharacteristics
        for characteristic in newCharacteristics {
            peripheral.readValue(for: characteristic)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil,
              characteristic.uuid == batteryLevelCharacteristicUUID,
              let data = characteristic.value,
              !data.isEmpty else { return }

        let batteryLevel = Int(data[0])
        // Identify left vs right by the characteristic's position in the cached array
        let isRight = batteryCharacteristics.count > 1 && characteristic === batteryCharacteristics[1]
        let halfName = isRight ? "right" : "left"
        print("Battery level for \(halfName) half of \"\(peripheral.name ?? "unknown")\": \(batteryLevel)%")

        if isRight {
            rightBatteryPercent = batteryLevel
        } else {
            leftBatteryPercent = batteryLevel
        }
    }
}
