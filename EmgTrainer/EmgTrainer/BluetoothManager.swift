//
//  BluetoothManager.swift
//  EmgTrainer
//
//  Created by Deepak Kumar on 11/13/25.
//

import Foundation
import CoreBluetooth
import Combine

final class BluetoothManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = BluetoothManager()

    // Published properties for UI / ViewModel
    @Published var cbManagerIsInitialized: Bool = false
    @Published var discoveredPeripherals: [CBPeripheral] = []
    @Published var connectedPeripheral: CBPeripheral?
    @Published var emgLevel: Int?            // 0 - 1000
    @Published var batteryLevel: Int?        // 0 - 100
    @Published var deviceColorID: UInt8?

    private var centralManager: CBCentralManager!
    private var targetPeripheral: CBPeripheral?

    // Characteristic references
    private var emgCharacteristic: CBCharacteristic?
    private var colorCharacteristic: CBCharacteristic?
    private var batteryCharacteristic: CBCharacteristic?

    // UUIDs from specification
    private let automationServiceUUID = CBUUID(string: "1815") // Automation IO Service
    private let analogCharUUID = CBUUID(string: "2A58")        // Analog - EMG Level (UInt16) Read/Notify
    private let digitalCharUUID = CBUUID(string: "2A56")       // Digital - Device Color ID (UInt8) Read/Write
    private let batteryServiceUUID = CBUUID(string: "180F")   // Battery Service
    private let batteryCharUUID = CBUUID(string: "2A19")      // Battery Level (UInt8) Read

    override init() {
        super.init()
    }
    
    func initializeCentralManager() {
        print("Created CentralManager..")
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if self.centralManager == nil {
                print("Initializing CBCentralManager on main queue")
                // queue: nil -> callbacks on main runloop
                self.centralManager = CBCentralManager(delegate: self, queue: nil)
            } else {
                print("CBCentralManager already initialized")
            }
        }
    }

    // Start scanning for peripherals advertising the Automation IO service
    func startScanning() {
        guard centralManager.state == .poweredOn else {
            print("CentralManager off...")
            return
        }
        discoveredPeripherals.removeAll()
        // Allow duplicates to receive frequent advertisement updates if available
        print("Start scanning...")
        
        centralManager.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: NSNumber(value: true)])
    }

    func stopScanning() {
        centralManager.stopScan()
        print("Stop scanning...")
    }

    func connect(_ peripheral: CBPeripheral) {
        print("Connecting...")
        targetPeripheral = peripheral
        peripheral.delegate = self
        centralManager.connect(peripheral, options: nil)
    }

    func disconnect() {
        guard let p = targetPeripheral else { return }
        centralManager.cancelPeripheralConnection(p)
        print("Disconnecting...")
    }

    // Write Device Color ID (1 - 24) to the digital characteristic (8-bit unsigned)
    func writeDeviceColor(id: UInt8) {
        guard let char = colorCharacteristic, let peripheral = targetPeripheral else { return }
        let clamped = max(1, min(24, Int(id)))
        let data = Data([UInt8(clamped)])
        peripheral.writeValue(data, for: char, type: .withResponse)
    }

    // Convenience: read battery level on demand
    func readBatteryLevel() {
        guard let char = batteryCharacteristic, let peripheral = targetPeripheral else { return }
        peripheral.readValue(for: char)
    }

    // Helper parsers
    private func parseUInt16(from data: Data) -> UInt16? {
        guard data.count >= 2 else { return nil }
        return data.withUnsafeBytes { $0.load(as: UInt16.self) }.littleEndian
    }

    private func parseUInt8(from data: Data) -> UInt8? {
        guard data.count >= 1 else { return nil }
        return data.withUnsafeBytes { $0.load(as: UInt8.self) }
    }
    
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .unknown, .resetting, .unsupported, .unauthorized, .poweredOff:
            // Clear state
            discoveredPeripherals.removeAll()
            connectedPeripheral = nil
            emgLevel = nil
            batteryLevel = nil
            deviceColorID = nil
            cbManagerIsInitialized = false
            print("CentralManager not ready: \(central.state.rawValue)")
        case .poweredOn:
            self.cbManagerIsInitialized = true
            print("CentralManager ready: \(central.state.rawValue)")
            break
        @unknown default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        // Keep unique list
        if peripheral.name == "ANR Corp M40" && !discoveredPeripherals.contains(peripheral){
            discoveredPeripherals.append(peripheral)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectedPeripheral = peripheral
        targetPeripheral = peripheral
        peripheral.delegate = self
        // Discover Automation IO & Battery services
        peripheral.discoverServices([automationServiceUUID, batteryServiceUUID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        // Handle connection failure
        if targetPeripheral?.identifier == peripheral.identifier {
            targetPeripheral = nil
        }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if connectedPeripheral?.identifier == peripheral.identifier {
            connectedPeripheral = nil
            emgLevel = nil
            batteryLevel = nil
            deviceColorID = nil
            emgCharacteristic = nil
            colorCharacteristic = nil
            batteryCharacteristic = nil
            targetPeripheral = nil
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else { return }
        for service in peripheral.services ?? [] {
            if service.uuid == automationServiceUUID {
                // Discover analog and digital characteristics
                peripheral.discoverCharacteristics([analogCharUUID, digitalCharUUID], for: service)
            } else if service.uuid == batteryServiceUUID {
                peripheral.discoverCharacteristics([batteryCharUUID], for: service)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil else { return }
        for char in service.characteristics ?? [] {
            switch char.uuid {
            case analogCharUUID:
                emgCharacteristic = char
                // Enable notifications for EMG level (notify rate ~100ms from peripheral)
                if !char.properties.contains(.notify) {
                    // If peripheral does not support notify, try read periodically instead (app-level)
                } else {
                    peripheral.setNotifyValue(true, for: char)
                }
                // Also try an initial read if supported
                if char.properties.contains(.read) {
                    peripheral.readValue(for: char)
                }

            case digitalCharUUID:
                colorCharacteristic = char
                if char.properties.contains(.read) {
                    peripheral.readValue(for: char)
                }

            case batteryCharUUID:
                batteryCharacteristic = char
                if char.properties.contains(.read) {
                    peripheral.readValue(for: char)
                }

            default:
                break
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else { return }

        if characteristic.uuid == analogCharUUID {
            if let raw = parseUInt16(from: data) {
                // Range 0 - 1000 per spec. Clamp and publish.
                print(data)
                let clamped = min(1000, Int(raw))
                DispatchQueue.main.async {
                    self.emgLevel = clamped
                }
            }
        } else if characteristic.uuid == digitalCharUUID {
            if let raw = parseUInt8(from: data) {
                DispatchQueue.main.async {
                    self.deviceColorID = raw
                }
            }
        } else if characteristic.uuid == batteryCharUUID {
            if let raw = parseUInt8(from: data) {
                let clamped = min(100, Int(raw))
                DispatchQueue.main.async {
                    self.batteryLevel = clamped
                }
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        // Optionally handle write confirmations
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        // Handle notify state changes
        if let err = error {
            // handle error
            _ = err
        }
    }
}

