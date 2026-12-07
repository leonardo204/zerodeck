import Foundation
import Network

/// WebSocket over TLS 연결 공통 설정과 메시지 송수신(설계서 3절)
enum Transport {
    static func parameters(tls: NWProtocolTLS.Options) -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 15
        tcp.noDelay = true
        let params = NWParameters(tls: tls, tcp: tcp)
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = 4 * 1024 * 1024
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        params.includePeerToPeer = false
        return params
    }

    static func tlsOptions() -> NWProtocolTLS.Options {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv13)
        return tls
    }

    static func sendText(_ data: Data, on connection: NWConnection,
                         completion: (@Sendable (NWError?) -> Void)? = nil) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "text", metadata: [meta])
        connection.send(content: data, contentContext: ctx, isComplete: true,
                        completion: .contentProcessed { error in completion?(error) })
    }

    static func sendBinary(_ data: Data, on connection: NWConnection) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .binary)
        let ctx = NWConnection.ContentContext(identifier: "binary", metadata: [meta])
        connection.send(content: data, contentContext: ctx, isComplete: true, completion: .idempotent)
    }

    static func sendPing(on connection: NWConnection, queue: DispatchQueue,
                         onPong: @escaping @Sendable (NWError?) -> Void) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .ping)
        meta.setPongHandler(queue) { error in onPong(error) }
        let ctx = NWConnection.ContentContext(identifier: "ping", metadata: [meta])
        connection.send(content: Data(), contentContext: ctx, isComplete: true, completion: .idempotent)
    }

    enum Incoming {
        case text(Data)
        case binary(Data)
        case close
    }

    /// 메시지를 하나씩 받아 handler에 넘기고, 오류나 종료가 나면 멈춥니다.
    static func receiveLoop(on connection: NWConnection,
                            handler: @escaping @Sendable (Incoming) -> Void,
                            onError: @escaping @Sendable (NWError?) -> Void) {
        connection.receiveMessage { data, context, _, error in
            if let error {
                onError(error)
                return
            }
            let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition)
                as? NWProtocolWebSocket.Metadata
            switch meta?.opcode {
            case .text?:
                handler(.text(data ?? Data()))
            case .binary?:
                handler(.binary(data ?? Data()))
            case .close?:
                handler(.close)
                onError(nil)
                return
            default:
                break
            }
            receiveLoop(on: connection, handler: handler, onError: onError)
        }
    }

    static func encodeReply<P: Codable & Sendable>(_ type: MessageType, _ payload: P, replyTo: String?) -> Data? {
        try? MessageCoder.encode(Envelope(type: type, payload: payload, replyTo: replyTo))
    }
}

/// 상대 인증서 체인의 첫 인증서(DER)
func leafCertificateDER(from metadata: sec_protocol_metadata_t) -> Data? {
    var der: Data?
    sec_protocol_metadata_access_peer_certificate_chain(metadata) { cert in
        if der == nil {
            let secCert = sec_certificate_copy_ref(cert).takeRetainedValue()
            der = SecCertificateCopyData(secCert) as Data
        }
    }
    return der
}
