//
//  FileTransferManager.swift
//  BridgeDrop
//
//  Created by Codex on 3/25/26.
//

import Combine
import Foundation

final class FileTransferManager: NSObject, ObservableObject {
    @Published private(set) var activeTransfers: [TransferModel] = []
    @Published private(set) var transferHistory: [TransferModel] = []

    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 300
        configuration.timeoutIntervalForResource = 3_600
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }()

    private var transferIDsByTaskID: [Int: UUID] = [:]
    private var cleanupURLsByTransferID: [UUID: [URL]] = [:]

    func sendFile(at sourceURL: URL, to device: DeviceModel) {
        let filename = sourceURL.lastPathComponent.isEmpty ? "SelectedFile" : sourceURL.lastPathComponent
        let size = (try? sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        let transfer = TransferModel(
            id: UUID(),
            filename: filename,
            size: size,
            progress: 0,
            status: .sending,
            timestamp: Date(),
            detail: "Sending to \(device.name)"
        )

        activeTransfers.insert(transfer, at: 0)

        Task {
            do {
                let localCopyURL = try await createLocalCopy(of: sourceURL, for: transfer.id)
                let multipartFileURL = try await createMultipartBodyFile(
                    from: localCopyURL,
                    filename: filename,
                    transferID: transfer.id
                )
                cleanupURLsByTransferID[transfer.id, default: []].append(localCopyURL)
                cleanupURLsByTransferID[transfer.id, default: []].append(multipartFileURL)
                startUpload(using: multipartFileURL, to: device, transferID: transfer.id)
            } catch {
                markTransferFailed(id: transfer.id, message: error.localizedDescription)
            }
        }
    }

    func recordIncomingTransfer(filename: String, size: Int64, savedFileURL: URL) {
        let transfer = TransferModel(
            id: UUID(),
            filename: filename,
            size: size,
            progress: 1,
            status: .complete,
            timestamp: Date(),
            detail: "Saved to \(savedFileURL.lastPathComponent)"
        )
        transferHistory.insert(transfer, at: 0)
    }

    func recordFailure(filename: String, size: Int64, message: String) {
        let transfer = TransferModel(
            id: UUID(),
            filename: filename,
            size: size,
            progress: 0,
            status: .failed,
            timestamp: Date(),
            detail: message
        )
        transferHistory.insert(transfer, at: 0)
    }

    private func createLocalCopy(of sourceURL: URL, for transferID: UUID) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let didAccess = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    sourceURL.stopAccessingSecurityScopedResource()
                }
            }

            let tempDirectory = FileManager.default.temporaryDirectory
            let copyURL = tempDirectory.appendingPathComponent("\(transferID.uuidString)-\(sourceURL.lastPathComponent)")

            if FileManager.default.fileExists(atPath: copyURL.path) {
                try FileManager.default.removeItem(at: copyURL)
            }

            try FileManager.default.copyItem(at: sourceURL, to: copyURL)
            return copyURL
        }.value
    }

    private func createMultipartBodyFile(from fileURL: URL, filename: String, transferID: UUID) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let boundary = "BridgeDrop-\(transferID.uuidString)"
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(transferID.uuidString).multipart")

            if FileManager.default.fileExists(atPath: tempURL.path) == false {
                FileManager.default.createFile(atPath: tempURL.path, contents: nil)
            }

            let handle = try FileHandle(forWritingTo: tempURL)
            defer {
                try? handle.close()
            }

            try handle.truncate(atOffset: 0)

            let header =
                "--\(boundary)\r\n" +
                "Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n" +
                "Content-Type: application/octet-stream\r\n\r\n"

            try handle.write(contentsOf: Data(header.utf8))
            let fileData = try Data(contentsOf: fileURL)
            try handle.write(contentsOf: fileData)
            try handle.write(contentsOf: Data("\r\n--\(boundary)--\r\n".utf8))
            return tempURL
        }.value
    }

    private func startUpload(using multipartFileURL: URL, to device: DeviceModel, transferID: UUID) {
        guard let url = device.endpointURL else {
            markTransferFailed(id: transferID, message: TransferError.invalidEndpoint.localizedDescription)
            return
        }

        let boundary = "BridgeDrop-\(transferID.uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let task = session.uploadTask(with: request, fromFile: multipartFileURL)
        transferIDsByTaskID[task.taskIdentifier] = transferID
        task.resume()
    }

    private func updateTransfer(id: UUID, mutate: (inout TransferModel) -> Void) {
        guard let index = activeTransfers.firstIndex(where: { $0.id == id }) else {
            return
        }
        mutate(&activeTransfers[index])
    }

    private func finishTransfer(id: UUID, status: TransferStatus, detail: String?) {
        guard let index = activeTransfers.firstIndex(where: { $0.id == id }) else {
            return
        }

        var transfer = activeTransfers.remove(at: index)
        transfer.status = status
        transfer.progress = status == .complete ? 1 : transfer.progress
        transfer.detail = detail
        transferHistory.insert(transfer, at: 0)
        cleanupTemporaryFiles(for: id)
    }

    private func markTransferFailed(id: UUID, message: String) {
        finishTransfer(id: id, status: .failed, detail: message)
    }

    private func cleanupTemporaryFiles(for transferID: UUID) {
        for url in cleanupURLsByTransferID[transferID] ?? [] {
            try? FileManager.default.removeItem(at: url)
        }
        cleanupURLsByTransferID[transferID] = nil
    }
}

extension FileTransferManager: URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard
            let transferID = transferIDsByTaskID[task.taskIdentifier],
            totalBytesExpectedToSend > 0
        else {
            return
        }

        updateTransfer(id: transferID) { transfer in
            transfer.progress = min(1, Double(totalBytesSent) / Double(totalBytesExpectedToSend))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let transferID = transferIDsByTaskID.removeValue(forKey: task.taskIdentifier) else {
            return
        }

        if let error {
            markTransferFailed(id: transferID, message: error.localizedDescription)
            return
        }

        if let response = task.response as? HTTPURLResponse, (200 ..< 300).contains(response.statusCode) {
            finishTransfer(id: transferID, status: .complete, detail: "Upload complete")
        } else {
            markTransferFailed(id: transferID, message: "Upload failed")
        }
    }
}

private enum TransferError: LocalizedError {
    case invalidEndpoint

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            "The selected device does not have a valid upload endpoint."
        }
    }
}
