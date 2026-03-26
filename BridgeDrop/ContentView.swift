//
//  ContentView.swift
//  BridgeDrop
//
//  Created by Benjamin on 3/25/26.
//

import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var networkServer: NetworkServer
    @StateObject private var fileTransferManager: FileTransferManager
    @StateObject private var bluetoothManager: BluetoothManager

    @State private var selectedDevice: DeviceModel?
    @State private var isShowingFilePicker = false

    init() {
        let networkServer = NetworkServer(port: 8080)
        let fileTransferManager = FileTransferManager()
        let bluetoothManager = BluetoothManager(
            deviceNameProvider: DeviceIdentity.currentDeviceName,
            networkEndpointProvider: {
                (
                    DeviceIdentity.localIPv4Address() ?? "127.0.0.1",
                    networkServer.port
                )
            }
        )

        networkServer.onFileReceived = { filename, fileURL, fileSize in
            fileTransferManager.recordIncomingTransfer(
                filename: filename,
                size: fileSize,
                savedFileURL: fileURL
            )
        }

        _networkServer = StateObject(wrappedValue: networkServer)
        _fileTransferManager = StateObject(wrappedValue: fileTransferManager)
        _bluetoothManager = StateObject(wrappedValue: bluetoothManager)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PairingView(
                        localDeviceName: bluetoothManager.localDeviceName,
                        serverStatus: networkServer.statusMessage,
                        isPairing: bluetoothManager.isPairing,
                        bluetoothStateDescription: bluetoothManager.bluetoothStateDescription,
                        discoveredDevices: bluetoothManager.discoveredDevices,
                        pairedDevices: bluetoothManager.pairedDevices,
                        togglePairing: bluetoothManager.togglePairing
                    )

                    TransferView(
                        pairedDevices: bluetoothManager.pairedDevices,
                        activeTransfers: fileTransferManager.activeTransfers,
                        transferHistory: fileTransferManager.transferHistory,
                        onSendTapped: { device in
                            selectedDevice = device
                            isShowingFilePicker = true
                        }
                    )
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("BridgeDrop")
        }
        .task {
            networkServer.startIfNeeded()
        }
        .fileImporter(
            isPresented: $isShowingFilePicker,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            guard let device = selectedDevice else {
                return
            }

            switch result {
            case .success(let urls):
                guard let fileURL = urls.first else {
                    return
                }
                fileTransferManager.sendFile(at: fileURL, to: device)
            case .failure(let error):
                fileTransferManager.recordFailure(
                    filename: "Selection Failed",
                    size: 0,
                    message: error.localizedDescription
                )
            }
        }
    }
}
