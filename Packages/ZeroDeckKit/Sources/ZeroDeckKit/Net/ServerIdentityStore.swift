#if os(macOS)
import Foundation
import Security

/// 맥 에이전트의 자체 서명 인증서(설계서 3절 서버 인증서, M1 구현 결과 반영).
/// - /usr/bin/openssl(macOS 기본 LibreSSL)로 RSA 2048 키와 10년짜리 인증서를 만듭니다.
/// - PKCS#12 파일을 kSecImportToMemoryOnly(macOS 15 이상)로 메모리에만 불러옵니다.
///   키체인을 쓰지 않으므로 비밀번호 확인 창과 -34018 오류가 생기지 않습니다.
/// - 파일은 폴더 0700, 파일 0600 권한으로 보관합니다.
public struct ServerIdentity: @unchecked Sendable {
    public let identity: SecIdentity
    public let certificateDER: Data
    public var fingerprint: Data { Pairing.fingerprint(ofCertificateDER: certificateDER) }
}

public enum ServerIdentityStore {
    public enum StoreError: Error, CustomStringConvertible {
        case openssl(String)
        case importFailed(OSStatus)

        public var description: String {
            switch self {
            case .openssl(let msg): "인증서 생성 실패: \(msg)"
            case .importFailed(let status): "인증서 불러오기 실패(OSStatus \(status))"
            }
        }
    }

    static let opensslPath = "/usr/bin/openssl"

    public static func loadOrCreate(directory: URL, commonName: String) throws -> ServerIdentity {
        let fm = FileManager.default
        let p12 = directory.appendingPathComponent("identity.p12")
        let pass = directory.appendingPathComponent("identity.pass")
        if !fm.fileExists(atPath: p12.path) || !fm.fileExists(atPath: pass.path) {
            try create(directory: directory, commonName: commonName)
        }
        // 이전 버전(M1)이 남긴 암호 없는 개인 키 파일 정리
        try? fm.removeItem(at: directory.appendingPathComponent("key.pem"))
        return try load(p12: p12, passFile: pass)
    }

    /// 인증서를 다시 만듭니다(기존 파일 교체).
    public static func recreate(directory: URL, commonName: String) throws -> ServerIdentity {
        try create(directory: directory, commonName: commonName)
        return try load(p12: directory.appendingPathComponent("identity.p12"),
                        passFile: directory.appendingPathComponent("identity.pass"))
    }

    static func create(directory: URL, commonName: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let key = directory.appendingPathComponent("key.pem")
        let cert = directory.appendingPathComponent("cert.pem")
        let p12 = directory.appendingPathComponent("identity.p12")
        let pass = directory.appendingPathComponent("identity.pass")
        let p12Tmp = directory.appendingPathComponent("identity.p12.tmp")

        let password = Pairing.randomBase64(byteCount: 24)
        try Data(password.utf8).write(to: pass, options: [.atomic])
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: pass.path)

        let safeName = commonName.replacingOccurrences(of: "/", with: "-")
        try run([ "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-sha256", "-days", "3650",
                  "-subj", "/CN=\(safeName)", "-keyout", key.path, "-out", cert.path ])
        try run([ "pkcs12", "-export", "-inkey", key.path, "-in", cert.path,
                  "-out", p12Tmp.path, "-passout", "file:\(pass.path)" ])
        if fm.fileExists(atPath: p12.path) { try fm.removeItem(at: p12) }
        try fm.moveItem(at: p12Tmp, to: p12)
        // 암호 없는 개인 키 파일은 PKCS#12로 묶은 뒤 바로 지웁니다. 불러올 때는 p12와 암호 파일만 씁니다.
        try? fm.removeItem(at: key)
        for file in [cert, p12] {
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }

    static func load(p12: URL, passFile: URL) throws -> ServerIdentity {
        let data = try Data(contentsOf: p12)
        let password = try String(contentsOf: passFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var items: CFArray?
        let options: [String: Any] = [
            kSecImportExportPassphrase as String: password,
            kSecImportToMemoryOnly as String: true
        ]
        let status = SecPKCS12Import(data as CFData, options as CFDictionary, &items)
        guard status == errSecSuccess,
              let first = (items as? [[String: Any]])?.first,
              let identityRef = first[kSecImportItemIdentity as String] else {
            throw StoreError.importFailed(status)
        }
        let identity = identityRef as! SecIdentity
        var certificate: SecCertificate?
        let certStatus = SecIdentityCopyCertificate(identity, &certificate)
        guard certStatus == errSecSuccess, let certificate else { throw StoreError.importFailed(certStatus) }
        return ServerIdentity(identity: identity, certificateDER: SecCertificateCopyData(certificate) as Data)
    }

    private static func run(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: opensslPath)
        process.arguments = arguments
        let errPipe = Pipe()
        process.standardError = errPipe
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let err = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw StoreError.openssl(String(err.prefix(500)))
        }
    }
}
#endif
