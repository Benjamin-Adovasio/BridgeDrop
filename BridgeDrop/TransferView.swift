//
//  TransferView.swift
//  BridgeDrop
//
//  Created by Codex on 3/25/26.
//

import SwiftUI

struct TransferView: View {
    let pairedDevices: [DeviceModel]
    let activeTransfers: [TransferModel]
    let transferHistory: [TransferModel]
    let onSendTapped: (DeviceModel) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Transfers")
                .font(.title3.weight(.semibold))

            if pairedDevices.isEmpty {
                Text("Pair with another device to unlock file sending.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Paired Devices")
                        .font(.headline)

                    ForEach(pairedDevices) { device in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name)
                                Text("Last seen \(device.lastSeen.formatted(date: .omitted, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Button("Send File") {
                                onSendTapped(device)
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(12)
                        .background(.background)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }

            if activeTransfers.isEmpty == false {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Active")
                        .font(.headline)

                    ForEach(activeTransfers) { transfer in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(transfer.filename)
                                .font(.subheadline.weight(.medium))
                            ProgressView(value: transfer.progress)
                            Text("\(Int(transfer.progress * 100))% • \(transfer.status.rawValue.capitalized)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(.background)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("History")
                    .font(.headline)

                if transferHistory.isEmpty {
                    Text("No transfers yet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(transferHistory) { transfer in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(transfer.filename)
                                    .font(.subheadline.weight(.medium))
                                Text(transfer.timestamp.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let detail = transfer.detail {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            Text(transfer.status.rawValue.capitalized)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(color(for: transfer.status))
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

    private func color(for status: TransferStatus) -> Color {
        switch status {
        case .sending, .receiving:
            .blue
        case .complete:
            .green
        case .failed:
            .red
        }
    }
}
