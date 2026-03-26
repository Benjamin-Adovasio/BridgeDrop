//
//  NetworkServer.swift
//  BridgeDrop
//
//  Created by Codex on 3/25/26.
//

import Combine
import Foundation
import Network

final class NetworkServer: ObservableObject {
    @Published private(set) var statusMessage: String

    let port: Int
    var onFileReceived: ((String, URL, Int64) -> Void)?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "BridgeDrop.NetworkServer")

    init(port: Int) {
        self.port = port
        self.statusMessage = "Server stopped"
    }

    func startIfNeeded() {
        guard listener == nil else {
            return
        }

        do {
            let parameters = NWParameters.tcp
            let listener = try NWListener(
                using: parameters,
                on: NWEndpoint.Port(rawValue: UInt16(port)) ?? .http
            )
            listener.newConnectionHandler = { [weak self] connection in
                self?.handleConnection(connection)
            }
            listener.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    switch state {
                    case .ready:
                        self?.statusMessage = "Server listening on \(self?.port ?? 0)"
                    case .failed(let error):
                        self?.statusMessage = "Server failed: \(error.localizedDescription)"
                    case .waiting(let error):
                        self?.statusMessage = "Server waiting: \(error.localizedDescription)"
                    default:
                        self?.statusMessage = "Server starting..."
                    }
                }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            statusMessage = "Server failed: \(error.localizedDescription)"
        }
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, accumulatedData: Data())
    }

    private func receive(on connection: NWConnection, accumulatedData: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            var updatedData = accumulatedData
            if let data {
                updatedData.append(data)
            }

            if let error {
                self.sendResponse(
                    on: connection,
                    statusCode: 500,
                    body: #"{"success":false,"message":"\#(error.localizedDescription)"}"#
                )
                return
            }

            if isComplete {
                self.processRequest(updatedData, connection: connection)
                return
            }

            self.receive(on: connection, accumulatedData: updatedData)
        }
    }

    private func processRequest(_ data: Data, connection: NWConnection) {
        let separator = Data("\r\n\r\n".utf8)

        guard
            let headerRange = data.range(of: separator),
            let headerText = String(data: data[..<headerRange.lowerBound], encoding: .utf8)
        else {
            sendResponse(on: connection, statusCode: 400, body: #"{"success":false,"message":"Invalid request"}"#)
            return
        }

        let requestLines = headerText.components(separatedBy: "\r\n")

        guard let requestLine = requestLines.first, requestLine.contains("POST /upload") else {
            sendResponse(on: connection, statusCode: 404, body: #"{"success":false,"message":"Endpoint not found"}"#)
            return
        }

        let headerPairs: [(String, String)] = requestLines.dropFirst().compactMap { line in
            let parts = line.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else {
                return nil
            }
            return (parts[0].trimmingCharacters(in: .whitespaces), parts[1].trimmingCharacters(in: .whitespaces))
        }
        let headers = Dictionary(uniqueKeysWithValues: headerPairs)

        let body = data[headerRange.upperBound...]

        do {
            let upload = try MultipartUploadParser.parse(body: Data(body), headers: headers)
            let savedURL = try saveReceivedFile(named: upload.filename, data: upload.fileData)
            DispatchQueue.main.async {
                self.onFileReceived?(upload.filename, savedURL, Int64(upload.fileData.count))
            }
            sendResponse(on: connection, statusCode: 200, body: #"{"success":true}"#)
        } catch {
            sendResponse(
                on: connection,
                statusCode: 400,
                body: #"{"success":false,"message":"\#(error.localizedDescription)"}"#
            )
        }
    }

    private func saveReceivedFile(named filename: String, data: Data) throws -> URL {
        let directory = try FileManager.default.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )

        let destinationURL = uniqueFileURL(in: directory, preferredName: filename)
        try data.write(to: destinationURL, options: .atomic)
        return destinationURL
    }

    private func uniqueFileURL(in directory: URL, preferredName: String) -> URL {
        let sanitized = preferredName.isEmpty ? "ReceivedFile" : preferredName
        let baseName = URL(fileURLWithPath: sanitized).deletingPathExtension().lastPathComponent
        let fileExtension = URL(fileURLWithPath: sanitized).pathExtension
        var candidate = directory.appendingPathComponent(sanitized)
        var suffix = 1

        while FileManager.default.fileExists(atPath: candidate.path) {
            let numberedName = fileExtension.isEmpty
                ? "\(baseName)-\(suffix)"
                : "\(baseName)-\(suffix).\(fileExtension)"
            candidate = directory.appendingPathComponent(numberedName)
            suffix += 1
        }

        return candidate
    }

    private func sendResponse(on connection: NWConnection, statusCode: Int, body: String) {
        let bodyData = Data(body.utf8)
        let response =
            "HTTP/1.1 \(statusCode) \(statusText(for: statusCode))\r\n" +
            "Content-Type: application/json\r\n" +
            "Content-Length: \(bodyData.count)\r\n" +
            "Connection: close\r\n\r\n" +
            body

        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func statusText(for statusCode: Int) -> String {
        switch statusCode {
        case 200: "OK"
        case 400: "Bad Request"
        case 404: "Not Found"
        default: "Internal Server Error"
        }
    }
}

private enum MultipartUploadParser {
    struct ParsedUpload {
        let filename: String
        let fileData: Data
    }

    static func parse(body: Data, headers: [String: String]) throws -> ParsedUpload {
        guard
            let contentType = headers.first(where: { $0.key.caseInsensitiveCompare("Content-Type") == .orderedSame })?.value,
            let boundary = contentType.components(separatedBy: "boundary=").last
        else {
            throw ParserError.missingBoundary
        }

        let separator = Data("\r\n\r\n".utf8)
        guard let headerRange = body.range(of: separator) else {
            throw ParserError.invalidBody
        }

        let partHeaderData = body[..<headerRange.lowerBound]
        guard let partHeaders = String(data: partHeaderData, encoding: .utf8) else {
            throw ParserError.invalidBody
        }

        let filename = filenameFromDispositionHeaders(partHeaders) ?? "ReceivedFile"
        let fileStart = headerRange.upperBound
        let closingMarker = Data("\r\n--\(boundary)--".utf8)

        guard let closingBoundary = body.range(of: closingMarker, options: [], in: fileStart..<body.endIndex) else {
            throw ParserError.invalidBody
        }

        let fileData = body[fileStart..<closingBoundary.lowerBound]
        return ParsedUpload(filename: filename, fileData: Data(fileData))
    }

    private static func filenameFromDispositionHeaders(_ headers: String) -> String? {
        let expression = #"filename="([^"]+)""#
        guard let regex = try? NSRegularExpression(pattern: expression) else {
            return nil
        }

        let range = NSRange(headers.startIndex..<headers.endIndex, in: headers)
        guard
            let match = regex.firstMatch(in: headers, options: [], range: range),
            let filenameRange = Range(match.range(at: 1), in: headers)
        else {
            return nil
        }

        return String(headers[filenameRange])
    }

    enum ParserError: LocalizedError {
        case missingBoundary
        case invalidBody

        var errorDescription: String? {
            switch self {
            case .missingBoundary:
                "Missing multipart boundary"
            case .invalidBody:
                "Invalid multipart payload"
            }
        }
    }
}
