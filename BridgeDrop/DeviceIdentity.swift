//
//  DeviceIdentity.swift
//  BridgeDrop
//
//  Created by Codex on 3/25/26.
//

import Foundation

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum DeviceIdentity {
    static func currentDeviceName() -> String {
        #if canImport(UIKit)
        UIDevice.current.name
        #elseif canImport(AppKit)
        Host.current().localizedName ?? "Mac"
        #else
        Host.current().localizedName ?? "BridgeDrop Device"
        #endif
    }

    static func localIPv4Address() -> String? {
        var address: String?
        var interfaces: UnsafeMutablePointer<ifaddrs>?

        guard getifaddrs(&interfaces) == 0, let firstAddress = interfaces else {
            return nil
        }

        defer {
            freeifaddrs(interfaces)
        }

        for pointer in sequence(first: firstAddress, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee

            guard let addr = interface.ifa_addr else {
                continue
            }

            let family = addr.pointee.sa_family
            let name = String(cString: interface.ifa_name)

            guard family == UInt8(AF_INET), name != "lo0" else {
                continue
            }

            var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &hostBuffer,
                socklen_t(hostBuffer.count),
                nil,
                0,
                NI_NUMERICHOST
            )

            if result == 0 {
                let candidate = String(cString: hostBuffer)
                if candidate.hasPrefix("169.254.") == false {
                    address = candidate
                    break
                }
            }
        }

        return address
    }
}
