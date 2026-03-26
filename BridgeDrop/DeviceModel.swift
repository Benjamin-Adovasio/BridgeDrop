//
//  DeviceModel.swift
//  BridgeDrop
//
//  Created by Codex on 3/25/26.
//

import Foundation

struct DeviceModel: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var ipAddress: String
    var port: Int
    var lastSeen: Date

    var endpointURL: URL? {
        URL(string: "http://\(ipAddress):\(port)/upload")
    }
}
