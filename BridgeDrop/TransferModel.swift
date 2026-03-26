//
//  TransferModel.swift
//  BridgeDrop
//
//  Created by Codex on 3/25/26.
//

import Foundation

enum TransferStatus: String, Codable {
    case sending
    case receiving
    case complete
    case failed
}

struct TransferModel: Identifiable, Hashable {
    let id: UUID
    var filename: String
    var size: Int64
    var progress: Double
    var status: TransferStatus
    var timestamp: Date
    var detail: String?
}
