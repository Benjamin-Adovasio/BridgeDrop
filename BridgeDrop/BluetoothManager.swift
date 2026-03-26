//
//  BluetoothManager.swift
//  BridgeDrop
//
//  Created by Codex on 3/25/26.
//

import Combine
import CoreBluetooth
import Foundation

final class BluetoothManager: NSObject, ObservableObject {
    @Published private(set) var discoveredDevices: [DeviceModel] = []
    @Published private(set) var pairedDevices: [DeviceModel] = []
    @Published private(set) var bluetoothStateDescription = "Starting Bluetooth..."
    @Published private(set) var isPairing = false

    let localDeviceName: String

    private let serviceUUID = CBUUID(string: "C3A631AA-E7B9-4A7B-A867-87C3C966E7B3")
    private let characteristicUUID = CBUUID(string: "E4B5D7B2-3E85-4C2B-9F66-822147BFA801")
    private let localDeviceID = UUID()
    private let networkEndpointProvider: () -> (String, Int)

    private lazy var centralManager = CBCentralManager(delegate: self, queue: nil)
    private lazy var peripheralManager = CBPeripheralManager(delegate: self, queue: nil)
    private var mutableCharacteristic: CBMutableCharacteristic?
    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
    private var characteristicByPeripheralID: [UUID: CBCharacteristic] = [:]

    init(
        deviceNameProvider: () -> String,
        networkEndpointProvider: @escaping () -> (String, Int)
    ) {
        self.localDeviceName = deviceNameProvider()
        self.networkEndpointProvider = networkEndpointProvider
        super.init()
        _ = centralManager
        _ = peripheralManager
    }

    func togglePairing() {
        isPairing.toggle()

        if isPairing {
            startDiscoveryIfPossible()
            startAdvertisingIfPossible()
        } else {
            centralManager.stopScan()
            peripheralManager.stopAdvertising()
        }
    }

    private func startDiscoveryIfPossible() {
        guard centralManager.state == .poweredOn else {
            return
        }

        centralManager.scanForPeripherals(
            withServices: [serviceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    private func startAdvertisingIfPossible() {
        guard peripheralManager.state == .poweredOn else {
            return
        }

        updateCharacteristicValue()

        peripheralManager.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [serviceUUID],
            CBAdvertisementDataLocalNameKey: localDeviceName
        ])
    }

    private func updateCharacteristicValue() {
        let characteristic = mutableCharacteristic ?? CBMutableCharacteristic(
            type: characteristicUUID,
            properties: [.read, .write, .notify],
            value: nil,
            permissions: [.readable, .writeable]
        )

        mutableCharacteristic = characteristic

        if peripheralManager.services?.isEmpty != false {
            let service = CBMutableService(type: serviceUUID, primary: true)
            service.characteristics = [characteristic]
            peripheralManager.add(service)
        }

        characteristic.value = try? JSONEncoder().encode(currentLocalDevice())

        if let value = characteristic.value {
            peripheralManager.updateValue(
                value,
                for: characteristic,
                onSubscribedCentrals: nil
            )
        }
    }

    private func currentLocalDevice() -> DeviceModel {
        let endpoint = networkEndpointProvider()
        return DeviceModel(
            id: localDeviceID,
            name: localDeviceName,
            ipAddress: endpoint.0,
            port: endpoint.1,
            lastSeen: Date()
        )
    }

    private func mergeDevice(_ device: DeviceModel, into collection: inout [DeviceModel]) {
        guard device.id != localDeviceID else {
            return
        }

        if let existingIndex = collection.firstIndex(where: { $0.id == device.id }) {
            collection[existingIndex] = device
        } else {
            collection.append(device)
        }

        collection.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func recordDevice(_ device: DeviceModel, pairImmediately: Bool) {
        var refreshedDevice = device
        refreshedDevice.lastSeen = Date()
        mergeDevice(refreshedDevice, into: &discoveredDevices)

        if pairImmediately {
            mergeDevice(refreshedDevice, into: &pairedDevices)
        }
    }

    private func decodeAndRecordDevice(from data: Data) {
        guard let device = try? JSONDecoder().decode(DeviceModel.self, from: data) else {
            return
        }
        recordDevice(device, pairImmediately: true)
    }
}

extension BluetoothManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        bluetoothStateDescription = switch central.state {
        case .poweredOn: "Bluetooth On"
        case .poweredOff: "Bluetooth Off"
        case .unauthorized: "Bluetooth Unauthorized"
        case .unsupported: "Bluetooth Unsupported"
        case .resetting: "Bluetooth Resetting"
        case .unknown: "Bluetooth Unknown"
        @unknown default: "Bluetooth Unavailable"
        }

        if central.state == .poweredOn, isPairing {
            startDiscoveryIfPossible()
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        discoveredPeripherals[peripheral.identifier] = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([serviceUUID])
    }
}

extension BluetoothManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else {
            return
        }

        peripheral.services?.forEach { service in
            peripheral.discoverCharacteristics([characteristicUUID], for: service)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        guard error == nil else {
            return
        }

        for characteristic in service.characteristics ?? [] where characteristic.uuid == characteristicUUID {
            characteristicByPeripheralID[peripheral.identifier] = characteristic
            peripheral.readValue(for: characteristic)

            if let payload = try? JSONEncoder().encode(currentLocalDevice()) {
                peripheral.writeValue(payload, for: characteristic, type: .withResponse)
            }

            peripheral.setNotifyValue(true, for: characteristic)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else {
            return
        }
        decodeAndRecordDevice(from: data)
    }
}

extension BluetoothManager: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        if peripheral.state == .poweredOn {
            updateCharacteristicValue()
            if isPairing {
                startAdvertisingIfPossible()
            }
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard request.characteristic.uuid == characteristicUUID else {
            peripheral.respond(to: request, withResult: .attributeNotFound)
            return
        }

        updateCharacteristicValue()
        request.value = mutableCharacteristic?.value
        peripheral.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for request in requests where request.characteristic.uuid == characteristicUUID {
            if let value = request.value {
                decodeAndRecordDevice(from: value)
            }
            peripheral.respond(to: request, withResult: .success)
        }
    }
}
