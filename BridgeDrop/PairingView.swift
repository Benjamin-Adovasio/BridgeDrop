//
//  PairingView.swift
//  BridgeDrop
//
//  Created by Codex on 3/25/26.
//

import SwiftUI

struct PairingView: View {
    let localDeviceName: String
    let serverStatus: String
    let isPairing: Bool
    let bluetoothStateDescription: String
    let discoveredDevices: [DeviceModel]
    let pairedDevices: [DeviceModel]
    let togglePairing: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localDeviceName)
                .font(.title2.weight(.semibold))

            Text("\(bluetoothStateDescription) • \(serverStatus)")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Button(isPairing ? "Stop Pairing" : "Pair Device", action: togglePairing)
                .buttonStyle(.borderedProminent)

            if discoveredDevices.isEmpty {
                Text("No nearby devices yet. Put both devices in pairing mode.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Discovered Devices")
                        .font(.headline)

                    ForEach(discoveredDevices) { device in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name)
                                Text("\(device.ipAddress):\(device.port)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if pairedDevices.contains(device) {
                                Text("Paired")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.green)
                            }
                        }
                        .padding(12)
                        .background(.background)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}
